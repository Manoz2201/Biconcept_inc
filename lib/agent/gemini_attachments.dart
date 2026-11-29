import 'dart:io';

import 'package:flutter/foundation.dart';

import '../data/agent_session_store.dart';
import '../data/pdf_page_images.dart';
import 'gemini_client.dart';

const kAgentVisionMaxPages = 4;
const kAgentVisionDpi = 72.0;

/// Renders attached PDFs so Gemini can read scanned competitor quotes.
Future<List<GeminiImagePart>> geminiImagesForAttachments(
  List<AgentAttachment> files, {
  int maxPages = kAgentVisionMaxPages,
}) async {
  if (kIsWeb || files.isEmpty) return const [];
  for (final file in files) {
    if (file.kind != 'pdf') continue;
    final images = await _rasterPath(file.path, maxPages: maxPages);
    if (images.isNotEmpty) return images;
  }
  return const [];
}

Future<Uint8List?> sessionFileBytes(AgentAttachment file) async {
  if (kIsWeb || file.path.isEmpty) return null;
  try {
    final bytes = await File(file.path).readAsBytes();
    return bytes.isEmpty ? null : bytes;
  } catch (_) {
    return null;
  }
}

Future<List<GeminiImagePart>> _rasterPath(String path, {required int maxPages}) async {
  if (path.isEmpty) return const [];
  try {
    final bytes = await File(path).readAsBytes();
    if (bytes.isEmpty) return const [];
    final pages = await rasterPdfPages(
      bytes,
      maxPages: maxPages,
      dpi: kAgentVisionDpi,
    );
    return [for (final page in pages) GeminiImagePart(bytes: page.bytes)];
  } catch (_) {
    return const [];
  }
}
