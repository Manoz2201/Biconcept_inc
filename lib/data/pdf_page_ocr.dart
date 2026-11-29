import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../agent/agent_service.dart';
import '../agent/workers_ai_proxy.dart';
import 'competitor_quote.dart';
import 'pdf_page_images.dart';
import 'settings_store.dart';

const kWorkersAiVisionPrimary = '@cf/meta/llama-3.2-11b-vision-instruct';
const kWorkersAiVisionFallback = '@cf/llava-hf/llava-1.5-7b-hf';
const _visionTimeout = Duration(seconds: 75);

/// Renders a competitor PDF page-by-page and reads each image with Workers AI vision.
Future<PdfPagesText> readPdfPagesAsQuoteText({
  required Uint8List pdfBytes,
  void Function(String message)? onProgress,
}) async {
  final cloudflare = (await SettingsStore().loadCloudflare()).sanitized();
  if (!cloudflare.isConfigured) {
    throw AgentException(
      'This PDF has no readable text (scanned or encoded fonts). '
      'Add Cloudflare Workers AI in Settings so each page can be read as an image, '
      'or upload the quote as Excel or Word.',
    );
  }

  final pages = await rasterPdfPages(pdfBytes, onProgress: onProgress);
  onProgress?.call('Reading ${pages.length} page image${pages.length == 1 ? '' : 's'}…');

  final client = _VisionClient(
    accountId: cloudflare.accountId,
    apiToken: cloudflare.apiToken,
    transport: kIsWeb
        ? appwriteWorkersAiTransport(
            accountId: cloudflare.accountId,
            apiToken: cloudflare.apiToken,
          )
        : null,
  );

  final parts = <String>[];
  Object? lastError;
  try {
    for (final page in pages) {
      onProgress?.call('Reading page ${page.index} of ${pages.length} as an image…');
      try {
        final text = await client.readPage(page);
        if (text.trim().isNotEmpty) {
          parts.add('--- page ${page.index} ---\n$text');
        }
      } catch (error) {
        lastError = error;
      }
    }
  } finally {
    client.close();
  }

  final joined = parts.join('\n\n').trim();
  if (joined.isEmpty) {
    if (lastError != null) throw lastError;
    throw AgentException(
      'Could not read text from the PDF page images. Try Excel or Word, or a clearer scan.',
    );
  }
  return PdfPagesText(text: joined, pageCount: pages.length);
}

class _VisionClient {
  _VisionClient({
    required this.accountId,
    required this.apiToken,
    this.transport,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  final String accountId;
  final String apiToken;
  final WorkersAiTransport? transport;
  final http.Client _http;

  String? _model;
  final _licenseAccepted = <String>{};

  static const _prompt = '''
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

  Future<String> readPage(PdfPagePng page) async {
    final b64 = base64Encode(page.bytes);
    final models = <String>{
      ?_model,
      kWorkersAiVisionPrimary,
      kWorkersAiVisionFallback,
    }.toList();

    Object? lastError;
    for (final model in models) {
      await _acceptLicenseIfNeeded(model);
      for (final payload in _payloadsFor(b64)) {
        try {
          final text = await _post(model, payload);
          _model = model;
          return _stripFence(text);
        } catch (error) {
          lastError = error;
        }
      }
    }
    throw lastError ?? AgentException('Could not read page ${page.index}.');
  }

  List<Map<String, dynamic>> _payloadsFor(String b64) {
    final imagePrompt = {
      'image': b64,
      'prompt': _prompt,
      'max_tokens': 1800,
      'temperature': 0,
    };
    final messages = {
      'messages': [
        {
          'role': 'user',
          'content': [
            {
              'type': 'image_url',
              'image_url': {'url': 'data:image/png;base64,$b64'},
            },
            {'type': 'text', 'text': _prompt},
          ],
        },
      ],
      'max_tokens': 1800,
      'temperature': 0,
    };
    return [imagePrompt, messages];
  }

  Future<void> _acceptLicenseIfNeeded(String model) async {
    if (!model.contains('llama-3.2-11b-vision')) return;
    if (_licenseAccepted.contains(model)) return;
    try {
      await _post(model, {'prompt': 'agree'});
    } catch (_) {}
    _licenseAccepted.add(model);
  }

  Future<String> _post(String model, Map<String, dynamic> payload) async {
    late final WorkersAiResponse response;
    try {
      final custom = transport;
      if (custom != null) {
        response = await custom(model, payload).timeout(_visionTimeout);
      } else {
        final raw = await _http
            .post(
              workersAiRunUri(accountId: accountId, model: model),
              headers: {
                'Authorization': 'Bearer $apiToken',
                'Content-Type': 'application/json',
                'Accept': 'application/json',
              },
              body: jsonEncode(payload),
            )
            .timeout(_visionTimeout);
        response = WorkersAiResponse(statusCode: raw.statusCode, body: raw.body);
      }
    } on TimeoutException {
      throw AgentException('Reading the PDF page image timed out ($model).');
    } on AgentException {
      rethrow;
    } catch (error) {
      throw AgentException('Could not reach Cloudflare to read the page image: $error');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AgentException(
        'Cloudflare Workers AI HTTP ${response.statusCode} ($model).',
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw AgentException('Cloudflare Workers AI returned an unexpected payload.');
    }
    final map = Map<String, dynamic>.from(decoded);
    if (map['success'] is bool && map['success'] == false) {
      throw AgentException('Cloudflare Workers AI error ($model).');
    }
    final result = map['result'];
    if (result is String && result.trim().isNotEmpty) return result;
    if (result is Map) {
      final content = result['response'] ?? result['text'] ?? result['output'] ?? result['description'];
      if (content != null && content.toString().trim().isNotEmpty) {
        return content.toString();
      }
    }
    throw AgentException('Cloudflare Workers AI returned no text ($model).');
  }

  String _stripFence(String raw) {
    var text = raw.trim();
    if (text.startsWith('```')) {
      text = text.replaceFirst(RegExp(r'^```[a-zA-Z0-9]*\s*'), '');
      text = text.replaceFirst(RegExp(r'\s*```$'), '');
    }
    return text.trim();
  }

  void close() => _http.close();
}
