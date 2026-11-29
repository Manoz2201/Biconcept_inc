import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../agent/document_reader.dart';
import '../agent/gemini_client.dart';
import '../models/estimate_document.dart';
import '../models/estimate_models.dart';
import 'competitor_quote.dart';
import 'pdf_page_images.dart';
import 'settings_store.dart';

enum CompareVerdict {
  match,
  priceHigh,
  priceLow,
  specDiff,
  qtyDiff,
  missingOurs,
  extraTheirs,
}

class ComparativeRow {
  const ComparativeRow({
    required this.name,
    required this.verdict,
    this.area = '',
    this.workType = '',
    this.ourSpec = '',
    this.theirSpec = '',
    this.unit = '',
    this.ourQty,
    this.theirQty,
    this.ourRate,
    this.theirRate,
    this.ourAmount,
    this.theirAmount,
    this.note = '',
  });

  final String name;
  final String area;
  final String workType;
  final String ourSpec;
  final String theirSpec;
  final String unit;
  final double? ourQty;
  final double? theirQty;
  final double? ourRate;
  final double? theirRate;
  final double? ourAmount;
  final double? theirAmount;
  final CompareVerdict verdict;
  final String note;

  double? get rateDelta {
    if (ourRate == null || theirRate == null) return null;
    return ourRate! - theirRate!;
  }

  String get verdictLabel => switch (verdict) {
        CompareVerdict.match => 'Match',
        CompareVerdict.priceHigh => 'Our rate higher',
        CompareVerdict.priceLow => 'Our rate lower',
        CompareVerdict.specDiff => 'Spec differs',
        CompareVerdict.qtyDiff => 'Qty differs',
        CompareVerdict.missingOurs => 'Only on our quote',
        CompareVerdict.extraTheirs => 'Only on competitor',
      };
}

class ComparativeEstimate {
  const ComparativeEstimate({
    required this.fileName,
    required this.rows,
    required this.summary,
    required this.recommendations,
    required this.ourTotal,
    required this.theirTotal,
    this.fromGemini = false,
    this.model = '',
    this.pageCount = 0,
  });

  final String fileName;
  final List<ComparativeRow> rows;
  final String summary;
  final List<String> recommendations;
  final double ourTotal;
  final double theirTotal;
  final bool fromGemini;
  final String model;
  final int pageCount;

  double get delta => ourTotal - theirTotal;
  int get priceCount => rows.where((row) => row.verdict == CompareVerdict.priceHigh || row.verdict == CompareVerdict.priceLow).length;
  int get specCount => rows.where((row) => row.verdict == CompareVerdict.specDiff).length;
  int get qtyCount => rows.where((row) => row.verdict == CompareVerdict.qtyDiff).length;
  int get missingCount => rows.where((row) => row.verdict == CompareVerdict.missingOurs).length;
  int get extraCount => rows.where((row) => row.verdict == CompareVerdict.extraTheirs).length;
}

class ComparativeEstimateAgent {
  Future<ComparativeEstimate> run({
    required EstimateDraft ours,
    required CompetitorQuoteParseResult parsed,
    required String fileName,
    Uint8List? fileBytes,
    EstimateCatalog? catalog,
    CompetitorMatchFocus focus = CompetitorMatchFocus.auto,
    void Function(String message)? onProgress,
  }) async {
    final heuristic = buildHeuristicComparative(
      ours: ours,
      theirs: parsed.items,
      fileName: fileName,
      catalog: catalog,
      pageCount: parsed.pageCount,
      focus: focus,
      theirHeadlineTotal: parsed.discountedTotal ?? parsed.quotedTotal,
    );
    final gemini = (await SettingsStore().loadGemini()).sanitized();
    if (!gemini.isConfigured) return heuristic;

    onProgress?.call('Gemini is comparing the two estimates…');
    final client = GeminiClient(apiKey: gemini.apiKey, model: gemini.model);
    try {
      final images = await _pageImages(
        fileName: fileName,
        fileBytes: fileBytes,
        onProgress: onProgress,
      );
      onProgress?.call(
        images.isEmpty
            ? 'Asking Gemini Flash to write the comparative estimate…'
            : 'Asking Gemini Flash to read ${images.length} page image${images.length == 1 ? '' : 's'}…',
      );
      var send = images;
      while (true) {
        try {
          final raw = await client.generate(
            prompt: _prompt(ours, parsed, fileName),
            images: [
              for (final page in send)
                GeminiImagePart(bytes: page.bytes),
            ],
          );
          final parsedAi = parseComparativeJson(
            raw,
            fileName: fileName,
            fallback: heuristic,
            model: gemini.model,
            pageCount: images.length,
          );
          if (parsedAi.rows.isNotEmpty) return parsedAi;
          return heuristic;
        } on GeminiException catch (error) {
          if (send.length <= 1) {
            return heuristic.copyWith(
              summary: '${heuristic.summary}\n\nGemini note: ${error.message}',
            );
          }
          send = send.sublist(0, (send.length / 2).ceil());
          onProgress?.call('Retrying Gemini with ${send.length} page image${send.length == 1 ? '' : 's'}…');
        }
      }
    } finally {
      client.close();
    }
  }

  Future<List<PdfPagePng>> _pageImages({
    required String fileName,
    Uint8List? fileBytes,
    void Function(String message)? onProgress,
  }) async {
    if (fileBytes == null || fileBytes.isEmpty) return const [];
    if (DocumentReader.kindForName(fileName) != 'pdf') return const [];
    try {
      return await rasterPdfPages(
        fileBytes,
        onProgress: onProgress,
        maxPages: 8,
        dpi: 96,
      );
    } catch (_) {
      return const [];
    }
  }

  String _prompt(EstimateDraft ours, CompetitorQuoteParseResult parsed, String fileName) {
    final ourLines = [
      for (final line in ours.lines)
        {
          'area': line.area ?? '',
          'workType': line.workType,
          'name': line.name,
          'spec': line.description,
          'unit': line.unit,
          'qty': line.effectiveQuantity,
          'rate': line.unitRate,
          'amount': line.netPrice,
        },
    ];
    final theirLines = [
      for (final item in parsed.items)
        {
          'area': item.area,
          'workType': item.workType,
          'name': item.name,
          'spec': item.specification,
          'unit': item.unit,
          'qty': item.quantity,
          'rate': item.unitRate,
          'amount': item.impliedAmount,
        },
    ];
    return '''
You are BiConcept's estimating agent. Compare OUR interior/architecture estimate with the COMPETITOR quote "$fileName".
Images (if attached) are pages of the competitor PDF. Prefer what you can read on the pages.

OUR ESTIMATE JSON:
${jsonEncode({'client': ours.client, 'project': ours.project, 'gst': ours.gstPercent, 'lines': ourLines})}

EXTRACTED COMPETITOR LINES (may be incomplete or noisy — ignore garbage):
${jsonEncode(theirLines)}

Return JSON only:
{
  "summary": "3-6 plain sentences in INR. Say where we are higher/lower and what work is missing.",
  "ourTotal": 0,
  "theirTotal": 0,
  "delta": 0,
  "rows": [
    {
      "area": "",
      "workType": "",
      "name": "",
      "ourSpec": "",
      "theirSpec": "",
      "unit": "",
      "ourQty": null,
      "theirQty": null,
      "ourRate": null,
      "theirRate": null,
      "ourAmount": null,
      "theirAmount": null,
      "verdict": "match|price_high|price_low|spec_diff|qty_diff|missing_ours|extra_theirs",
      "note": "one readable sentence"
    }
  ],
  "recommendations": ["short actionable next step"]
}

Rules:
- missing_ours = on our quote, not on competitor.
- extra_theirs = competitor has it, we do not.
- price_high = our unit rate is higher.
- Do not invent numbers. Use null when unknown.
- Skip letterhead, GST, totals, signatures, and unreadable font garbage.
- Keep names and specs in plain language.
''';
  }
}

extension on ComparativeEstimate {
  ComparativeEstimate copyWith({String? summary}) {
    return ComparativeEstimate(
      fileName: fileName,
      rows: rows,
      summary: summary ?? this.summary,
      recommendations: recommendations,
      ourTotal: ourTotal,
      theirTotal: theirTotal,
      fromGemini: fromGemini,
      model: model,
      pageCount: pageCount,
    );
  }
}

ComparativeEstimate buildHeuristicComparative({
  required EstimateDraft ours,
  required List<CompetitorQuoteItem> theirs,
  required String fileName,
  EstimateCatalog? catalog,
  int pageCount = 0,
  CompetitorMatchFocus focus = CompetitorMatchFocus.auto,
  double? theirHeadlineTotal,
}) {
  final matcher = CompetitorCompare();
  final used = <String>{};
  final rows = <ComparativeRow>[];
  for (final item in theirs) {
    if (competitorQuoteItemLooksUnreadable(item)) continue;
    final match = matcher.matchOurLine(ours, item, catalog, focus: focus);
    if (match == null) {
      rows.add(
        ComparativeRow(
          name: item.name,
          area: item.area,
          workType: item.workType,
          theirSpec: item.specification,
          unit: item.unit,
          theirQty: item.quantity,
          theirRate: item.unitRate,
          theirAmount: item.impliedAmount,
          verdict: CompareVerdict.extraTheirs,
          note: 'Competitor quoted this and it is not on your estimate.',
        ),
      );
      continue;
    }
    used.add(match.id);
    rows.add(_rowFromPair(match, item));
  }
  for (final line in ours.lines) {
    if (used.contains(line.id)) continue;
    if (line.amount <= 0 && line.unitRate == null) continue;
    rows.add(
      ComparativeRow(
        name: line.name,
        area: line.area ?? '',
        workType: line.workType,
        ourSpec: line.description,
        unit: line.unit,
        ourQty: line.effectiveQuantity,
        ourRate: line.unitRate,
        ourAmount: line.netPrice,
        verdict: CompareVerdict.missingOurs,
        note: 'On your quote only. Confirm if the competitor bundled or omitted it.',
      ),
    );
  }
  final ourTotal = ours.totals.grandTotal;
  final theirTotal = theirs.fold<double>(0, (sum, item) => sum + item.impliedAmount);
  final price = rows.where((row) => row.verdict == CompareVerdict.priceHigh).length;
  final extra = rows.where((row) => row.verdict == CompareVerdict.extraTheirs).length;
  final missing = rows.where((row) => row.verdict == CompareVerdict.missingOurs).length;
  final summary = [
    'Compared ${ours.lines.length} of your lines with ${theirs.length} competitor items from $fileName.',
    if (price > 0) '$price line${price == 1 ? '' : 's'} have a higher rate on your quote.',
    if (extra > 0) 'Competitor listed $extra item${extra == 1 ? '' : 's'} you do not have.',
    if (missing > 0) 'You have $missing item${missing == 1 ? '' : 's'} the competitor did not list.',
    if (price == 0 && extra == 0 && missing == 0) 'Work, rates, and specs line up closely.',
  ].join(' ');
  return ComparativeEstimate(
    fileName: fileName,
    rows: rows,
    summary: summary,
    recommendations: [
      if (price > 0) 'Review higher-rate lines and check thickness, make, and finish before negotiating.',
      if (extra > 0) 'Decide whether to add competitor-only scopes or confirm they bundled them.',
      if (missing > 0) 'Ask why your unique scopes are missing from their quote.',
    ],
    ourTotal: ourTotal,
    theirTotal: theirTotal,
    pageCount: pageCount,
  );
}

ComparativeRow _rowFromPair(EstimateLine ours, CompetitorQuoteItem theirs) {
  var verdict = CompareVerdict.match;
  final note = StringBuffer();
  if (ours.unitRate != null && theirs.unitRate != null && ours.unitRate! > 0 && theirs.unitRate! > 0) {
    final pct = ((ours.unitRate! - theirs.unitRate!) / theirs.unitRate!) * 100;
    if (pct >= 8) {
      verdict = CompareVerdict.priceHigh;
      note.write('Your rate is ${pct.toStringAsFixed(0)}% higher. ');
    } else if (pct <= -8) {
      verdict = CompareVerdict.priceLow;
      note.write('Your rate is ${pct.abs().toStringAsFixed(0)}% lower. ');
    }
  }
  final ourSpec = ours.description.trim();
  final theirSpec = theirs.specification.trim();
  if (ourSpec.isNotEmpty && theirSpec.isNotEmpty && ourSpec.toLowerCase() != theirSpec.toLowerCase()) {
    if (verdict == CompareVerdict.match) verdict = CompareVerdict.specDiff;
    note.write('Specs differ. ');
  }
  final ourQty = ours.effectiveQuantity;
  if (ourQty != null && theirs.quantity != null && (ourQty - theirs.quantity!).abs() / (theirs.quantity == 0 ? 1 : theirs.quantity!) > 0.08) {
    if (verdict == CompareVerdict.match) verdict = CompareVerdict.qtyDiff;
    note.write('Quantities differ. ');
  }
  if (note.isEmpty) note.write('Line items match closely.');
  return ComparativeRow(
    name: ours.name,
    area: (ours.area ?? '').isNotEmpty ? ours.area! : theirs.area,
    workType: ours.workType.isNotEmpty ? ours.workType : theirs.workType,
    ourSpec: ourSpec,
    theirSpec: theirSpec,
    unit: ours.unit.isNotEmpty ? ours.unit : theirs.unit,
    ourQty: ourQty,
    theirQty: theirs.quantity,
    ourRate: ours.unitRate,
    theirRate: theirs.unitRate,
    ourAmount: ours.netPrice,
    theirAmount: theirs.impliedAmount,
    verdict: verdict,
    note: note.toString().trim(),
  );
}

ComparativeEstimate parseComparativeJson(
  String raw, {
  required String fileName,
  required ComparativeEstimate fallback,
  String model = '',
  int pageCount = 0,
}) {
  Map<String, dynamic> map;
  try {
    final decoded = jsonDecode(extractJsonObject(raw));
    if (decoded is! Map) return fallback;
    map = Map<String, dynamic>.from(decoded);
  } catch (_) {
    return fallback;
  }
  final rows = <ComparativeRow>[];
  final rawRows = map['rows'];
  if (rawRows is List) {
    for (final item in rawRows) {
      if (item is! Map) continue;
      final row = Map<String, dynamic>.from(item);
      final name = row['name']?.toString().trim() ?? '';
      if (name.isEmpty || competitorQuoteTextLooksUnreadable(name)) continue;
      rows.add(
        ComparativeRow(
          name: name,
          area: row['area']?.toString() ?? '',
          workType: row['workType']?.toString() ?? '',
          ourSpec: row['ourSpec']?.toString() ?? '',
          theirSpec: row['theirSpec']?.toString() ?? '',
          unit: row['unit']?.toString() ?? '',
          ourQty: _num(row['ourQty']),
          theirQty: _num(row['theirQty']),
          ourRate: _num(row['ourRate']),
          theirRate: _num(row['theirRate']),
          ourAmount: _num(row['ourAmount']),
          theirAmount: _num(row['theirAmount']),
          verdict: _verdict(row['verdict']?.toString()),
          note: row['note']?.toString() ?? '',
        ),
      );
    }
  }
  if (rows.isEmpty) return fallback;
  final recs = <String>[];
  final rawRecs = map['recommendations'];
  if (rawRecs is List) {
    for (final item in rawRecs) {
      final text = item.toString().trim();
      if (text.isNotEmpty) recs.add(text);
    }
  }
  return ComparativeEstimate(
    fileName: fileName,
    rows: rows,
    summary: (map['summary']?.toString() ?? fallback.summary).trim(),
    recommendations: recs.isEmpty ? fallback.recommendations : recs,
    ourTotal: _num(map['ourTotal']) ?? fallback.ourTotal,
    theirTotal: _num(map['theirTotal']) ?? fallback.theirTotal,
    fromGemini: true,
    model: model,
    pageCount: pageCount,
  );
}

double? _num(Object? value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString().replaceAll(',', ''));
}

CompareVerdict _verdict(String? raw) {
  return switch ((raw ?? '').trim().toLowerCase().replaceAll(' ', '_')) {
    'price_high' || 'higher_rate' || 'our_rate_higher' => CompareVerdict.priceHigh,
    'price_low' || 'lower_rate' => CompareVerdict.priceLow,
    'spec_diff' || 'specification' => CompareVerdict.specDiff,
    'qty_diff' || 'quantity' => CompareVerdict.qtyDiff,
    'missing_ours' || 'only_ours' => CompareVerdict.missingOurs,
    'extra_theirs' || 'only_theirs' => CompareVerdict.extraTheirs,
    _ => CompareVerdict.match,
  };
}
