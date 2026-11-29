import 'dart:async';
import 'dart:io';

import '../models/client_record.dart';
import '../models/estimate_document.dart';
import 'cloud_hooks.dart';
import 'json_disk.dart';

class ClientStore {
  static const _deletedFile = '_deleted.json';

  Directory? overrideDirectory;
  final _disk = JsonDisk(
    relativePath: 'biconcept/clients',
    prefsPrefix: 'biconcept.clients.',
  );

  void _bind() => _disk.overrideDataDir = overrideDirectory;

  Future<void> save(ClientRecord client, {bool touch = true, bool syncToCloud = true}) async {
    if (touch) client.updatedAt = DateTime.now();
    _bind();
    if (syncToCloud) {
      await _forgetDeleted(
        id: client.id,
        name: client.name,
        email: client.email,
      );
    }
    await _disk.writeJson('${client.id}.json', client.toJson());
    if (syncToCloud) {
      unawaited(CloudHooks.afterClientSave?.call(client) ?? Future<void>.value());
    }
  }

  Future<ClientRecord?> findByName(String name) async {
    final needle = name.trim().toLowerCase();
    if (needle.isEmpty) return null;
    for (final client in await list()) {
      if (client.name.trim().toLowerCase() == needle) return client;
    }
    return null;
  }

  Future<List<ClientRecord>> list() async {
    _bind();
    final names = await _disk.listNames();
    final clients = <ClientRecord>[];
    for (final name in names) {
      if (name.startsWith('_')) continue;
      try {
        final json = await _disk.readJson(name);
        if (json == null) continue;
        json['id'] = clientIdFromJson(json) ?? _idFromName(name);
        clients.add(ClientRecord.fromJson(json));
      } catch (_) {}
    }
    clients.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final forgotten = await forgottenIndex();
    return [for (final client in clients) if (!forgotten.matches(client)) client];
  }

  String _idFromName(String name) {
    return name.endsWith('.json') ? name.substring(0, name.length - 5) : name;
  }

  Future<void> delete(String id, {bool syncToCloud = true}) async {
    _bind();
    final existing = await _byId(id);
    await _rememberDeleted(
      id: id,
      name: existing?.name,
      email: existing?.email,
    );
    await _disk.delete('$id.json');
    if (syncToCloud) {
      unawaited(CloudHooks.afterClientDelete?.call(id) ?? Future<void>.value());
    }
  }

  Future<ForgottenClients> forgottenIndex() async {
    _bind();
    final raw = await _disk.readJson(_deletedFile) ?? <String, dynamic>{};
    final ids = <String>{};
    final names = <String>{};
    final emails = <String>{};
    for (final entry in raw.entries) {
      ids.add(entry.key);
      final value = entry.value;
      if (value is! Map) continue;
      final name = value['name']?.toString().trim().toLowerCase() ?? '';
      final email = value['email']?.toString().trim().toLowerCase() ?? '';
      if (name.isNotEmpty) names.add(name);
      if (email.isNotEmpty) emails.add(email);
    }
    return ForgottenClients(ids: ids, names: names, emails: emails);
  }

  Future<bool> isForgotten(ClientRecord client) async {
    return (await forgottenIndex()).matches(client);
  }

  Future<ClientRecord?> _byId(String id) async {
    final json = await _disk.readJson('$id.json');
    if (json == null) return null;
    json['id'] = clientIdFromJson(json) ?? id;
    return ClientRecord.fromJson(json);
  }

  Future<void> _rememberDeleted({required String id, String? name, String? email}) async {
    final raw = await _disk.readJson(_deletedFile) ?? <String, dynamic>{};
    raw[id] = {
      'id': id,
      'name': name?.trim().toLowerCase() ?? '',
      'email': email?.trim().toLowerCase() ?? '',
      'deletedAt': DateTime.now().toIso8601String(),
    };
    await _disk.writeJson(_deletedFile, raw);
  }

  Future<void> _forgetDeleted({required String id, String? name, String? email}) async {
    final raw = await _disk.readJson(_deletedFile) ?? <String, dynamic>{};
    if (raw.isEmpty) return;
    final nameKey = name?.trim().toLowerCase() ?? '';
    final emailKey = email?.trim().toLowerCase() ?? '';
    raw.removeWhere((key, value) {
      if (key == id) return true;
      if (value is! Map) return false;
      final storedName = value['name']?.toString().trim().toLowerCase() ?? '';
      final storedEmail = value['email']?.toString().trim().toLowerCase() ?? '';
      return (nameKey.isNotEmpty && storedName == nameKey) ||
          (emailKey.isNotEmpty && storedEmail == emailKey);
    });
    await _disk.writeJson(_deletedFile, raw);
  }

  /// Bring a deleted client back. Always clears the name/id tombstone.
  Future<void> revive(ClientRecord client, {bool syncToCloud = true}) async {
    _bind();
    await _forgetDeleted(id: client.id, name: client.name, email: client.email);
    await save(client, syncToCloud: syncToCloud);
  }

  Future<int> mergeRemoteLeads(List<ClientRecord> remote) async {
    if (remote.isEmpty) return 0;
    final existing = await list();
    final ids = {for (final client in existing) client.id};
    final emails = {
      for (final client in existing)
        if (client.email.trim().isNotEmpty) client.email.trim().toLowerCase(): client,
    };
    final forgotten = await forgottenIndex();
    var added = 0;
    for (final lead in remote) {
      if (forgotten.matches(lead)) continue;
      final email = lead.email.trim().toLowerCase();
      ClientRecord? match;
      if (ids.contains(lead.id)) {
        for (final item in existing) {
          if (item.id == lead.id) {
            match = item;
            break;
          }
        }
      } else if (email.isNotEmpty) {
        match = emails[email];
      }
      if (match != null) {
        var changed = false;
        if (match.phone.trim().isEmpty && lead.phone.trim().isNotEmpty) {
          match.phone = lead.phone.trim();
          changed = true;
        }
        if (match.email.trim().isEmpty && lead.email.trim().isNotEmpty) {
          match.email = lead.email.trim();
          changed = true;
        }
        if (match.project.trim().isEmpty && lead.project.trim().isNotEmpty) {
          match.project = lead.project.trim();
          changed = true;
        }
        if (changed) await save(match, touch: false, syncToCloud: false);
        continue;
      }
      await save(lead, syncToCloud: false);
      ids.add(lead.id);
      if (email.isNotEmpty) emails[email] = lead;
      added++;
    }
    return added;
  }

  Future<void> syncFromEstimates(List<EstimateDraft> drafts) async {
    final existing = await list();
    final forgotten = await forgottenIndex();
    final byName = {
      for (final client in existing) client.name.trim().toLowerCase(): client,
    };
    for (final draft in drafts) {
      final name = draft.client.trim();
      if (name.isEmpty) continue;
      final key = name.toLowerCase();
      if (forgotten.matchesName(key)) continue;
      final current = byName[key];
      if (current != null) {
        var changed = false;
        if (current.project.trim().isEmpty && draft.project.trim().isNotEmpty) {
          current.project = draft.project.trim();
          changed = true;
        }
        if (changed) await save(current, touch: false, syncToCloud: false);
        continue;
      }
      final created = ClientRecord(
        name: name,
        project: draft.project,
        stage: switch (draft.status) {
          EstimateStatus.finalized => CrmStage.won,
          EstimateStatus.completed => CrmStage.quotation,
          EstimateStatus.drafted => CrmStage.lead,
        },
      );
      byName[key] = created;
      await save(created);
    }
  }
}

class ForgottenClients {
  const ForgottenClients({
    required this.ids,
    required this.names,
    required this.emails,
  });

  final Set<String> ids;
  final Set<String> names;
  final Set<String> emails;

  bool matches(ClientRecord client) {
    if (ids.contains(client.id)) return true;
    final name = client.name.trim().toLowerCase();
    if (name.isNotEmpty && names.contains(name)) return true;
    final email = client.email.trim().toLowerCase();
    return email.isNotEmpty && emails.contains(email);
  }

  bool matchesName(String name) {
    final key = name.trim().toLowerCase();
    return key.isNotEmpty && names.contains(key);
  }
}
