import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

const kGeminiDefaultModel = 'gemini-3.8-flash';
const kGeminiFastModel = 'gemini-3.5-flash-lite';
const kGeminiFallbackModels = [
  'gemini-3.5-flash-lite',
  'gemini-3.6-flash',
  'gemini-3.8-flash',
  'gemini-3.1-flash-lite',
  'gemini-4-hydrogen',
];
const kGeminiHost = 'generativelanguage.googleapis.com';

class GeminiModelChoice {
  const GeminiModelChoice(this.id, this.label);
  final String id;
  final String label;
}

const kGeminiModelChoices = [
  GeminiModelChoice('gemini-3.8-flash', 'gemini-3.8-flash (recommended)'),
  GeminiModelChoice('gemini-3.6-flash', 'gemini-3.6-flash (fast)'),
  GeminiModelChoice('gemini-3.5-flash-lite', 'gemini-3.5-flash-lite (cheap)'),
  GeminiModelChoice('gemini-4-hydrogen', 'gemini-4-hydrogen (latest)'),
];

String canonicalizeGeminiModel(String raw) {
  final id = raw.trim();
  if (kGeminiModelChoices.any((choice) => choice.id == id)) return id;
  final lower = id.toLowerCase();
  if (lower.contains('lite')) return kGeminiFastModel;
  return kGeminiDefaultModel;
}

class GeminiException implements Exception {
  GeminiException(this.message);
  final String message;
  @override
  String toString() => message;
}

class GeminiPingResult {
  const GeminiPingResult({required this.message, this.resolvedModel});
  final String message;
  final String? resolvedModel;
  bool get ok => message.toLowerCase().startsWith('gemini is ready');
}

class GeminiFunctionCall {
  const GeminiFunctionCall({required this.name, this.args = const {}});
  final String name;
  final Map<String, dynamic> args;
}

class GeminiTurn {
  const GeminiTurn({this.text = '', this.functionCalls = const []});
  final String text;
  final List<GeminiFunctionCall> functionCalls;
  bool get hasFunctionCalls => functionCalls.isNotEmpty;
}

class GeminiImagePart {
  const GeminiImagePart({required this.bytes, this.mimeType = 'image/png'});
  final Uint8List bytes;
  final String mimeType;
}

/// Gemini generateContent over REST. No Google SDK.
class GeminiClient {
  GeminiClient({
    required this.apiKey,
    this.model = kGeminiDefaultModel,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  final String apiKey;
  final String model;
  final http.Client _http;

  Future<String> generate({
    required String prompt,
    List<GeminiImagePart> images = const [],
    bool json = true,
    Duration timeout = const Duration(seconds: 120),
  }) async {
    final key = apiKey.trim();
    if (key.isEmpty) {
      throw GeminiException('Add a Gemini API key in Settings to run AI competitor compare.');
    }
    final models = <String>{
      canonicalizeGeminiModel(model),
      ...kGeminiFallbackModels,
    }.toList();
    Object? lastError;
    for (final id in models) {
      try {
        return await _post(
          modelId: id,
          prompt: prompt,
          images: images,
          json: json,
          timeout: timeout,
        );
      } catch (error) {
        lastError = error;
        if (!_isRetryable(error)) rethrow;
      }
    }
    throw lastError ?? GeminiException('Gemini returned no text.');
  }

  Future<GeminiTurn> generateTurn({
    required List<Map<String, dynamic>> contents,
    List<Map<String, dynamic>> functionDeclarations = const [],
    String system = '',
    Duration timeout = const Duration(seconds: 90),
    int maxOutputTokens = 4096,
  }) async {
    final key = apiKey.trim();
    if (key.isEmpty) {
      throw GeminiException('Add a Gemini API key in Settings to use the in-app agent.');
    }
    final models = <String>{
      canonicalizeGeminiModel(model),
      kGeminiFastModel,
      ...kGeminiFallbackModels,
    }.toList();
    Object? lastError;
    for (final id in models) {
      try {
        return await _postTurn(
          modelId: id,
          contents: contents,
          functionDeclarations: functionDeclarations,
          system: system,
          timeout: timeout,
          maxOutputTokens: maxOutputTokens,
        );
      } catch (error) {
        lastError = error;
        if (!_isRetryable(error)) rethrow;
      }
    }
    throw lastError ?? GeminiException('Gemini returned no text.');
  }

  Future<GeminiPingResult> ping() async {
    final keyOk = await _keyAccepted();
    final selected = canonicalizeGeminiModel(model);
    final models = <String>{
      kGeminiFastModel,
      selected,
      ...kGeminiFallbackModels,
    }.toList();
    Object? lastError;
    for (final id in models) {
      try {
        final text = await _post(
          modelId: id,
          prompt: 'Reply with the single word ok.',
          images: const [],
          json: false,
          timeout: const Duration(seconds: 40),
          maxOutputTokens: 256,
        );
        final ready = text.toLowerCase().contains('ok');
        final switched = id != selected;
        return GeminiPingResult(
          message: ready
              ? (switched ? 'Gemini is ready. Using $id because $selected was too slow.' : 'Gemini is ready.')
              : 'Gemini answered, but the reply was unexpected.',
          resolvedModel: id,
        );
      } catch (error) {
        lastError = error;
        if (!_isRetryable(error)) rethrow;
      }
    }
    if (keyOk) {
      return const GeminiPingResult(
        message: 'Gemini is ready. The API key works; generate is slow so compare will use Flash-Lite.',
        resolvedModel: kGeminiFastModel,
      );
    }
    throw lastError ?? GeminiException('Gemini timed out. Try gemini-3.5-flash-lite.');
  }

  Future<bool> _keyAccepted() async {
    final uri = Uri(
      scheme: 'https',
      host: kGeminiHost,
      pathSegments: ['v1beta', 'models'],
      queryParameters: {'key': apiKey.trim()},
    );
    try {
      final response = await _http.get(uri, headers: {'Accept': 'application/json'}).timeout(const Duration(seconds: 12));
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw GeminiException(_httpMessage(response.statusCode, 'models', response.body));
      }
      return response.statusCode >= 200 && response.statusCode < 300;
    } on GeminiException {
      rethrow;
    } catch (_) {
      return false;
    }
  }

  Future<String> _post({
    required String modelId,
    required String prompt,
    required List<GeminiImagePart> images,
    required bool json,
    required Duration timeout,
    int maxOutputTokens = 8192,
  }) async {
    final uri = Uri(
      scheme: 'https',
      host: kGeminiHost,
      pathSegments: ['v1beta', 'models', '$modelId:generateContent'],
      queryParameters: {'key': apiKey.trim()},
    );
    final parts = <Map<String, dynamic>>[
      {'text': prompt},
      for (final image in images)
        {
          'inlineData': {
            'mimeType': image.mimeType,
            'data': base64Encode(image.bytes),
          },
        },
    ];
    Future<http.Response> send({required bool includeThinking}) {
      return _http.post(
        uri,
        headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
        body: jsonEncode({
          'contents': [
            {'role': 'user', 'parts': parts},
          ],
          'generationConfig': {
            'temperature': 0.15,
            'maxOutputTokens': maxOutputTokens,
            if (json) 'responseMimeType': 'application/json',
            if (includeThinking) 'thinkingConfig': _thinkingConfig(modelId),
          },
        }),
      );
    }

    late http.Response response;
    try {
      response = await send(includeThinking: true).timeout(timeout);
      if (response.statusCode == 400) {
        response = await send(includeThinking: false).timeout(timeout);
      }
    } on TimeoutException {
      throw GeminiException('Gemini timed out ($modelId).');
    } catch (error) {
      if (error is GeminiException) rethrow;
      throw GeminiException('Could not reach Gemini: $error');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw GeminiException(_httpMessage(response.statusCode, modelId, response.body));
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) throw GeminiException('Gemini returned an unexpected payload.');
    final text = _textFrom(Map<String, dynamic>.from(decoded));
    if (text.trim().isEmpty) throw GeminiException('Gemini returned no text ($modelId).');
    return text.trim();
  }

  Future<GeminiTurn> _postTurn({
    required String modelId,
    required List<Map<String, dynamic>> contents,
    required List<Map<String, dynamic>> functionDeclarations,
    required String system,
    required Duration timeout,
    required int maxOutputTokens,
  }) async {
    final uri = Uri(
      scheme: 'https',
      host: kGeminiHost,
      pathSegments: ['v1beta', 'models', '$modelId:generateContent'],
      queryParameters: {'key': apiKey.trim()},
    );
    Map<String, dynamic> body({required bool includeThinking}) {
      return {
        if (system.trim().isNotEmpty)
          'systemInstruction': {
            'parts': [
              {'text': system.trim()},
            ],
          },
        'contents': contents,
        'generationConfig': {
          'temperature': 0.2,
          'maxOutputTokens': maxOutputTokens,
          if (includeThinking) 'thinkingConfig': _thinkingConfig(modelId),
        },
        if (functionDeclarations.isNotEmpty)
          'tools': [
            {'functionDeclarations': functionDeclarations},
          ],
      };
    }

    late http.Response response;
    try {
      response = await _http
          .post(
            uri,
            headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
            body: jsonEncode(body(includeThinking: true)),
          )
          .timeout(timeout);
      if (response.statusCode == 400) {
        response = await _http
            .post(
              uri,
              headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
              body: jsonEncode(body(includeThinking: false)),
            )
            .timeout(timeout);
      }
    } on TimeoutException {
      throw GeminiException('Gemini timed out ($modelId).');
    } catch (error) {
      if (error is GeminiException) rethrow;
      throw GeminiException('Could not reach Gemini: $error');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw GeminiException(_httpMessage(response.statusCode, modelId, response.body));
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) throw GeminiException('Gemini returned an unexpected payload.');
    final turn = _turnFrom(Map<String, dynamic>.from(decoded));
    if (turn.text.trim().isEmpty && turn.functionCalls.isEmpty) {
      throw GeminiException('Gemini returned no text ($modelId).');
    }
    return turn;
  }

  GeminiTurn _turnFrom(Map<String, dynamic> body) {
    final candidates = body['candidates'];
    if (candidates is! List || candidates.isEmpty) return const GeminiTurn();
    final first = candidates.first;
    if (first is! Map) return const GeminiTurn();
    final content = first['content'];
    if (content is! Map) return const GeminiTurn();
    final parts = content['parts'];
    if (parts is! List) return const GeminiTurn();
    final buffer = StringBuffer();
    final calls = <GeminiFunctionCall>[];
    for (final part in parts) {
      if (part is! Map) continue;
      if (part['text'] != null) buffer.write(part['text']);
      final call = part['functionCall'];
      if (call is Map) {
        final name = call['name']?.toString().trim() ?? '';
        if (name.isEmpty) continue;
        final rawArgs = call['args'];
        calls.add(
          GeminiFunctionCall(
            name: name,
            args: rawArgs is Map ? Map<String, dynamic>.from(rawArgs) : const {},
          ),
        );
      }
    }
    return GeminiTurn(text: buffer.toString().trim(), functionCalls: calls);
  }

  Map<String, dynamic> _thinkingConfig(String modelId) {
    final id = modelId.toLowerCase();
    if (id.contains('lite') || id.contains('3.6-flash')) {
      return {'thinkingLevel': 'minimal'};
    }
    if (id.contains('2.5')) {
      return {'thinkingBudget': 0};
    }
    return {'thinkingLevel': 'low'};
  }

  String _textFrom(Map<String, dynamic> body) {
    final candidates = body['candidates'];
    if (candidates is! List || candidates.isEmpty) {
      return '';
    }
    final first = candidates.first;
    if (first is! Map) return '';
    final content = first['content'];
    if (content is! Map) return '';
    final parts = content['parts'];
    if (parts is! List) return '';
    final buffer = StringBuffer();
    for (final part in parts) {
      if (part is Map && part['text'] != null) buffer.write(part['text']);
    }
    return buffer.toString();
  }

  String _httpMessage(int status, String modelId, String body) {
    if (status == 401 || status == 403) {
      return 'Gemini rejected the API key. Create a Google AI Studio key and paste it in Settings.';
    }
    if (status == 404) {
      return 'Gemini model $modelId is no longer available. Choose Gemini 3.8 Flash in Settings.';
    }
    if (status == 429) {
      return 'Gemini rate-limited this key. Wait a minute and try again.';
    }
    var detail = body.trim();
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final error = decoded['error'];
        if (error is Map && error['message'] != null) detail = error['message'].toString();
      }
    } catch (_) {}
    if (detail.length > 180) detail = detail.substring(0, 180);
    return 'Gemini HTTP $status ($modelId): $detail';
  }

  bool _isRetryable(Object error) {
    final text = error.toString().toLowerCase();
    return text.contains('http 404') ||
        text.contains('http 400') ||
        text.contains('http 429') ||
        text.contains('http 500') ||
        text.contains('http 503') ||
        text.contains('not found') ||
        text.contains('no longer available') ||
        text.contains('timed out') ||
        text.contains('timeout') ||
        text.contains('could not reach') ||
        text.contains('returned no text');
  }

  void close() => _http.close();
}

List<Map<String, dynamic>> geminiFunctionDeclarations(List<Map<String, dynamic>> openAiTools) {
  return [
    for (final tool in openAiTools)
      if (tool['function'] is Map) _geminiFunction(Map<String, dynamic>.from(tool['function'] as Map)),
  ];
}

Map<String, dynamic> _geminiFunction(Map<String, dynamic> function) {
  return {
    'name': function['name'],
    'description': function['description'] ?? '',
    'parameters': geminiJsonSchema(function['parameters']),
  };
}

Map<String, dynamic> geminiJsonSchema(dynamic raw) {
  if (raw is! Map) {
    return {'type': 'OBJECT', 'properties': <String, dynamic>{}};
  }
  final map = Map<String, dynamic>.from(raw);
  final type = (map['type']?.toString() ?? 'object').toUpperCase();
  final out = <String, dynamic>{
    'type': switch (type) {
      'STRING' || 'NUMBER' || 'INTEGER' || 'BOOLEAN' || 'ARRAY' || 'OBJECT' => type,
      _ => 'OBJECT',
    },
  };
  if (map['description'] != null) out['description'] = map['description'];
  if (map['properties'] is Map) {
    out['properties'] = {
      for (final entry in Map<String, dynamic>.from(map['properties'] as Map).entries)
        entry.key.toString(): geminiJsonSchema(entry.value),
    };
  }
  if (map['items'] != null) out['items'] = geminiJsonSchema(map['items']);
  if (map['required'] is List) {
    out['required'] = [for (final item in map['required'] as List) item.toString()];
  }
  return out;
}

String extractJsonObject(String raw) {
  var text = raw.trim();
  if (text.startsWith('```')) {
    text = text.replaceFirst(RegExp(r'^```[a-zA-Z0-9]*\s*'), '');
    text = text.replaceFirst(RegExp(r'\s*```$'), '');
  }
  final start = text.indexOf('{');
  final end = text.lastIndexOf('}');
  if (start < 0 || end <= start) return text.trim();
  return text.substring(start, end + 1);
}
