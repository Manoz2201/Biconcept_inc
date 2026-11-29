import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../util/phone_identity.dart';
import 'client_store.dart';
import 'cloud_hooks.dart';

class CallerIdStatus {
  const CallerIdStatus({
    this.available = false,
    this.enabled = false,
    this.hasPhonePermission = false,
    this.hasOverlayPermission = false,
    this.clientCount = 0,
  });

  final bool available;
  final bool enabled;
  final bool hasPhonePermission;
  final bool hasOverlayPermission;
  final int clientCount;
}

/// Pushes the CRM phone book to Android so incoming calls can show a client popup.
class CallerIdService {
  CallerIdService._();

  static final instance = CallerIdService._();
  static const _channel = MethodChannel('com.example.biconcept/caller_id');

  var _installed = false;
  Future<void>? _syncing;

  bool get isSupported => !kIsWeb && Platform.isAndroid;

  void install() {
    if (_installed) return;
    _installed = true;
    final previousSave = CloudHooks.afterClientSave;
    CloudHooks.afterClientSave = (client) async {
      await previousSave?.call(client);
      await sync();
    };
    final previousDelete = CloudHooks.afterClientDelete;
    CloudHooks.afterClientDelete = (id) async {
      await previousDelete?.call(id);
      await sync();
    };
    unawaited(sync());
  }

  Future<CallerIdStatus> status() async {
    if (!isSupported) return const CallerIdStatus();
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('status');
      return CallerIdStatus(
        available: true,
        enabled: raw?['enabled'] == true,
        hasPhonePermission: raw?['hasPhonePermission'] == true,
        hasOverlayPermission: raw?['hasOverlayPermission'] == true,
        clientCount: (raw?['clientCount'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return const CallerIdStatus(available: true);
    }
  }

  Future<bool> setEnabled(bool enabled) async {
    if (!isSupported) return false;
    await sync();
    try {
      final ok = await _channel.invokeMethod<bool>('setEnabled', {'enabled': enabled});
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> sync() {
    return _syncing ??= _syncBody().whenComplete(() => _syncing = null);
  }

  Future<void> _syncBody() async {
    if (!isSupported) return;
    try {
      final clients = await ClientStore().list();
      final entries = [
        for (final client in clients)
          if (phoneLookupKeys(client.phone).isNotEmpty && client.name.trim().isNotEmpty)
            {
              'keys': phoneLookupKeys(client.phone),
              'name': client.name.trim(),
              'project': client.project.trim(),
            },
      ];
      await _channel.invokeMethod<void>('updateDirectory', {'entries': entries});
    } catch (_) {}
  }
}
