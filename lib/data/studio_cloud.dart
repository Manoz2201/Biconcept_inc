import 'dart:convert';

import '../features/realty/data/realty_interest_store.dart';
import '../features/realty/data/realty_store.dart';
import '../features/realty/domain/realty_models.dart';
import 'office_store.dart';

const appwriteRealtyTableId = 'realty';
const appwriteRealtyInterestsTableId = 'realty_interests';
const appwriteOfficeTableId = 'office';
const appwriteOfficeRowId = 'current';

Map<String, dynamic> realtyToAppwriteRow(RealtyProject project) {
  return {
    'name': _clip(project.name, 255),
    'city': _clip(project.city, 255),
    'type': _clip(project.type.name, 32),
    'updatedAt': project.updatedAt.toUtc().toIso8601String(),
    'payload': jsonEncode(project.toJson()),
  };
}

RealtyProject realtyFromAppwriteRow(Map<String, dynamic> data, {String? rowId}) {
  final payload = _decodePayload(data['payload']);
  if (payload != null) {
    payload['id'] = payload['id']?.toString().isNotEmpty == true
        ? payload['id']
        : rowId ?? data[r'$id']?.toString();
    return RealtyProject.fromJson(payload);
  }
  return RealtyProject(
    id: rowId ?? data[r'$id']?.toString() ?? '',
    name: data['name']?.toString() ?? '',
    city: data['city']?.toString() ?? '',
    type: RealtyProjectType.fromName(data['type']?.toString()),
    updatedAt: DateTime.tryParse(data['updatedAt']?.toString() ?? ''),
  );
}

Map<String, dynamic> realtyInterestToAppwriteRow(RealtyBuyerInterest interest) {
  return {
    'client': _clip(interest.clientName, 255),
    'project': _clip(interest.projectId, 255),
    'stage': _clip(interest.stage.name, 32),
    'updatedAt': interest.updatedAt.toUtc().toIso8601String(),
    'payload': jsonEncode(interest.toJson()),
  };
}

RealtyBuyerInterest realtyInterestFromAppwriteRow(Map<String, dynamic> data, {String? rowId}) {
  final payload = _decodePayload(data['payload']);
  if (payload != null) {
    payload['id'] = payload['id']?.toString().isNotEmpty == true
        ? payload['id']
        : rowId ?? data[r'$id']?.toString();
    return RealtyBuyerInterest.fromJson(payload);
  }
  return RealtyBuyerInterest(
    id: rowId ?? data[r'$id']?.toString() ?? '',
    clientId: '',
    clientName: data['client']?.toString() ?? '',
    projectId: data['project']?.toString() ?? '',
    stage: RealtyInterestStage.fromName(data['stage']?.toString()),
    updatedAt: DateTime.tryParse(data['updatedAt']?.toString() ?? ''),
  );
}

Map<String, dynamic> officeToAppwriteRow(Map<String, dynamic> payload) {
  final stamp = DateTime.tryParse(payload['updatedAt']?.toString() ?? '') ?? DateTime.now();
  return {
    'updatedAt': stamp.toUtc().toIso8601String(),
    'payload': jsonEncode({...payload, 'updatedAt': stamp.toIso8601String()}),
  };
}

Map<String, dynamic> officeFromAppwriteRow(Map<String, dynamic> data) {
  return _decodePayload(data['payload']) ??
      {
        'updatedAt': data['updatedAt']?.toString(),
        'events': const [],
        'installments': const [],
        'payments': const [],
      };
}

List<RealtyProject> mergeRealtyProjects(List<RealtyProject> local, List<RealtyProject> remote) {
  return _mergeByStamp(
    local,
    remote,
    idOf: (item) => item.id,
    stampOf: (item) => item.updatedAt,
  );
}

List<RealtyBuyerInterest> mergeRealtyInterests(
  List<RealtyBuyerInterest> local,
  List<RealtyBuyerInterest> remote,
) {
  return _mergeByStamp(
    local,
    remote,
    idOf: (item) => item.id,
    stampOf: (item) => item.updatedAt,
  );
}

Map<String, dynamic> mergeOfficePayload(Map<String, dynamic> local, Map<String, dynamic> remote) {
  DateTime stamp(Map<String, dynamic> json) {
    return DateTime.tryParse(json['updatedAt']?.toString() ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0);
  }

  final localNewer = !stamp(local).isBefore(stamp(remote));
  final newer = localNewer ? local : remote;
  final older = localNewer ? remote : local;
  return {
    'updatedAt': (localNewer ? stamp(local) : stamp(remote)).toIso8601String(),
    'events': _mergeMapsById(older['events'], newer['events']),
    'installments': _mergeMapsById(older['installments'], newer['installments']),
    'payments': _mergeMapsById(older['payments'], newer['payments']),
  };
}

Future<void> applyStudioSnapshot({
  required List<RealtyProject> projects,
  required List<RealtyBuyerInterest> interests,
  required Map<String, dynamic> office,
  RealtyStore? realty,
  RealtyInterestStore? realtyInterests,
}) async {
  final projectStore = realty ?? RealtyStore();
  final interestStore = realtyInterests ?? RealtyInterestStore();
  final forgottenProjects = await projectStore.forgottenIds();
  final forgottenInterests = await interestStore.forgottenIds();
  for (final project in projects) {
    if (forgottenProjects.contains(project.id)) continue;
    await projectStore.save(project, touch: false, syncToCloud: false);
  }
  for (final interest in interests) {
    if (forgottenInterests.contains(interest.id)) continue;
    await interestStore.save(interest, touch: false, syncToCloud: false);
  }
  await OfficeStore.instance.applyCloudPayload(office);
}

Future<({List<RealtyProject> projects, List<RealtyBuyerInterest> interests})> dropForgottenStudio({
  required List<RealtyProject> projects,
  required List<RealtyBuyerInterest> interests,
  RealtyStore? realty,
  RealtyInterestStore? realtyInterests,
}) async {
  final forgottenProjects = await (realty ?? RealtyStore()).forgottenIds();
  final forgottenInterests = await (realtyInterests ?? RealtyInterestStore()).forgottenIds();
  return (
    projects: [for (final item in projects) if (!forgottenProjects.contains(item.id)) item],
    interests: [for (final item in interests) if (!forgottenInterests.contains(item.id)) item],
  );
}

List<T> _mergeByStamp<T>(
  List<T> local,
  List<T> remote, {
  required String Function(T item) idOf,
  required DateTime Function(T item) stampOf,
}) {
  final merged = <String, T>{for (final item in remote) idOf(item): item};
  for (final item in local) {
    final id = idOf(item);
    final existing = merged[id];
    if (existing == null || !stampOf(item).isBefore(stampOf(existing))) {
      merged[id] = item;
    }
  }
  return merged.values.toList();
}

List<Map<String, dynamic>> _mergeMapsById(dynamic older, dynamic newer) {
  final merged = <String, Map<String, dynamic>>{};
  void add(dynamic raw) {
    if (raw is! List) return;
    for (final item in raw) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final id = map['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      merged[id] = map;
    }
  }

  add(older);
  add(newer);
  return merged.values.toList();
}

Map<String, dynamic>? _decodePayload(dynamic raw) {
  if (raw is Map) return Map<String, dynamic>.from(raw);
  if (raw is! String || raw.trim().isEmpty) return null;
  final decoded = jsonDecode(raw);
  if (decoded is! Map) return null;
  return Map<String, dynamic>.from(decoded);
}

String _clip(String value, int max) {
  if (value.length <= max) return value;
  return value.substring(0, max);
}
