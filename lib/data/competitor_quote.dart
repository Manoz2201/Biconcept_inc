import 'dart:typed_data';

import 'package:excel/excel.dart';

import '../agent/document_reader.dart';
import '../models/estimate_document.dart';
import '../models/estimate_models.dart';
import '../util/format.dart';

enum QuoteGapKind {
  missingWork,
  extraWork,
  missingScope,
  extraScope,
  priceHigh,
  priceLow,
  specDiff,
  areaPrice,
}

class CompetitorQuoteItem {
  CompetitorQuoteItem({
    required this.name,
    this.workType = '',
    this.area = '',
    this.specification = '',
    this.unit = '',
    this.quantity,
    this.unitRate,
    this.amount,
  });

  String name;
  String workType;
  String area;
  String specification;
  String unit;
  double? quantity;
  double? unitRate;
  double? amount;

  double get impliedAmount {
    if (amount != null) return amount!;
    if (quantity != null && unitRate != null) return quantity! * unitRate!;
    return unitRate ?? 0;
  }
}

class QuoteGap {
  const QuoteGap({
    required this.kind,
    required this.title,
    required this.suggestion,
    this.ours,
    this.theirs,
    this.delta,
  });

  final QuoteGapKind kind;
  final String title;
  final String suggestion;
  final EstimateLine? ours;
  final CompetitorQuoteItem? theirs;
  final double? delta;
}

class PdfPagesText {
  const PdfPagesText({required this.text, this.pageCount = 0});

  final String text;
  final int pageCount;
}

class CompetitorQuoteParseResult {
  const CompetitorQuoteParseResult({
    required this.items,
    this.fromPageImages = false,
    this.pageCount = 0,
  });

  final List<CompetitorQuoteItem> items;
  final bool fromPageImages;
  final int pageCount;
}

class CompetitorCompareReport {
  const CompetitorCompareReport({
    required this.fileName,
    required this.items,
    required this.gaps,
    this.fromPageImages = false,
    this.pageCount = 0,
  });

  final String fileName;
  final List<CompetitorQuoteItem> items;
  final List<QuoteGap> gaps;
  final bool fromPageImages;
  final int pageCount;

  int get missingWorkCount => gaps.where((gap) => gap.kind == QuoteGapKind.missingWork || gap.kind == QuoteGapKind.missingScope).length;
  int get priceGapCount => gaps.where((gap) => gap.kind == QuoteGapKind.priceHigh || gap.kind == QuoteGapKind.priceLow || gap.kind == QuoteGapKind.areaPrice).length;
  int get specGapCount => gaps.where((gap) => gap.kind == QuoteGapKind.specDiff).length;
}

class CompetitorQuoteParser {
  List<CompetitorQuoteItem> parse({
    required Uint8List bytes,
    required String fileName,
    EstimateCatalog? catalog,
  }) {
    return parseSync(bytes: bytes, fileName: fileName, catalog: catalog).items;
  }

  CompetitorQuoteParseResult parseSync({
    required Uint8List bytes,
    required String fileName,
    EstimateCatalog? catalog,
  }) {
    final kind = DocumentReader.kindForName(fileName);
    if (kind == 'excel') {
      final fromSheet = _parseExcel(bytes, catalog);
      if (fromSheet.isNotEmpty) {
        return CompetitorQuoteParseResult(items: _readableItems(fromSheet));
      }
    }
    String extracted = '';
    try {
      extracted = DocumentReader.fromBytes(bytes, fileName).text;
    } catch (_) {
      extracted = '';
    }
    if (competitorQuoteTextLooksUnreadable(extracted)) {
      return const CompetitorQuoteParseResult(items: []);
    }
    return CompetitorQuoteParseResult(items: parseText(extracted, catalog));
  }

  Future<CompetitorQuoteParseResult> parseAsync({
    required Uint8List bytes,
    required String fileName,
    EstimateCatalog? catalog,
    Future<PdfPagesText> Function(
      Uint8List pdfBytes,
      void Function(String status) onProgress,
    )? readPdfPages,
    void Function(String status)? onProgress,
  }) async {
    final kind = DocumentReader.kindForName(fileName);
    if (kind == 'excel') {
      final fromSheet = _readableItems(_parseExcel(bytes, catalog));
      if (fromSheet.isNotEmpty) {
        return CompetitorQuoteParseResult(items: fromSheet);
      }
    }

    String extracted = '';
    try {
      extracted = DocumentReader.fromBytes(bytes, fileName).text;
    } catch (_) {
      extracted = '';
    }
    final extractedReadable = !competitorQuoteTextLooksUnreadable(extracted);
    var items = extractedReadable ? parseText(extracted, catalog) : <CompetitorQuoteItem>[];

    final needsPageImages = kind == 'pdf' && (items.isEmpty || !extractedReadable);
    if (!needsPageImages) {
      return CompetitorQuoteParseResult(items: items);
    }
    if (readPdfPages == null) {
      return CompetitorQuoteParseResult(items: items);
    }

    onProgress?.call('Reading each PDF page as an image…');
    final pages = await readPdfPages(bytes, onProgress ?? (_) {});
    items = parseText(pages.text, catalog);
    return CompetitorQuoteParseResult(
      items: items,
      fromPageImages: true,
      pageCount: pages.pageCount,
    );
  }

  List<CompetitorQuoteItem> parseText(String text, EstimateCatalog? catalog) {
    final items = <CompetitorQuoteItem>[];
    var workType = '';
    var area = '';
    for (final raw in text.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (_isNoise(line)) continue;
      if (competitorQuoteTextLooksUnreadable(line)) continue;
      final tabbed = line.split('\t').map((part) => part.trim()).where((part) => part.isNotEmpty).toList();
      if (tabbed.length >= 3) {
        final row = _itemFromCells(tabbed, catalog, workType: workType, area: area);
        if (row != null) {
          if (row.quantity == null && row.unitRate == null && row.amount == null) {
            if (_looksLikeWorkType(row.name, catalog)) {
              workType = row.name;
              continue;
            }
            if (_looksLikeArea(row.name, catalog)) {
              area = row.name;
              continue;
            }
          }
          row.workType = row.workType.isEmpty ? workType : row.workType;
          row.area = row.area.isEmpty ? area : row.area;
          items.add(row);
        }
        continue;
      }
      final asType = _matchWorkType(line, catalog);
      if (asType != null && !_hasMoney(line)) {
        workType = asType.name;
        continue;
      }
      final asArea = _matchArea(line, catalog);
      if (asArea != null && !_hasMoney(line) && line.length < 48) {
        area = asArea;
        continue;
      }
      final item = _itemFromSentence(line, catalog);
      if (item == null) continue;
      item.workType = item.workType.isEmpty ? workType : item.workType;
      item.area = item.area.isEmpty ? area : item.area;
      items.add(item);
    }
    return _readableItems(items);
  }

  List<CompetitorQuoteItem> _readableItems(List<CompetitorQuoteItem> items) {
    return [
      for (final item in items)
        if (!competitorQuoteItemLooksUnreadable(item)) item,
    ];
  }

  List<CompetitorQuoteItem> _parseExcel(Uint8List bytes, EstimateCatalog? catalog) {
    Excel excel;
    try {
      excel = Excel.decodeBytes(bytes);
    } catch (_) {
      return const [];
    }
    final items = <CompetitorQuoteItem>[];
    for (final sheet in excel.tables.values) {
      var headerAt = -1;
      var map = <String, int>{};
      var workType = '';
      var area = '';
      for (var r = 0; r < sheet.rows.length; r++) {
        final cells = [for (final cell in sheet.rows[r]) _excelCell(cell)];
        if (headerAt < 0) {
          final found = _headerMap(cells);
          if (found.isNotEmpty) {
            headerAt = r;
            map = found;
          }
          continue;
        }
        final values = _mapped(cells, map);
        final name = values['name'] ?? values['workType'] ?? '';
        if (name.isEmpty) continue;
        if (_isNoise(name)) continue;
        final qty = parseNumber(values['qty']);
        final rate = parseNumber(values['rate']);
        final amount = parseNumber(values['amount']);
        if (qty == null && rate == null && amount == null) {
          if (_looksLikeWorkType(name, catalog) || values['name'] == null) {
            workType = name;
          } else if (_looksLikeArea(name, catalog)) {
            area = name;
          }
          continue;
        }
        items.add(
          CompetitorQuoteItem(
            name: values['name'] ?? name,
            workType: (values['workType'] ?? '').isEmpty ? workType : values['workType']!,
            area: (values['area'] ?? '').isEmpty ? area : values['area']!,
            specification: values['spec'] ?? '',
            unit: _normalizeUnit(values['unit'] ?? ''),
            quantity: qty,
            unitRate: rate,
            amount: amount,
          ),
        );
      }
    }
    return items;
  }

  CompetitorQuoteItem? _itemFromCells(
    List<String> cells,
    EstimateCatalog? catalog, {
    required String workType,
    required String area,
  }) {
    final nums = [
      for (final cell in cells)
        if (parseNumber(cell) != null && _looksNumeric(cell)) parseNumber(cell)!,
    ];
    final texts = [for (final cell in cells) if (!_looksNumeric(cell) && !_isNoise(cell)) cell];
    if (texts.isEmpty) return null;
    String unit = '';
    for (final cell in cells) {
      final normalized = _normalizeUnit(cell);
      if (normalized.isNotEmpty && normalized != cell.trim().toLowerCase() || _isUnitToken(cell)) {
        unit = _normalizeUnit(cell);
      }
    }
    double? qty;
    double? rate;
    double? amount;
    if (nums.length >= 3) {
      qty = nums[nums.length - 3];
      rate = nums[nums.length - 2];
      amount = nums.last;
    } else if (nums.length == 2) {
      if (nums.last >= nums.first) {
        rate = nums.first;
        amount = nums.last;
      } else {
        qty = nums.first;
        rate = nums.last;
      }
    } else if (nums.length == 1) {
      amount = nums.first;
    }
    var name = texts.first;
    var spec = texts.length > 1 ? texts.sublist(1).join(' ') : '';
    var detectedType = workType;
    var detectedArea = area;
    for (final text in texts) {
      final type = _matchWorkType(text, catalog);
      if (type != null && text.length < 40) detectedType = type.name;
      final foundArea = _matchArea(text, catalog);
      if (foundArea != null && text.length < 40) detectedArea = foundArea;
    }
    return CompetitorQuoteItem(
      name: name,
      workType: detectedType,
      area: detectedArea,
      specification: spec,
      unit: unit,
      quantity: qty,
      unitRate: rate,
      amount: amount,
    );
  }

  CompetitorQuoteItem? _itemFromSentence(String line, EstimateCatalog? catalog) {
    if (!_hasMoney(line) && parseNumber(line) == null) {
      if (line.split(' ').length > 12) return null;
    }
    final unitMatch = RegExp(
      r'\b(per\s+)?(sq\.?\s*ft|sqft|sft|rft|rmt|mtr|nos?|pcs?|lumpsum|lumsum|ls)\b',
      caseSensitive: false,
    ).firstMatch(line);
    final numbers = [
      for (final match in RegExp(r'(?:₹|Rs\.?\s*)?(\d{1,3}(?:,\d{2,3})+(?:\.\d+)?|\d+(?:\.\d+)?)').allMatches(line))
        parseNumber(match.group(1)) ?? parseNumber(match.group(0)),
    ].whereType<double>().toList();
    if (numbers.isEmpty) return null;
    var leftover = line;
    leftover = leftover.replaceAll(RegExp(r'(?:₹|Rs\.?\s*)\d[\d,]*(?:\.\d+)?'), ' ');
    leftover = leftover.replaceAll(RegExp(r'\d{1,3}(?:,\d{2,3})+(?:\.\d+)?'), ' ');
    leftover = leftover.replaceAll(RegExp(r'\b\d+(?:\.\d+)?\b'), ' ');
    leftover = leftover.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (leftover.isEmpty) return null;
    double? qty;
    double? rate;
    double? amount;
    if (numbers.length >= 3) {
      qty = numbers[numbers.length - 3];
      rate = numbers[numbers.length - 2];
      amount = numbers.last;
    } else if (numbers.length == 2) {
      rate = numbers.first;
      amount = numbers.last;
    } else {
      amount = numbers.first;
    }
    final type = _matchWorkType(leftover, catalog);
    final area = _matchArea(leftover, catalog);
    return CompetitorQuoteItem(
      name: leftover,
      workType: type?.name ?? '',
      area: area ?? '',
      specification: leftover,
      unit: unitMatch == null ? '' : _normalizeUnit(unitMatch.group(0)!),
      quantity: qty,
      unitRate: rate,
      amount: amount,
    );
  }
}

class CompetitorCompare {
  CompetitorCompareReport compare({
    required EstimateDraft ours,
    required List<CompetitorQuoteItem> theirs,
    required String fileName,
    EstimateCatalog? catalog,
    bool fromPageImages = false,
    int pageCount = 0,
  }) {
    final gaps = <QuoteGap>[];
    final usedOurs = <String>{};
    final unmatched = <CompetitorQuoteItem>[];

    for (final item in theirs) {
      final match = _bestOurLine(ours, item, catalog);
      if (match == null) {
        unmatched.add(item);
        continue;
      }
      usedOurs.add(match.id);
      _priceGaps(gaps, match, item);
      _specGap(gaps, match, item);
    }

    for (final item in unmatched) {
      if (competitorQuoteItemLooksUnreadable(item)) continue;
      final type = _matchWorkType(item.workType.isEmpty ? item.name : item.workType, catalog);
      final scope = _matchScope(item.name, catalog, type);
      if (type != null && scope == null && !_hasSimilarWork(ours, type.name)) {
        gaps.add(
          QuoteGap(
            kind: QuoteGapKind.missingWork,
            title: 'Missing work: ${type.name}',
            suggestion: 'Competitor quoted ${type.name}${item.area.isEmpty ? '' : ' in ${item.area}'} and it is not on your estimate.',
            theirs: item,
          ),
        );
      } else {
        gaps.add(
          QuoteGap(
            kind: QuoteGapKind.missingScope,
            title: 'Missing scope: ${item.name}',
            suggestion: [
              'Competitor includes “${item.name}”',
              if (item.workType.isNotEmpty) 'under ${item.workType}',
              if (item.area.isNotEmpty) 'in ${item.area}',
              if (item.unitRate != null) 'at ${item.unitRate!.toStringAsFixed(0)} per ${item.unit.isEmpty ? 'unit' : item.unit}',
              if (item.specification.isNotEmpty && item.specification != item.name) 'Spec: ${item.specification}',
            ].join('. '),
            theirs: item,
          ),
        );
      }
    }

    for (final line in ours.lines) {
      if (usedOurs.contains(line.id)) continue;
      if ((line.amount) <= 0 && (line.unitRate == null)) continue;
      gaps.add(
        QuoteGap(
          kind: QuoteGapKind.extraScope,
          title: 'Only on your quote: ${line.name}',
          suggestion: [
            'You have “${line.name}”',
            if (line.workType.isNotEmpty) 'in ${line.workType}',
            if ((line.area ?? '').isNotEmpty) 'for ${line.area}',
            'that the competitor quote does not list. Confirm if they bundled it or omitted it.',
          ].join(' '),
          ours: line,
        ),
      );
    }

    gaps.addAll(_areaGaps(ours, theirs));
    return CompetitorCompareReport(
      fileName: fileName,
      items: theirs,
      gaps: gaps,
      fromPageImages: fromPageImages,
      pageCount: pageCount,
    );
  }

  EstimateLine? matchOurLine(EstimateDraft ours, CompetitorQuoteItem item, EstimateCatalog? catalog) {
    return _bestOurLine(ours, item, catalog);
  }

  EstimateLine? _bestOurLine(EstimateDraft ours, CompetitorQuoteItem item, EstimateCatalog? catalog) {
    EstimateLine? best;
    var score = 0.0;
    for (final line in ours.lines) {
      var value = _similarity(line.name, item.name);
      value = value < _similarity(line.description, item.name) ? _similarity(line.description, item.name) : value;
      if (item.specification.isNotEmpty) {
        final spec = _similarity(line.description, item.specification);
        if (spec > value) value = spec;
      }
      if (line.workType.isNotEmpty && item.workType.isNotEmpty && _similarity(line.workType, item.workType) > 0.6) {
        value += 0.15;
      }
      if ((line.area ?? '').isNotEmpty && item.area.isNotEmpty && _similarity(line.area!, item.area) > 0.6) {
        value += 0.12;
      }
      if (value > score) {
        score = value;
        best = line;
      }
    }
    if (score < 0.42) return null;
    return best;
  }

  void _priceGaps(List<QuoteGap> gaps, EstimateLine ours, CompetitorQuoteItem theirs) {
    final ourRate = ours.unitRate;
    final theirRate = theirs.unitRate;
    if (ourRate != null && theirRate != null && ourRate > 0 && theirRate > 0) {
      final delta = ourRate - theirRate;
      final pct = (delta / theirRate) * 100;
      if (pct >= 8) {
        gaps.add(
          QuoteGap(
            kind: QuoteGapKind.priceHigh,
            title: 'Higher rate: ${ours.name}',
            suggestion:
                'Your rate ${ourRate.toStringAsFixed(0)} is ${pct.toStringAsFixed(0)}% above competitor ${theirRate.toStringAsFixed(0)}'
                '${ours.unit.isEmpty ? '' : ' per ${ours.unit}'}'
                '${(ours.area ?? '').isEmpty ? '' : ' in ${ours.area}'}. Check spec thickness/make or negotiate.',
            ours: ours,
            theirs: theirs,
            delta: delta,
          ),
        );
      } else if (pct <= -8) {
        gaps.add(
          QuoteGap(
            kind: QuoteGapKind.priceLow,
            title: 'Lower rate: ${ours.name}',
            suggestion:
                'Your rate ${ourRate.toStringAsFixed(0)} is ${pct.abs().toStringAsFixed(0)}% below competitor ${theirRate.toStringAsFixed(0)}.'
                ' Confirm your specification is not lighter than theirs.',
            ours: ours,
            theirs: theirs,
            delta: delta,
          ),
        );
      }
      return;
    }
    final ourAmt = ours.amount;
    final theirAmt = theirs.impliedAmount;
    if (ourAmt > 0 && theirAmt > 0) {
      final delta = ourAmt - theirAmt;
      final pct = (delta / theirAmt) * 100;
      if (pct.abs() < 8) return;
      gaps.add(
        QuoteGap(
          kind: pct > 0 ? QuoteGapKind.priceHigh : QuoteGapKind.priceLow,
          title: '${pct > 0 ? 'Higher' : 'Lower'} amount: ${ours.name}',
          suggestion:
              'Yours ${ourAmt.toStringAsFixed(0)} vs competitor ${theirAmt.toStringAsFixed(0)} (${pct.abs().toStringAsFixed(0)}% ${pct > 0 ? 'higher' : 'lower'}).',
          ours: ours,
          theirs: theirs,
          delta: delta,
        ),
      );
    }
  }

  void _specGap(List<QuoteGap> gaps, EstimateLine ours, CompetitorQuoteItem theirs) {
    final oursSpec = [ours.name, ours.description].where((part) => part.trim().isNotEmpty).join(' — ');
    final theirsSpec = [theirs.name, theirs.specification].where((part) => part.trim().isNotEmpty).join(' — ');
    if (oursSpec.isEmpty || theirsSpec.isEmpty) return;
    if (_similarity(oursSpec, theirsSpec) >= 0.45) return;
    if (_similarity(ours.name, theirs.name) < 0.4) return;
    gaps.add(
      QuoteGap(
        kind: QuoteGapKind.specDiff,
        title: 'Spec gap: ${ours.name}',
        suggestion: 'Yours: ${ours.description.isEmpty ? ours.name : ours.description}. Competitor: ${theirs.specification.isEmpty ? theirs.name : theirs.specification}.',
        ours: ours,
        theirs: theirs,
      ),
    );
  }

  List<QuoteGap> _areaGaps(EstimateDraft ours, List<CompetitorQuoteItem> theirs) {
    final ourByArea = <String, double>{};
    for (final line in ours.lines) {
      final area = (line.area ?? '').trim();
      if (area.isEmpty) continue;
      ourByArea[area] = (ourByArea[area] ?? 0) + line.amount;
    }
    final theirByArea = <String, double>{};
    for (final item in theirs) {
      final area = item.area.trim();
      if (area.isEmpty) continue;
      theirByArea[area] = (theirByArea[area] ?? 0) + item.impliedAmount;
    }
    final gaps = <QuoteGap>[];
    for (final area in {...ourByArea.keys, ...theirByArea.keys}) {
      final oursAmt = ourByArea[area] ?? 0;
      final theirsAmt = theirByArea[area];
      if (theirsAmt == null) continue;
      if (oursAmt == 0) {
        gaps.add(
          QuoteGap(
            kind: QuoteGapKind.areaPrice,
            title: 'Area not priced by you: $area',
            suggestion: 'Competitor has $area totalling ${theirsAmt.toStringAsFixed(0)}. Add scopes for this area or confirm it is covered elsewhere.',
          ),
        );
        continue;
      }
      final pct = ((oursAmt - theirsAmt) / theirsAmt) * 100;
      if (pct.abs() < 10) continue;
      gaps.add(
        QuoteGap(
          kind: QuoteGapKind.areaPrice,
          title: 'Area pricing: $area',
          suggestion:
              'Your $area total ${oursAmt.toStringAsFixed(0)} is ${pct.abs().toStringAsFixed(0)}% ${pct > 0 ? 'above' : 'below'} competitor ${theirsAmt.toStringAsFixed(0)}.',
          delta: oursAmt - theirsAmt,
        ),
      );
    }
    return gaps;
  }
}

String _excelCell(Data? cell) {
  if (cell == null || cell.value == null) return '';
  final value = cell.value;
  if (value is TextCellValue) {
    final span = value.value;
    return [
      if (span.text != null) span.text!,
      for (final child in span.children ?? const <TextSpan>[])
        if (child.text != null) child.text!,
    ].join().trim();
  }
  if (value is IntCellValue) return value.value.toString();
  if (value is DoubleCellValue) return value.value.toString();
  if (value is FormulaCellValue) return value.formula;
  return value.toString().trim();
}

Map<String, int> _headerMap(List<String> cells) {
  final map = <String, int>{};
  for (var i = 0; i < cells.length; i++) {
    final key = _headerKey(cells[i]);
    if (key != null && !map.containsKey(key)) map[key] = i;
  }
  if (map.containsKey('name') || map.containsKey('workType')) return map;
  return {};
}

String? _headerKey(String raw) {
  final value = raw.toLowerCase().replaceAll(RegExp(r'[^a-z%]'), '');
  if (value.isEmpty) return null;
  if (value.contains('particular') || value.contains('description') || value == 'item' || value.contains('scope')) {
    return 'name';
  }
  if (value.contains('worktype') || value.contains('category') || value == 'head') return 'workType';
  if (value.contains('spec') || value.contains('make') || value.contains('finish')) return 'spec';
  if (value == 'unit' || value == 'uom') return 'unit';
  if (value.contains('qty') || value.contains('quantity')) return 'qty';
  if (value.contains('rate') || value.contains('unitrate')) return 'rate';
  if (value.contains('amount') || value.contains('netprice') || value == 'total' || value == 'value' || value == 'price') {
    return 'amount';
  }
  if (value == 'area' || value.contains('location') || value == 'room') return 'area';
  return null;
}

Map<String, String> _mapped(List<String> cells, Map<String, int> map) {
  return {
    for (final entry in map.entries)
      if (entry.value >= 0 && entry.value < cells.length) entry.key: cells[entry.value].trim(),
  };
}

bool _looksNumeric(String value) {
  final cleaned = value.replaceAll('₹', '').replaceAll(RegExp(r'Rs\.?', caseSensitive: false), '').trim();
  if (cleaned.isEmpty) return false;
  if (parseNumber(cleaned) == null) return false;
  return RegExp(r'^[-+]?\d').hasMatch(cleaned.replaceAll(',', ''));
}

bool _hasMoney(String line) => RegExp(r'₹|Rs\.?|\d{1,3}(?:,\d{2,3})+').hasMatch(line);

bool _isNoise(String line) {
  final value = line.toLowerCase();
  if (value.length < 2) return true;
  if (line.startsWith('--- page ')) return true;
  if (RegExp(r'particulars|description|item name').hasMatch(value) &&
      RegExp(r'\b(qty|quantity|rate|amount|unit)\b').hasMatch(value)) {
    return true;
  }
  return RegExp(
    r'^(s\.?no\.?|page \d|grand total|subtotal|gst|terms and conditions|total project|signature|for $)',
  ).hasMatch(value);
}

bool competitorQuoteItemLooksUnreadable(CompetitorQuoteItem item) {
  return competitorQuoteTextLooksUnreadable(item.name);
}

/// Encoded PDF fonts and binary streams look like this — not real quote text.
bool competitorQuoteTextLooksUnreadable(String text) {
  final compact = text.replaceAll(RegExp(r'\s+'), '');
  if (compact.isEmpty) return true;
  if (RegExp(r'(.)\1{7,}').hasMatch(compact)) return true;
  var useful = 0;
  var counted = 0;
  for (final rune in compact.runes) {
    counted++;
    if (_isUsefulQuoteRune(rune)) useful++;
  }
  if (counted >= 12 && useful / counted < 0.62) return true;
  if (counted >= 6 && useful / counted < 0.4) return true;
  return false;
}

bool _isUsefulQuoteRune(int rune) {
  if (rune >= 0x20 && rune <= 0x7E) return true;
  if (rune >= 0x0900 && rune <= 0x097F) return true;
  if (rune >= 0x00C0 && rune <= 0x024F) {
    return rune != 0x00D7 && rune != 0x00F7 && rune != 0x00FE && rune != 0x00FF;
  }
  return rune == 0x20B9 ||
      rune == 0x20AC ||
      rune == 0x2013 ||
      rune == 0x2014 ||
      rune == 0x2018 ||
      rune == 0x2019 ||
      rune == 0x201C ||
      rune == 0x201D;
}

bool _isUnitToken(String value) {
  return _normalizeUnit(value).isNotEmpty && value.trim().split(' ').length <= 3;
}

String _normalizeUnit(String value) {
  final lower = value.trim().toLowerCase().replaceAll('.', '').replaceAll(' ', '');
  return switch (lower) {
    'sqft' || 'sft' || 'sqfeet' || 'persqft' => 'sqft',
    'rft' || 'runningft' || 'perrft' => 'rft',
    'rmt' || 'rmeter' => 'rmt',
    'mtr' || 'meter' || 'm' => 'mtr',
    'nos' || 'no' || 'pcs' || 'pc' || 'number' => 'pcs',
    'lumpsum' || 'lumsum' || 'ls' || 'lot' => 'lumpsum',
    'seat' || 'seats' => 'seat',
    _ => value.trim().toLowerCase().startsWith('per') ? value.trim().replaceFirst(RegExp(r'^per\s+', caseSensitive: false), '') : '',
  };
}

bool _looksLikeWorkType(String name, EstimateCatalog? catalog) {
  return _matchWorkType(name, catalog) != null;
}

bool _looksLikeArea(String name, EstimateCatalog? catalog) {
  return _matchArea(name, catalog) != null;
}

WorkTypeSummary? _matchWorkType(String text, EstimateCatalog? catalog) {
  if (catalog == null) return null;
  final needle = _tokens(text);
  if (needle.isEmpty) return null;
  WorkTypeSummary? best;
  var score = 0.0;
  for (final type in catalog.workTypes) {
    final value = _similarity(type.name, text);
    if (value > score) {
      score = value;
      best = type;
    }
  }
  if (score < 0.5) return null;
  return best;
}

WorkScope? _matchScope(String text, EstimateCatalog? catalog, WorkTypeSummary? type) {
  if (catalog == null) return null;
  final scopes = type?.scopes ?? catalog.allScopes();
  WorkScope? best;
  var score = 0.0;
  for (final scope in scopes) {
    var value = _similarity(scope.name, text);
    for (final alias in scope.aliases) {
      final aliasScore = _similarity(alias, text);
      if (aliasScore > value) value = aliasScore;
    }
    if (value > score) {
      score = value;
      best = scope;
    }
  }
  if (score < 0.42) return null;
  return best;
}

String? _matchArea(String text, EstimateCatalog? catalog) {
  if (catalog == null) return null;
  String? best;
  var score = 0.0;
  for (final area in catalog.areas) {
    final value = _similarity(area.name, text);
    if (value > score) {
      score = value;
      best = area.name;
    }
  }
  if (score < 0.72) return null;
  return best;
}

bool _hasSimilarWork(EstimateDraft ours, String workType) {
  for (final line in ours.lines) {
    if (_similarity(line.workType, workType) >= 0.55) return true;
  }
  return false;
}

double _similarity(String a, String b) {
  final left = _tokens(a);
  final right = _tokens(b);
  if (left.isEmpty || right.isEmpty) return 0;
  if (left.intersection(right).isEmpty) {
    final joinedLeft = left.join(' ');
    final joinedRight = right.join(' ');
    if (joinedLeft.contains(joinedRight) || joinedRight.contains(joinedLeft)) {
      return 0.55;
    }
    return 0;
  }
  final inter = left.intersection(right).length;
  return (2 * inter) / (left.length + right.length);
}

Set<String> _tokens(String value) {
  return {
    for (final part in value.toLowerCase().split(RegExp(r'[^a-z0-9]+')))
      if (part.length > 1 && !_stop.contains(part)) part,
  };
}

const _stop = {
  'the',
  'and',
  'for',
  'with',
  'from',
  'per',
  'of',
  'to',
  'in',
  'on',
  'as',
  'or',
  'mm',
  'thk',
};
