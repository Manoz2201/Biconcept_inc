import 'dart:async';

import '../../../data/cloud_hooks.dart';
import '../../../data/json_disk.dart';
import '../domain/realty_models.dart';

class RealtyStore {
  RealtyStore({JsonDisk? disk})
      : _disk = disk ??
            JsonDisk(
              relativePath: 'biconcept/realty',
              prefsPrefix: 'biconcept.realty.',
            );

  static const _deletedFile = '_deleted.json';

  final JsonDisk _disk;

  Future<List<RealtyProject>> list() async {
    final names = await _disk.listNames();
    final forgotten = await forgottenIds();
    final projects = <RealtyProject>[];
    for (final name in names) {
      if (name.startsWith('_')) continue;
      try {
        final json = await _disk.readJson(name);
        if (json == null) continue;
        json['id'] = json['id']?.toString().isNotEmpty == true ? json['id'] : _idFromName(name);
        final project = RealtyProject.fromJson(json);
        if (forgotten.contains(project.id)) continue;
        projects.add(project);
      } catch (_) {}
    }
    projects.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return projects;
  }

  Future<RealtyProject?> getById(String id) async {
    if ((await forgottenIds()).contains(id)) return null;
    final json = await _disk.readJson('$id.json');
    if (json == null) return null;
    json['id'] = json['id']?.toString().isNotEmpty == true ? json['id'] : id;
    return RealtyProject.fromJson(json);
  }

  Future<void> save(RealtyProject project, {bool touch = true, bool syncToCloud = true}) async {
    if (touch) project.updatedAt = DateTime.now();
    if (syncToCloud) await _forgetDeleted(project.id);
    await _disk.writeJson('${project.id}.json', project.toJson());
    if (syncToCloud) {
      unawaited(CloudHooks.afterRealtySave?.call(project) ?? Future<void>.value());
    }
  }

  Future<void> delete(String id, {bool syncToCloud = true}) async {
    await _rememberDeleted(id);
    await _disk.delete('$id.json');
    if (syncToCloud) {
      unawaited(CloudHooks.afterRealtyDelete?.call(id) ?? Future<void>.value());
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

  String _idFromName(String name) {
    return name.endsWith('.json') ? name.substring(0, name.length - 5) : name;
  }
}
