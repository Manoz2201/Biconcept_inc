import 'dart:async';
import 'dart:io';

import '../models/estimate_document.dart';
import 'cloud_hooks.dart';
import 'json_disk.dart';

class DraftStore {
  static const _deletedFile = '_deleted.json';

  Directory? overrideDirectory;
  final _disk = JsonDisk(
    relativePath: 'biconcept/estimates',
    prefsPrefix: 'biconcept.estimates.',
  );

  void _bind() => _disk.overrideDataDir = overrideDirectory;

  Future<void> save(EstimateDraft draft, {bool syncToCloud = true}) async {
    _bind();
    if (syncToCloud) {
      await _forgetDeleted(draft.id);
    }
    await _disk.writeJson('${draft.id}.json', draft.toJson());
    if (syncToCloud) {
      unawaited(CloudHooks.afterEstimateSave?.call(draft) ?? Future<void>.value());
    }
  }

  Future<EstimateDraft?> load(String id) async {
    _bind();
    final decoded = await _disk.readJson('$id.json');
    if (decoded == null) return null;
    return EstimateDraft.fromJson(decoded);
  }

  Future<List<EstimateDraft>> list() async {
    _bind();
    final names = await _disk.listNames();
    final drafts = <EstimateDraft>[];
    for (final name in names) {
      if (name.startsWith('_')) continue;
      try {
        final decoded = await _disk.readJson(name);
        if (decoded != null) drafts.add(EstimateDraft.fromJson(decoded));
      } catch (_) {}
    }
    drafts.sort((a, b) => b.date.compareTo(a.date));
    final forgotten = await forgottenIds();
    return [for (final draft in drafts) if (!forgotten.contains(draft.id)) draft];
  }

  Future<void> delete(String id, {bool syncToCloud = true}) async {
    _bind();
    await _rememberDeleted(id);
    await _disk.delete('$id.json');
    if (syncToCloud) {
      unawaited(CloudHooks.afterEstimateDelete?.call(id) ?? Future<void>.value());
    }
  }

  Future<Set<String>> forgottenIds() async {
    _bind();
    final raw = await _disk.readJson(_deletedFile) ?? <String, dynamic>{};
    return raw.keys.toSet();
  }

  Future<bool> isForgotten(String id) async {
    return (await forgottenIds()).contains(id);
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

  /// Bring a deleted estimate back. Always clears the tombstone.
  Future<void> revive(EstimateDraft draft, {bool syncToCloud = true}) async {
    _bind();
    await _forgetDeleted(draft.id);
    await save(draft, syncToCloud: syncToCloud);
  }
}
