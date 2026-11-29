import 'dart:convert';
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
}
