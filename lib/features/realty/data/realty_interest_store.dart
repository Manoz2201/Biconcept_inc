import 'dart:async';

import '../../../data/cloud_hooks.dart';
import '../../../data/json_disk.dart';
import '../domain/realty_models.dart';

class RealtyInterestStore {
  RealtyInterestStore({JsonDisk? disk})
      : _disk = disk ??
            JsonDisk(
              relativePath: 'biconcept/realty_interests',
              prefsPrefix: 'biconcept.realty.interests.',
            );

  static const _deletedFile = '_deleted.json';

  final JsonDisk _disk;

  Future<List<RealtyBuyerInterest>> list() async {
    final names = await _disk.listNames();
    final forgotten = await forgottenIds();
    final interests = <RealtyBuyerInterest>[];
    for (final name in names) {
      if (name.startsWith('_')) continue;
      try {
        final json = await _disk.readJson(name);
        if (json == null) continue;
        json['id'] = json['id']?.toString().isNotEmpty == true ? json['id'] : _idFromName(name);
        final interest = RealtyBuyerInterest.fromJson(json);
        if (forgotten.contains(interest.id)) continue;
        interests.add(interest);
      } catch (_) {}
    }
    interests.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return interests;
  }

  Future<RealtyBuyerInterest?> getById(String id) async {
    if ((await forgottenIds()).contains(id)) return null;
    final json = await _disk.readJson('$id.json');
    if (json == null) return null;
    json['id'] = json['id']?.toString().isNotEmpty == true ? json['id'] : id;
    return RealtyBuyerInterest.fromJson(json);
  }

  Future<void> save(RealtyBuyerInterest interest, {bool touch = true, bool syncToCloud = true}) async {
    if (touch) interest.updatedAt = DateTime.now();
    if (syncToCloud) await _forgetDeleted(interest.id);
    await _disk.writeJson('${interest.id}.json', interest.toJson());
    if (syncToCloud) {
      unawaited(CloudHooks.afterRealtyInterestSave?.call(interest) ?? Future<void>.value());
    }
  }

  Future<void> delete(String id, {bool syncToCloud = true}) async {
    await _rememberDeleted(id);
    await _disk.delete('$id.json');
    if (syncToCloud) {
      unawaited(CloudHooks.afterRealtyInterestDelete?.call(id) ?? Future<void>.value());
    }
  }

  Future<Set<String>> forgottenIds() async {
    final raw = await _disk.readJson(_deletedFile) ?? <String, dynamic>{};
    return raw.keys.toSet();
  }

  Future<void> _rememberDeleted(String id) async {
    final raw = await _disk.readJson(_deletedFile) ?? <String, dynamic>{};
    raw[id] = {'id': id, 'deletedAt': DateTime.now().toIso8601String()};
    await _disk.writeJson(_deletedFile, raw);
  }

  Future<void> _forgetDeleted(String id) async {
    final raw = await _disk.readJson(_deletedFile) ?? <String, dynamic>{};
    if (!raw.containsKey(id)) return;
    raw.remove(id);
    await _disk.writeJson(_deletedFile, raw);
  }

  Future<List<RealtyBuyerInterest>> forProject(String projectId) async {
    return [for (final item in await list()) if (item.projectId == projectId) item];
  }

  Future<List<RealtyBuyerInterest>> forUnit(String projectId, String unitId) async {
    return [
      for (final item in await list())
        if (item.projectId == projectId && item.coversUnit(unitId)) item,
    ];
  }

  Future<void> dropProject(String projectId) async {
    for (final item in await forProject(projectId)) {
      await delete(item.id);
    }
  }

  Future<void> dropUnit(String projectId, String unitId) async {
    for (final item in await forProject(projectId)) {
      if (!item.unitIds.contains(unitId)) continue;
      item.unitIds.remove(unitId);
      if (item.unitIds.isEmpty) {
        await delete(item.id);
      } else {
        await save(item);
      }
    }
  }

  String _idFromName(String name) {
    return name.endsWith('.json') ? name.substring(0, name.length - 5) : name;
  }
}
