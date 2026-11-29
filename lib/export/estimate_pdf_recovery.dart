import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../data/client_store.dart';
import '../data/draft_store.dart';
import '../models/client_record.dart';
import '../models/estimate_document.dart';
import '../models/estimate_models.dart';
import '../util/format.dart';
import 'pdf_content_text.dart';

const estimateRecoveryMarker = '%BICONCEPT-RECOVERY:';

class EstimatePdfImportResult {
  const EstimatePdfImportResult({
    required this.draft,
    required this.client,
    required this.exact,
    this.skipped = false,
  });

  final EstimateDraft draft;
  final ClientRecord client;
  final bool exact;
  final bool skipped;
}

class EstimatePdfImportException implements Exception {
  EstimatePdfImportException(this.message);
  final String message;
  @override
  String toString() => message;
}

Uint8List attachEstimateRecoveryPayload(Uint8List pdf, EstimateDraft draft) {
  final packed = base64Encode(GZipEncoder().encode(utf8.encode(jsonEncode(draft.toJson()))) ?? <int>[]);
  final extra = utf8.encode('\n$estimateRecoveryMarker$packed\n');
  final out = Uint8List(pdf.length + extra.length);
  out.setAll(0, pdf);
  out.setAll(pdf.length, extra);
  return out;
}

Map<String, dynamic>? readEstimateRecoveryPayload(Uint8List pdf) {
  final latin = latin1.decode(pdf, allowInvalid: true);
  final index = latin.lastIndexOf(estimateRecoveryMarker);
  if (index < 0) return null;
  var payload = latin.substring(index + estimateRecoveryMarker.length).trim();
  final end = payload.indexOf('\n');
  if (end >= 0) payload = payload.substring(0, end).trim();
  if (payload.isEmpty) return null;
  try {
    final unzipped = GZipDecoder().decodeBytes(base64Decode(payload));
    final decoded = jsonDecode(utf8.decode(unzipped));
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  } catch (_) {}
  return null;
}

EstimateDraft parseEstimatePdf(
  Uint8List bytes, {
  EstimateCatalog? catalog,
  String? fileName,
}) {
  final payload = readEstimateRecoveryPayload(bytes);
  if (payload != null) {
    return EstimateDraft.fromJson(payload);
  }
  return parseEstimatePdfText(
    extractPdfReadingText(bytes),
    catalog: catalog,
    fileName: fileName,
  );
}

EstimateDraft parseEstimatePdfText(
  String plain, {
  List<PdfTextRun>? runs,
  EstimateCatalog? catalog,
  String? fileName,
}) {
  final text = _normalizePdfText(plain.isNotEmpty ? plain : _runsAsText(runs));
  var client = _cleanClient(_field(text, 'CLIENT')) ?? _clientFromFileName(fileName);
  if (client == null || client.trim().isEmpty) {
    throw EstimatePdfImportException(
      'Could not read a client name from this PDF. Use a BiConcept estimate export.',
    );
  }
  final project = _field(text, 'PROJECT') ?? '';
  final date = _parseDate(_field(text, 'DATE')) ?? _dateFromFileName(fileName) ?? DateTime.now();
  final estimateType = _estimateType(text);
  final gst = _gstPercent(text, hvac: false);
  final hvacGst = _gstPercent(text, hvac: true);
  final terms = _terms(text);
  final items = _parseLineItemsFromPlain(text, catalog);
  return EstimateDraft(
    id: 'pdf_${date.millisecondsSinceEpoch}',
    client: _titleCase(client),
    project: _titleCase(project),
    date: date,
    estimateType: estimateType,
    companyAddress: _companyAddress(text),
    companyPhone: _companyPhone(text),
    gstPercent: gst ?? catalog?.defaults.gstPercent ?? 18,
    hvacGstPercent: hvacGst ?? catalog?.defaults.hvacGstPercent ?? 28,
    includeGst: !_looksGstExcluded(text),
    termsAndConditions: terms,
    lines: items,
    status: EstimateStatus.completed,
  );
}

class EstimatePdfRecovery {
  EstimatePdfRecovery({
    DraftStore? drafts,
    ClientStore? clients,
  })  : _drafts = drafts ?? DraftStore(),
        _clients = clients ?? ClientStore();

  final DraftStore _drafts;
  final ClientStore _clients;

  Future<EstimatePdfImportResult> restoreBytes(
    Uint8List bytes, {
    EstimateCatalog? catalog,
    String? fileName,
    bool syncToCloud = true,
  }) async {
    final exact = readEstimateRecoveryPayload(bytes) != null;
    final parsed = parseEstimatePdf(bytes, catalog: catalog, fileName: fileName);
    parsed.normalizeScopeSeries();
    if (parsed.client.trim().isEmpty) {
      throw EstimatePdfImportException('This PDF has no client name to restore.');
    }

    final live = await _drafts.list();
    for (final existing in live) {
      if (_sameEstimate(existing, parsed)) {
        final client = await _reviveClient(parsed, syncToCloud: syncToCloud);
        return EstimatePdfImportResult(draft: existing, client: client, exact: exact, skipped: true);
      }
    }

    var id = parsed.id.trim();
    if (id.isEmpty || live.any((item) => item.id == id)) {
      parsed.id = 'pdf_${DateTime.now().microsecondsSinceEpoch}';
    }
    await _drafts.revive(parsed, syncToCloud: syncToCloud);
    final client = await _reviveClient(parsed, syncToCloud: syncToCloud);
    return EstimatePdfImportResult(draft: parsed, client: client, exact: exact);
  }

  Future<ClientRecord> _reviveClient(EstimateDraft draft, {required bool syncToCloud}) async {
    final existing = await _clients.findByName(draft.client);
    final client = existing ??
        ClientRecord(
          name: draft.client.trim(),
          project: draft.project,
          source: 'Estimate PDF',
          stage: CrmStage.quotation,
        );
    if (client.project.trim().isEmpty && draft.project.trim().isNotEmpty) {
      client.project = draft.project.trim();
    }
    await _clients.revive(client, syncToCloud: syncToCloud);
    return client;
  }
}

bool _sameEstimate(EstimateDraft a, EstimateDraft b) {
  if (a.id.isNotEmpty && a.id == b.id) return true;
  return a.client.trim().toLowerCase() == b.client.trim().toLowerCase() &&
      a.project.trim().toLowerCase() == b.project.trim().toLowerCase() &&
      a.date.year == b.date.year &&
      a.date.month == b.date.month &&
      a.date.day == b.date.day &&
      a.lines.length == b.lines.length;
}

String? _cleanClient(String? value) {
  final trimmed = value?.trim() ?? '';
  if (trimmed.isEmpty) return null;
  switch (trimmed.toLowerCase()) {
    case 'estimate':
    case 'quotation':
    case 'biconcept':
    case 'client':
    case 'project':
    case 'date':
      return null;
  }
  return trimmed;
}

String _normalizePdfText(String plain) {
  return plain.replaceAll(RegExp(r'[ \t]+'), ' ').replaceAll(RegExp(r'\n+'), '\n').trim();
}

String _runsAsText(List<PdfTextRun>? runs) {
  if (runs == null || runs.isEmpty) return '';
  return runs.map((run) => run.text).join(' ');
}

String? _field(String plain, String label) {
  final next = label.toUpperCase() == 'CLIENT'
      ? 'PROJECT'
      : label.toUpperCase() == 'PROJECT'
          ? 'DATE'
          : null;
  if (next != null) {
    final boxed = RegExp(
      '$label:\\s*(.+?)\\s+$next:',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(plain);
    final boxedValue = boxed?.group(1)?.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (boxedValue != null && boxedValue.isNotEmpty) return boxedValue;
  }
  final match = RegExp('$label:\\s*([^\\n]+)', caseSensitive: false).firstMatch(plain);
  final value = match?.group(1)?.trim();
  if (value != null && value.isNotEmpty) {
    final cut = value.split(RegExp(r'\s{2,}')).first.trim();
    return cut;
  }
  return null;
}

String _companyAddress(String plain) {
  final match = RegExp(
    r'DATE:\s*\d{1,2}[/-]\d{1,2}[/-]\d{4}\s+(.+?)\s+Contact',
    caseSensitive: false,
  ).firstMatch(plain);
  return match?.group(1)?.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
}

String _companyPhone(String plain) {
  final match = RegExp(
    r'Contact\s+no\.\s*:\s*(\+?\d[\d\s]+)',
    caseSensitive: false,
  ).firstMatch(plain);
  return match?.group(1)?.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
}

bool _looksGstExcluded(String plain) {
  final upper = plain.toUpperCase();
  return upper.contains('EXCL. GST') || upper.contains('EXCL GST') || upper.contains('(EXCL. GST)');
}

String _estimateType(String plain) {
  final upper = plain.toUpperCase();
  for (final type in presetEstimateTypes) {
    if (upper.contains(type.toUpperCase())) return type;
  }
  return defaultEstimateType;
}

double? _gstPercent(String plain, {required bool hvac}) {
  final pattern = hvac
      ? RegExp(r'GST\s+(\d+(?:\.\d+)?)%\s+ON\s+HVAC', caseSensitive: false)
      : RegExp(r'GST\s+(\d+(?:\.\d+)?)%(?!\s+ON\s+HVAC)', caseSensitive: false);
  final match = pattern.firstMatch(plain);
  return double.tryParse(match?.group(1) ?? '');
}

List<String> _terms(String plain) {
  final start = plain.toUpperCase().indexOf('OTHER TERMS AND CONDITIONS');
  if (start < 0) return <String>[];
  var chunk = plain.substring(start).replaceFirst(
        RegExp(r'OTHER TERMS AND CONDITIONS-?\s*', caseSensitive: false),
        '',
      );
  chunk = chunk.replaceAll(RegExp(r'\bPage\s+\d+\s+of\s+\d+\b', caseSensitive: false), ' ');
  final cleaned = <String>[];
  for (final raw in ' $chunk'.split(RegExp(r'(?:^|\s)\d+\.\s+'))) {
    var term = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    term = term.replaceFirst(RegExp(r'^\d+\.\s+'), '');
    if (term.isEmpty) continue;
    cleaned.add(term);
  }
  return cleaned;
}

final _tableHeader = RegExp(
  r'S\.NO\.?\s+WORK\s+TYPE\s+DESCRIPTION(?:\s+PICTUR\s*E?)?\s+UNIT\s+QTY\s+UNIT\s+RATE\s+PRICE\s+DISC\s*%\s+NET\s+PRICE',
  caseSensitive: false,
);
final _totalRow = RegExp(
  r'TOTAL\s*\(\s*\d+\s*\)\s+[\d,]+\.?\d*',
  caseSensitive: false,
);
final _pageMark = RegExp(r'\bPage\s+\d+\s+of\s+\d+\b', caseSensitive: false);
final _workTypeHeader = RegExp(
  r'(\d{1,2})\s+([A-Z]{3,}(?:\s+(?:AND|OR|OF|FOR|&|THE|WITH|[A-Z]{3,}))*)',
);
final _unitAnchor = RegExp(
  r'(lumsum|lumpsum|per\s+(?:sqft|pcs|seat|rft|mtr|step|sft|pc|nos))\s+(lumsum|lumpsum|\d[\d,]*(?:\.\d+)?)((?:\s+\d[\d,]*(?:\.\d+)?){0,4})',
  caseSensitive: false,
);
final _scopeCode = RegExp(r'^([A-Z]{1,2})\s+');

List<EstimateLine> _parseLineItemsFromPlain(String plain, EstimateCatalog? catalog) {
  var body = plain;
  final header = _tableHeader.firstMatch(plain);
  if (header != null) {
    body = plain.substring(header.end);
  } else {
    final sno = RegExp(r'S\.NO\.?', caseSensitive: false).firstMatch(plain);
    if (sno == null) return <EstimateLine>[];
    body = plain.substring(sno.end);
  }
  final termsAt = body.toUpperCase().indexOf('OTHER TERMS AND CONDITIONS');
  if (termsAt >= 0) body = body.substring(0, termsAt);
  body = body.replaceAll(_pageMark, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  String? workType;
  var serial = 1;
  final items = <EstimateLine>[];
  var cursor = 0;
  var lineIndex = 0;

  while (cursor < body.length) {
    final rest = body.substring(cursor).trimLeft();
    final skipped = body.length - cursor - rest.length;
    cursor += skipped;
    if (rest.isEmpty) break;

    final total = _totalRow.matchAsPrefix(rest);
    if (total != null) {
      cursor += total.end;
      continue;
    }

    final typeMatch = _workTypeHeader.matchAsPrefix(rest);
    if (typeMatch != null) {
      final afterType = rest.substring(typeMatch.end);
      if (_scopeCode.hasMatch(afterType.trimLeft()) || _unitAnchor.hasMatch(afterType) || afterType.trim().isEmpty) {
        serial = int.tryParse(typeMatch.group(1)!) ?? serial;
        workType = typeMatch.group(2)!.replaceAll(RegExp(r'\s+'), ' ').trim();
        cursor += typeMatch.end;
        continue;
      }
    }

    final unitMatch = _firstUnitAnchor(rest);
    if (unitMatch == null) break;

    var prefix = rest.substring(0, unitMatch.start).trim();
    prefix = prefix.replaceFirst(RegExp(r'^TOTAL\s*\(\s*\d+\s*\)\s+[\d,]+\.?\d*\s*', caseSensitive: false), '');
    final typeInPrefix = _workTypeHeader.matchAsPrefix(prefix);
    if (typeInPrefix != null) {
      serial = int.tryParse(typeInPrefix.group(1)!) ?? serial;
      workType = typeInPrefix.group(2)!.replaceAll(RegExp(r'\s+'), ' ').trim();
      prefix = prefix.substring(typeInPrefix.end).trim();
    }

    final codeMatch = _scopeCode.firstMatch(prefix);
    final code = codeMatch?.group(1);
    final rawName = (codeMatch == null ? prefix : prefix.substring(codeMatch.end)).replaceAll(RegExp(r'\s+'), ' ').trim();
    final split = _splitNameDescription(rawName);

    final unit = _parseUnit(unitMatch.group(1)!);
    final qty = _parseQty(unitMatch.group(2)!);
    final trailing = [
      for (final token in unitMatch.group(3)!.trim().split(RegExp(r'\s+')))
        if (token.isNotEmpty) token,
    ];
    double? rate;
    var disc = 0.0;
    if (trailing.length >= 4) {
      rate = parseNumber(trailing[0]);
      disc = parseNumber(trailing[2]) ?? 0;
    } else if (trailing.isNotEmpty) {
      rate = parseNumber(trailing[0]);
    }

    final type = _matchWorkType(catalog, workType ?? rawName);
    final scope = _matchScope(type, split.$1);
    items.add(
      EstimateLine(
        id: 'pdf_line_${lineIndex++}',
        workTypeId: type?.id ?? (workType == null ? '' : 'name:${workType.toLowerCase()}'),
        workType: type?.name ?? _titleCase(workType ?? split.$1),
        serialNo: type?.serialNo ?? serial,
        scopeId: scope?.id ?? catalogSlug(split.$1),
        workScopeCode: code,
        name: split.$1,
        description: split.$2,
        unit: unit,
        quantity: qty,
        suggestedQuantity: qty,
        quantityConfirmed: qty != null,
        unitRate: rate,
        discountPercent: disc,
        source: LineSource.user,
        custom: scope == null,
      ),
    );
    cursor += unitMatch.end;
  }
  return items;
}

RegExpMatch? _firstUnitAnchor(String text) {
  for (final match in _unitAnchor.allMatches(text)) {
    return match;
  }
  return null;
}

(String, String) _splitNameDescription(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return ('', '');
  final paren = RegExp(r'^(.*?\)\s*)(.+)$').firstMatch(trimmed);
  if (paren != null) {
    final title = paren.group(1)!.trim();
    final rest = paren.group(2)!.trim();
    if (title.length >= 8 && rest.length >= 8) return (title, rest);
  }
  final providing = RegExp(
    r'^(.*?)\s+((?:providing|provided|make\s*-|made of)\b.+)$',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (providing != null) {
    return (providing.group(1)!.trim(), providing.group(2)!.trim());
  }
  return (trimmed, '');
}

WorkTypeSummary? _matchWorkType(EstimateCatalog? catalog, String name) {
  if (catalog == null) return null;
  final needle = name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  if (needle.isEmpty) return null;
  for (final type in catalog.workTypes) {
    final candidate = type.name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (candidate == needle) return type;
  }
  return null;
}

WorkScope? _matchScope(WorkTypeSummary? type, String name) {
  if (type == null) return null;
  final needle = name.trim().toLowerCase();
  for (final scope in type.scopes) {
    if (scope.name.toLowerCase() == needle) return scope;
  }
  return null;
}

String _parseUnit(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return '';
  final lower = trimmed.toLowerCase();
  if (lower == 'lumsum' || lower == 'lumpsum' || lower == 'ls') return 'lumpsum';
  const prefix = 'per ';
  if (lower.startsWith(prefix)) return trimmed.substring(prefix.length).trim();
  return trimmed;
}

double? _parseQty(String value) {
  final lower = value.trim().toLowerCase();
  if (lower.isEmpty) return null;
  if (lower == 'lumsum' || lower == 'lumpsum') return 1;
  return parseNumber(value);
}

DateTime? _parseDate(String? value) {
  if (value == null) return null;
  final match = RegExp(r'(\d{1,2})[/-](\d{1,2})[/-](\d{4})').firstMatch(value);
  if (match == null) return DateTime.tryParse(value);
  return DateTime(
    int.parse(match.group(3)!),
    int.parse(match.group(2)!),
    int.parse(match.group(1)!),
  );
}

String? _clientFromFileName(String? fileName) {
  if (fileName == null) return null;
  final base = fileName.replaceAll('\\', '/').split('/').last;
  final match = RegExp(r'estimate_(.+?)_(\d{2}-\d{2}-\d{4})', caseSensitive: false).firstMatch(base);
  return _cleanClient(match?.group(1)?.replaceAll('_', ' '));
}

DateTime? _dateFromFileName(String? fileName) {
  if (fileName == null) return null;
  final match = RegExp(r'(\d{2})-(\d{2})-(\d{4})').firstMatch(fileName);
  if (match == null) return null;
  return DateTime(int.parse(match.group(3)!), int.parse(match.group(2)!), int.parse(match.group(1)!));
}

String _titleCase(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return trimmed;
  if (trimmed != trimmed.toUpperCase()) return trimmed;
  const keep = {'hvac', 'pop', 'ahu', 'led', 'mcb', 'gi', 'ms', 'pvc', 'isi'};
  const small = {'and', 'or', 'of', 'for', 'the', 'with'};
  final words = trimmed.split(RegExp(r'\s+'));
  return [
    for (var i = 0; i < words.length; i++)
      _titleCaseWord(words[i], first: i == 0, keep: keep, small: small),
  ].join(' ');
}

String _titleCaseWord(
  String word, {
  required bool first,
  required Set<String> keep,
  required Set<String> small,
}) {
  final match = RegExp(r'^([^A-Za-z]*)([A-Za-z]+)(.*)$').firstMatch(word);
  if (match == null) return word;
  final core = match.group(2)!.toLowerCase();
  final cased = keep.contains(core)
      ? core.toUpperCase()
      : (!first && small.contains(core))
          ? core
          : '${core[0].toUpperCase()}${core.substring(1)}';
  return '${match.group(1)}$cased${match.group(3)}';
}
