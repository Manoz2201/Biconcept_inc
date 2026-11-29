import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:biconcept/agent/gemini_client.dart';
import 'package:biconcept/data/comparative_estimate.dart';
import 'package:biconcept/data/competitor_quote.dart';
import 'package:biconcept/export/comparative_estimate_pdf.dart';
import 'package:biconcept/models/estimate_document.dart';
import 'package:biconcept/models/estimate_models.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';

EstimateLine _line({
  required String name,
  required String workType,
  String description = '',
  String area = '',
  double rate = 100,
  double qty = 10,
}) {
  return EstimateLine(
    id: name,
    workTypeId: 'wt_${workType.toLowerCase()}',
    workType: workType,
    serialNo: 1,
    scopeId: 'ws_$name',
    name: name,
    description: description,
    unit: 'sqft',
    area: area.isEmpty ? null : area,
    quantity: qty,
    quantityConfirmed: true,
    unitRate: rate,
  );
}

EstimateCatalog _catalog() {
  return EstimateCatalog(
    defaults: EstimateDefaults.fromJson({}),
    workTypes: [
      const WorkTypeSummary(
        id: 'wt_flooring',
        serialNo: 3,
        name: 'Flooring',
        areas: ['Living'],
        scopes: [
          WorkScope(
            id: 'ws_tile',
            workTypeId: 'wt_flooring',
            workType: 'Flooring',
            name: 'Vitrified tiling',
            description: 'vitrified 600x600',
            unit: 'sqft',
            suggestedRate: 150,
            minRate: 120,
            maxRate: 180,
            sampleCount: 0,
            typicalAreas: ['Living'],
            aliases: ['tiles', 'vitrified tiles'],
            makes: [],
            samples: [],
          ),
        ],
      ),
      const WorkTypeSummary(
        id: 'wt_ceiling',
        serialNo: 4,
        name: 'False Ceiling',
        areas: ['Living'],
        scopes: [
          WorkScope(
            id: 'ws_gypsum',
            workTypeId: 'wt_ceiling',
            workType: 'False Ceiling',
            name: 'Gypsum false ceiling',
            description: '12mm gypsum board',
            unit: 'sqft',
            suggestedRate: 180,
            minRate: 150,
            maxRate: 220,
            sampleCount: 0,
            typicalAreas: ['Living'],
            aliases: ['gypsum ceiling', 'pop ceiling'],
            makes: [],
            samples: [],
          ),
        ],
      ),
    ],
    areas: const [
      CatalogArea(id: 'living', name: 'Living', typicalWorkTypes: [], typicalScopes: []),
    ],
    rateCard: const [],
    quotations: const [],
  );
}

void main() {
  test('flags missing competitor scope and higher own rate', () {
    final ours = EstimateDraft(
      client: 'Asha',
      project: 'Villa',
      lines: [
        _line(name: 'Vitrified tiling', workType: 'Flooring', description: 'vitrified 600x600', area: 'Living', rate: 180),
      ],
    );
    const text = '''
Flooring
Living
Particulars	Unit	Qty	Rate	Amount
Vitrified tiling 600x600	sqft	10	150	1500
Gypsum false ceiling 12mm	sqft	20	170	3400
''';
    final items = CompetitorQuoteParser().parseText(text, _catalog());
    final report = CompetitorCompare().compare(
      ours: ours,
      theirs: items,
      fileName: 'competitor.xlsx',
      catalog: _catalog(),
    );
    expect(items, isNotEmpty);
    expect(report.gaps.any((gap) => gap.kind == QuoteGapKind.priceHigh), isTrue);
    expect(report.gaps.any((gap) => gap.kind == QuoteGapKind.missingScope || gap.kind == QuoteGapKind.missingWork), isTrue);
  });

  test('reads competitor items from an excel quote', () {
    final excel = Excel.createExcel();
    final sheet = excel['Quote'];
    excel.delete('Sheet1');
    void cell(int c, int r, Object value) {
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r)).value =
          value is num ? DoubleCellValue(value.toDouble()) : TextCellValue(value.toString());
    }

    cell(0, 0, 'Description');
    cell(1, 0, 'Unit');
    cell(2, 0, 'Qty');
    cell(3, 0, 'Rate');
    cell(4, 0, 'Amount');
    cell(0, 1, 'Gypsum false ceiling');
    cell(1, 1, 'sqft');
    cell(2, 1, 100);
    cell(3, 1, 160);
    cell(4, 1, 16000);
    final bytes = Uint8List.fromList(excel.encode()!);
    final items = CompetitorQuoteParser().parse(
      bytes: bytes,
      fileName: 'rival.xlsx',
      catalog: _catalog(),
    );
    expect(items, isNotEmpty);
    expect(items.first.name.toLowerCase(), contains('gypsum'));
    expect(items.first.unitRate, 160);
  });

  test('drops encoded-font garbage so compare stays readable', () {
    const garbage =
        'uuuyyyyyyyyyyy ĐĐĐÿÿÿ Missing scope llyyyyyyyyyy OOÿÿÿ';
    expect(competitorQuoteTextLooksUnreadable(garbage), isTrue);
    expect(competitorQuoteTextLooksUnreadable('Vitrified tiling 600x600'), isFalse);
    final items = CompetitorQuoteParser().parseText(
      '''
Flooring
Living
Particulars	Unit	Qty	Rate	Amount
Vitrified tiling 600x600	sqft	10	150	1500
$garbage	sqft	1	1	1
''',
      _catalog(),
    );
    expect(items.any((item) => item.name.toLowerCase().contains('vitrified')), isTrue);
    expect(items.every((item) => !competitorQuoteItemLooksUnreadable(item)), isTrue);
    expect(items.where((item) => item.name.contains('yyyy')), isEmpty);
  });

  test('parseAsync reads PDF page images when extract is unreadable', () async {
    final bytes = Uint8List.fromList(utf8.encode('%PDF-1.4\n%%EOF'));
    final parsed = await CompetitorQuoteParser().parseAsync(
      bytes: bytes,
      fileName: 'rival.pdf',
      catalog: _catalog(),
      readPdfPages: (pdf, onProgress) async {
        onProgress('Reading page 1 of 1 as an image…');
        return const PdfPagesText(
          text: 'Flooring\nVitrified tiling\tsqft\t10\t150\t1500\n',
          pageCount: 1,
        );
      },
    );
    expect(parsed.fromPageImages, isTrue);
    expect(parsed.pageCount, 1);
    expect(parsed.items, isNotEmpty);
    expect(parsed.items.first.name.toLowerCase(), contains('vitrified'));
  });

  test('heuristic comparative estimate is readable and flags a higher own rate', () {
    final ours = EstimateDraft(
      client: 'Asha',
      project: 'Villa',
      lines: [
        _line(name: 'Vitrified tiling', workType: 'Flooring', description: 'vitrified 600x600', area: 'Living', rate: 180),
      ],
    );
    final items = CompetitorQuoteParser().parseText(
      'Flooring\nLiving\nVitrified tiling 600x600\tsqft\t10\t150\t1500\n',
      _catalog(),
    );
    final comparative = buildHeuristicComparative(
      ours: ours,
      theirs: items,
      fileName: 'rival.pdf',
      catalog: _catalog(),
    );
    expect(comparative.rows, isNotEmpty);
    expect(comparative.rows.any((row) => row.verdict == CompareVerdict.priceHigh), isTrue);
    expect(comparative.summary.toLowerCase(), isNot(contains('yyyy')));
  });

  test('parses Gemini comparative JSON and strips fences', () {
    const raw = '''
```json
{"summary": "Your flooring rate is higher.", "ourTotal": 1800, "theirTotal": 1500, "delta": 300, "rows": [{"name": "Vitrified tiling", "verdict": "price_high", "ourRate": 180, "theirRate": 150, "note": "Negotiate make."}], "recommendations": ["Check tile make"]}
```
''';
    final fallback = buildHeuristicComparative(
      ours: EstimateDraft(client: 'Asha', lines: [_line(name: 'Vitrified tiling', workType: 'Flooring')]),
      theirs: const [],
      fileName: 'rival.pdf',
    );
    final parsed = parseComparativeJson(raw, fileName: 'rival.pdf', fallback: fallback, model: 'gemini-2.0-flash');
    expect(parsed.fromGemini, isTrue);
    expect(parsed.rows.single.name, 'Vitrified tiling');
    expect(parsed.rows.single.verdict, CompareVerdict.priceHigh);
    expect(parsed.recommendations, ['Check tile make']);
    expect(extractJsonObject(raw), contains('"ourTotal": 1800'));
  });

  test('comparative interactive PDF starts with a PDF header', () async {
    final ours = EstimateDraft(
      client: 'Asha',
      project: 'Villa',
      lines: [
        _line(name: 'Vitrified tiling', workType: 'Flooring', description: 'vitrified 600x600', area: 'Living', rate: 180),
      ],
    );
    final comparative = buildHeuristicComparative(
      ours: ours,
      theirs: [
        CompetitorQuoteItem(name: 'Vitrified tiling', workType: 'Flooring', unit: 'sqft', quantity: 10, unitRate: 150, amount: 1500),
      ],
      fileName: 'rival.pdf',
    );
    final bytes = await ComparativeEstimatePdf().buildBytes(draft: ours, comparative: comparative);
    expect(bytes.length, greaterThan(500));
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });

  test('parses a numbered competitor BOQ in any wrapped layout', () {
    const text = '''
S.No Description Qty Rate Image UOM Amount
CIVIL WORK
1 Water Proofing 1474 40 SQFT 58960
3 Tile Work Providing and Fixing With Materail Tile Make Somany & Kajaria 1610 150 SQFT 241500
4 Fall Ceiling work Providing and Fixing gypsum board (Gyproc) Gypsum Ceiling 1474 140 SQFT 206360
ELECTRICAL WORKS
9 Providing and Fixing Carrier 3.0 Ton (Carrier FCU) Ac with Duct 05 160000 NOS 800000
DIRECTOR CABIN
15 Boss Table - Supply of Cabin Table Size:6'0" 1 28500 NOS 28500
TOTAL 3732170
FINALIZED PRICE AFTER 10% DISCOUNT 3358953
''';
    final parsed = CompetitorQuoteParser().parseTextResult(text, _catalog());
    expect(parsed.items.length, greaterThanOrEqualTo(5));
    expect(parsed.items.first.name.toLowerCase(), contains('water'));
    expect(parsed.items.first.quantity, 1474);
    expect(parsed.items.first.unitRate, 40);
    final tiles = parsed.items.firstWhere((item) => item.name.toLowerCase().contains('tile'));
    expect(tiles.workType.toLowerCase(), contains('floor'));
    expect(tiles.unitRate, 150);
    final hvac = parsed.items.firstWhere((item) => item.name.toLowerCase().contains('carrier') || item.specification.toLowerCase().contains('fcu'));
    expect(hvac.workType.toLowerCase(), 'hvac');
    expect(hvac.quantity, 5);
    expect(parsed.quotedTotal, 3732170);
    expect(parsed.discountPercent, 10);
    expect(parsed.discountedTotal, 3358953);
  });

  test('Silver 28 competitor PDF recovers line items and totals', () {
    final file = File('test/fixtures/28_silver_quotation.pdf');
    expect(file.existsSync(), isTrue);
    final parsed = CompetitorQuoteParser().parseSync(
      bytes: file.readAsBytesSync(),
      fileName: '28 silver quotation revised layout.pdf',
      catalog: _catalog(),
    );
    expect(parsed.items.length, greaterThanOrEqualTo(30));
    expect(parsed.items.any((item) => item.name.toLowerCase().contains('tile')), isTrue);
    expect(parsed.items.any((item) => item.workType.toLowerCase() == 'hvac'), isTrue);
    expect(parsed.items.any((item) => item.name.toLowerCase().contains('boss table')), isTrue);
    final sum = parsed.items.fold<double>(0, (value, item) => value + item.impliedAmount);
    expect(sum, closeTo(3732170, 5000));
  });

  test('matches competitor rate and copies it onto our work scope', () {
    final ours = EstimateDraft(
      client: 'Anuj',
      project: 'Wave One',
      lines: [
        _line(name: 'Floor Tiles with Skirting', workType: 'Flooring', description: 'vitrified kajaria', rate: 180, qty: 2000),
        _line(name: 'GYPSUM board ceiling', workType: 'Suspended Ceiling', description: 'gypsum board ceiling', rate: 120, qty: 1973),
      ],
    );
    final theirs = [
      CompetitorQuoteItem(
        name: 'Tile Work',
        workType: 'Flooring',
        specification: 'Kajaria vitrified tile',
        unit: 'sqft',
        quantity: 1610,
        unitRate: 150,
        amount: 241500,
      ),
      CompetitorQuoteItem(
        name: 'Fall Ceiling work',
        workType: 'Suspended Ceiling',
        specification: 'Gypsum Ceiling Gyproc',
        unit: 'sqft',
        quantity: 1474,
        unitRate: 140,
        amount: 206360,
      ),
    ];
    final rateFocus = applyCompetitorToDraft(
      draft: ours,
      items: theirs,
      catalog: _catalog(),
      rates: true,
      focus: CompetitorMatchFocus.rate,
    );
    expect(rateFocus.ratesUpdated, 2);
    expect(ours.lines.first.unitRate, 150);
    final qtyFocus = applyCompetitorToDraft(
      draft: ours,
      items: theirs,
      catalog: _catalog(),
      quantities: true,
      focus: CompetitorMatchFocus.area,
    );
    expect(qtyFocus.quantitiesUpdated, greaterThanOrEqualTo(1));
    final added = applyCompetitorToDraft(
      draft: ours,
      items: [
        CompetitorQuoteItem(name: 'Blinds (Zebra Blinds)', workType: 'Furniture', unit: 'pcs', quantity: 586, unitRate: 200, amount: 117200),
      ],
      catalog: _catalog(),
      addMissing: true,
    );
    expect(added.scopesAdded, 1);
    expect(ours.lines.any((line) => line.name.toLowerCase().contains('blind')), isTrue);
  });

  test('matches by description or work scope when names differ', () {
    final ours = EstimateDraft(
      client: 'Silver',
      lines: [
        _line(name: 'Office tiles', workType: 'Flooring', description: 'Kajaria vitrified tile with skirting', rate: 190, qty: 1600),
        _line(name: 'AC FCU', workType: 'HVAC', description: 'Carrier 3.0 Ton FCU with duct', rate: 175000, qty: 4),
      ],
    );
    final theirs = [
      CompetitorQuoteItem(
        name: 'Tile Work Providing and Fixing',
        workType: 'Flooring',
        specification: 'With Materail Tile Make Somany & Kajaria',
        unit: 'sqft',
        quantity: 1610,
        unitRate: 150,
        amount: 241500,
      ),
      CompetitorQuoteItem(
        name: 'Providing and Fixing Carrier 3.0 Ton',
        workType: 'HVAC',
        specification: 'Carrier FCU Ac with Duct, grill, pipe valve',
        unit: 'nos',
        quantity: 5,
        unitRate: 160000,
        amount: 800000,
      ),
    ];
    final byDescription = applyCompetitorToDraft(
      draft: ours,
      items: theirs,
      catalog: _catalog(),
      rates: true,
      focus: CompetitorMatchFocus.description,
    );
    expect(byDescription.ratesUpdated, 2);
    expect(ours.lines.first.unitRate, 150);
    final byScope = CompetitorCompare().matchOurLine(
      ours,
      theirs.last,
      _catalog(),
      focus: CompetitorMatchFocus.workScope,
    );
    expect(byScope?.workType.toLowerCase(), 'hvac');
  });
}
