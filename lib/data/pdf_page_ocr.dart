import 'package:flutter/foundation.dart';

import '../agent/agent_service.dart';
import '../agent/gemini_client.dart';
import 'competitor_quote.dart';
import 'pdf_page_images.dart';
import 'settings_store.dart';

const kGeminiPdfPagePrompt = '''
This is one page of an interior / architecture quotation, rendered as an image.
Extract every priced line item. Output TSV only, no markdown, no commentary.

Columns:
NAME	WORK TYPE	AREA	SPEC	UNIT	QTY	RATE	AMOUNT

Rules:
- Copy names, specs, brands, sizes, units and numbers exactly as printed.
- Skip letterhead, GST, grand totals, signatures, terms and conditions.
- If a column is missing, leave it empty.
- Do not invent items that are not on the page.
''';

/// Renders a competitor PDF page-by-page and reads each image with Gemini vision.
Future<PdfPagesText> readPdfPagesAsQuoteText({
  required Uint8List pdfBytes,
  void Function(String message)? onProgress,
  GeminiClient? client,
}) async {
  final gemini = (await SettingsStore().loadGemini()).sanitized();
  if (client == null && !gemini.isConfigured) {
    throw AgentException(
      'This PDF has no readable text (scanned or encoded fonts). '
      'Add a Gemini API key in Settings so each page can be read as an image, '
      'or upload the quote as Excel or Word.',
    );
  }

  final pages = await rasterPdfPages(pdfBytes, onProgress: onProgress);
  onProgress?.call('Gemini is reading ${pages.length} page image${pages.length == 1 ? '' : 's'}…');

  final owned = client ?? GeminiClient(apiKey: gemini.apiKey, model: gemini.model);
  final parts = <String>[];
  Object? lastError;
  try {
    for (final page in pages) {
      onProgress?.call('Gemini is reading page ${page.index} of ${pages.length}…');
      try {
        final text = await owned.generate(
          prompt: kGeminiPdfPagePrompt,
          images: [GeminiImagePart(bytes: page.bytes)],
          json: false,
          timeout: const Duration(seconds: 60),
          maxOutputTokens: 4096,
        );
        if (text.trim().isNotEmpty) {
          parts.add('--- page ${page.index} ---\n${text.trim()}');
        }
      } catch (error) {
        lastError = error;
      }
    }
  } finally {
    if (client == null) owned.close();
  }

  final joined = parts.join('\n\n').trim();
  if (joined.isEmpty) {
    if (lastError != null) {
      throw AgentException(lastError.toString());
    }
    throw AgentException(
      'Could not read text from the PDF page images. Try Excel or Word, or a clearer scan.',
    );
  }
  return PdfPagesText(text: joined, pageCount: pages.length);
}
