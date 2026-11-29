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
    extractPdfPlainText(bytes),
    runs: extractPdfTextRuns(bytes),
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
  final lines = clusterPdfTextLines(runs ?? const []);
  var client = _cleanClient(_labeledValue(lines, plain, 'CLIENT')) ?? _clientFromFileName(fileName);
  if (client == null || client.trim().isEmpty) {
    throw EstimatePdfImportException(
      'Could not read a client name from this PDF. Use a BiConcept estimate export.',
    );
  }
  final project = _labeledValue(lines, plain, 'PROJECT') ?? '';
  final date = _parseDate(_labeledValue(lines, plain, 'DATE')) ?? _dateFromFileName(fileName) ?? DateTime.now();
  final estimateType = _estimateType(plain);
  final gst = _gstPercent(plain, hvac: false);
  final hvacGst = _gstPercent(plain, hvac: true);
  final terms = _terms(plain);
  final items = _parseLineItems(lines, catalog);
  return EstimateDraft(
    id: 'pdf_${date.millisecondsSinceEpoch}',
    client: _titleCase(client),
    project: _titleCase(project),
    date: date,
    estimateType: estimateType,
    gstPercent: gst ?? catalog?.defaults.gstPercent ?? 18,
    hvacGstPercent: hvacGst ?? catalog?.defaults.hvacGstPercent ?? 28,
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

String? _labeledValue(List<PdfTextLine> lines, String plain, String label) {
  final prefix = '$label:';
  for (final line in lines) {
    final joined = line.text;
    final index = joined.toUpperCase().indexOf(prefix);
    if (index >= 0) {
      final value = joined.substring(index + prefix.length).trim();
      if (value.isNotEmpty) return value;
    }
    for (var i = 0; i < line.runs.length; i++) {
      final text = line.runs[i].text.trim();
      if (text.toUpperCase() == prefix || text.toUpperCase() == label) {
        final rest = line.runs.skip(i + 1).map((run) => run.text).join(' ').trim();
        if (rest.isNotEmpty) return rest;
      }
      if (text.toUpperCase().startsWith(prefix)) {
        final value = text.substring(prefix.length).trim();
        if (value.isNotEmpty) return value;
      }
    }
  }
  final match = RegExp('$label:\\s*([^\\n]+)', caseSensitive: false).firstMatch(plain);
  final value = match?.group(1)?.trim();
  if (value != null && value.isNotEmpty) return value;
  final wrapped = RegExp('$label:\\s*\\n\\s*([^\\n]+)', caseSensitive: false).firstMatch(plain);
  return wrapped?.group(1)?.trim();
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
  if (start < 0) return const [];
  final chunk = plain.substring(start);
  return [
    for (final match in RegExp(r'^\s*\d+\.\s+(.+)$', multiLine: true).allMatches(chunk))
      match.group(1)!.trim(),
  ];
}

List<EstimateLine> _parseLineItems(List<PdfTextLine> lines, EstimateCatalog? catalog) {
  var headerIndex = -1;
  var headers = <_Column>[];
  for (var i = 0; i < lines.length; i++) {
    final upper = lines[i].text.toUpperCase();
    if (upper.contains('S.NO') && upper.contains('WORK TYPE') && upper.contains('NET PRICE')) {
      headerIndex = i;
      headers = _columnsFrom(lines[i]);
      break;
    }
  }
  if (headerIndex < 0 || headers.isEmpty) return _fallbackItems(lines, catalog);

  String? workType;
  int serial = 1;
  String? area;
  String? areaCode;
  final items = <EstimateLine>[];
  var lineIndex = 0;
  for (var i = headerIndex + 1; i < lines.length; i++) {
    final line = lines[i];
    final text = line.text.trim();
    if (text.isEmpty) continue;
    final upper = text.toUpperCase();
    if (upper.startsWith('OTHER TERMS') || upper.startsWith('PAGE ')) break;
    if (upper.startsWith('GRAND TOTAL') || upper.startsWith('TOTAL PROJECT')) continue;
    if (RegExp(r'^TOTAL\s*\(', caseSensitive: false).hasMatch(upper)) continue;

    final cells = _cellsFor(line.runs, headers);
    final sno = (cells['S.NO.'] ?? cells['S.NO'] ?? '').trim();
    final typeOrName = (cells['WORK TYPE'] ?? '').trim();
    final description = (cells['DESCRIPTION'] ?? '').trim();
    final unit = (cells['UNIT'] ?? '').trim();
    final qty = (cells['QTY'] ?? '').trim();
    final rate = (cells['UNIT RATE'] ?? '').trim();
    final disc = (cells['DISC %'] ?? cells['DISC%'] ?? '').trim();
    final numericTail = qty.isNotEmpty || rate.isNotEmpty || unit.isNotEmpty;

    if (!numericTail && typeOrName.isNotEmpty) {
      if (RegExp(r'^\d+$').hasMatch(sno)) {
        workType = typeOrName;
        serial = int.tryParse(sno) ?? serial;
        area = null;
        areaCode = null;
        continue;
      }
      if (sno.isNotEmpty) {
        area = typeOrName;
        areaCode = sno;
        continue;
      }
    }
    if (!numericTail) continue;

    final type = _matchWorkType(catalog, workType ?? typeOrName);
    final scope = _matchScope(type, typeOrName);
    final parsedUnit = _parseUnit(unit);
    final parsedQty = _parseQty(qty);
    items.add(
      EstimateLine(
        id: 'pdf_line_${lineIndex++}',
        workTypeId: type?.id ?? (workType == null ? '' : 'name:${workType.toLowerCase()}'),
        workType: type?.name ?? workType ?? typeOrName,
        serialNo: type?.serialNo ?? serial,
        scopeId: scope?.id ?? catalogSlug(typeOrName),
        workScopeCode: sno.isEmpty ? null : sno,
        name: typeOrName,
        description: description,
        unit: parsedUnit,
        area: area,
        areaCode: areaCode,
        quantity: parsedQty,
        suggestedQuantity: parsedQty,
        quantityConfirmed: parsedQty != null,
        unitRate: parseNumber(rate),
        discountPercent: parseNumber(disc) ?? 0,
        source: LineSource.user,
        custom: scope == null,
      ),
    );
  }
  return items;
}

List<EstimateLine> _fallbackItems(List<PdfTextLine> lines, EstimateCatalog? catalog) {
  return const [];
}

class _Column {
  const _Column(this.name, this.x);
  final String name;
  final double x;
}

List<_Column> _columnsFrom(PdfTextLine header) {
  return [
    for (final run in header.runs)
      if (run.text.trim().isNotEmpty) _Column(run.text.trim().toUpperCase(), run.x),
  ];
}

Map<String, String> _cellsFor(List<PdfTextRun> runs, List<_Column> headers) {
  final cells = {for (final col in headers) col.name: ''};
  if (headers.isEmpty) return cells;
  for (final run in runs) {
    final text = run.text.trim();
    if (text.isEmpty) continue;
    var chosen = headers.first;
    for (final col in headers) {
      if (col.x <= run.x + 6) chosen = col;
    }
    final current = cells[chosen.name] ?? '';
    cells[chosen.name] = current.isEmpty ? text : '$current $text';
  }
  return cells;
}

WorkTypeSummary? _matchWorkType(EstimateCatalog? catalog, String name) {
  if (catalog == null) return null;
  final needle = name.trim().toLowerCase();
  if (needle.isEmpty) return null;
  for (final type in catalog.workTypes) {
    if (type.name.toLowerCase() == needle) return type;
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
  return trimmed.toLowerCase().split(RegExp(r'\s+')).map((word) {
    if (word.isEmpty) return word;
    return '${word[0].toUpperCase()}${word.substring(1)}';
  }).join(' ');
}
