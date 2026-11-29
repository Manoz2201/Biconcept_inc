import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class IncomingShareFile {
  const IncomingShareFile({
    required this.path,
    required this.name,
    this.mime = '',
  });

  final String path;
  final String name;
  final String mime;

  bool get isPdf {
    final lower = name.toLowerCase();
    return lower.endsWith('.pdf') || mime.toLowerCase().contains('pdf');
  }

  bool get canCompare {
    final file = name.toLowerCase();
    final type = mime.toLowerCase();
    return isPdf ||
        type.contains('word') ||
        type.contains('excel') ||
        type.contains('sheet') ||
        type.contains('csv') ||
        file.endsWith('.doc') ||
        file.endsWith('.docx') ||
        file.endsWith('.xls') ||
        file.endsWith('.xlsx') ||
        file.endsWith('.csv');
  }

  bool get canRecover => isPdf;

  Future<Uint8List?> readBytes() async {
    if (kIsWeb) return null;
    final file = File(path);
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  static IncomingShareFile? fromMap(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final path = map['path']?.toString() ?? '';
    final name = map['name']?.toString() ?? '';
    if (path.isEmpty) return null;
    return IncomingShareFile(
      path: path,
      name: name.isEmpty ? path.split(RegExp(r'[\\/]')).last : name,
      mime: map['mime']?.toString() ?? '',
    );
  }
}

/// Files shared into BiConcept from other Android apps (Share / Open with).
class IncomingShareInbox extends ChangeNotifier {
  IncomingShareInbox._();

  static final instance = IncomingShareInbox._();

  static const _channel = MethodChannel('com.example.biconcept/incoming_share');
  static const _events = EventChannel('com.example.biconcept/incoming_share_events');

  List<IncomingShareFile> pending = const [];
  bool _started = false;

  Future<void> ensureStarted() async {
    if (_started) return;
    _started = true;
    if (kIsWeb) return;
    if (!Platform.isAndroid) return;
    try {
      final initial = await _channel.invokeMethod<dynamic>('takePending');
      final files = _parse(initial);
      if (files.isNotEmpty) pending = files;
    } on MissingPluginException {
      return;
    } catch (_) {}
    _events.receiveBroadcastStream().listen((event) {
      final files = _parse(event);
      if (files.isEmpty) return;
      pending = files;
      notifyListeners();
    });
    if (pending.isNotEmpty) notifyListeners();
  }

  List<IncomingShareFile> take() {
    final files = pending;
    pending = const [];
    if (files.isNotEmpty) notifyListeners();
    return files;
  }

  static List<IncomingShareFile> _parse(dynamic raw) {
    if (raw is List) {
      return [
        for (final item in raw)
          IncomingShareFile.fromMap(item),
      ].whereType<IncomingShareFile>().toList();
    }
    final single = IncomingShareFile.fromMap(raw);
    return single == null ? const [] : [single];
  }
}
