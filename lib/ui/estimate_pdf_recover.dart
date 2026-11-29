import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../export/estimate_pdf_recovery.dart';
import '../models/estimate_models.dart';

Future<void> recoverEstimatesFromPdf(
  BuildContext context, {
  EstimateCatalog? catalog,
  Future<void> Function()? onDone,
}) async {
  final picked = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['pdf'],
    withData: true,
    allowMultiple: true,
  );
  if (!context.mounted) return;
  if (picked == null || picked.files.isEmpty) return;

  var restored = 0;
  var skipped = 0;
  String? lastClient;
  final errors = <String>[];
  final recovery = EstimatePdfRecovery();

  for (final file in picked.files) {
    try {
      final bytes = await _fileBytes(file);
      if (bytes == null || bytes.isEmpty) {
        errors.add('${file.name}: could not read file');
        continue;
      }
      final result = await recovery.restoreBytes(
        bytes,
        catalog: catalog,
        fileName: file.name,
      );
      lastClient = result.client.name;
      if (result.skipped) {
        skipped += 1;
      } else {
        restored += 1;
      }
    } catch (error) {
      errors.add('${file.name}: $error');
    }
  }

  await onDone?.call();
  if (!context.mounted) return;

  final summary = <String>[
    if (restored > 0) 'Restored $restored estimate${restored == 1 ? '' : 's'}',
    if (skipped > 0) 'Already in the app: $skipped',
    if (lastClient != null && lastClient.trim().isNotEmpty) 'Client: $lastClient',
    if (errors.isNotEmpty) errors.join('\n'),
  ].join('\n');

  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(summary.isEmpty ? 'No estimates recovered.' : summary)),
  );
}

Future<Uint8List?> _fileBytes(PlatformFile file) async {
  if (file.bytes != null && file.bytes!.isNotEmpty) return file.bytes;
  if (kIsWeb) return file.bytes;
  final path = file.path;
  if (path == null || path.isEmpty) return null;
  return File(path).readAsBytes();
}
