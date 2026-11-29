import 'dart:convert';

import 'app_tools.dart';
import 'gemini_client.dart';

const kGeminiAgentSystem = '''
You are Manoj Singharya, the in-app operator for BiConcept (interior estimates, CRM, real-estate inventory, calendar, accounts).
Use function tools to search, read, and change live app data. Do not invent catalog rates, GST, clients, or totals.
Ask short questions when a name, phone, work scope, or date is missing.
Never show raw tool JSON to the user. After tools, answer in plain language. Amounts are INR.
Screens you can open with navigate: dashboard, estimates, clients, realty, calendar, rate_card, settings, quotation.
''';

class GeminiAppAgent {
  GeminiAppAgent({
    required this.client,
    required this.tools,
    this.extraSystem = '',
  });

  final GeminiClient client;
  final AppTools tools;
  final String extraSystem;

  static const _maxSteps = 8;
  static const _contextChars = 12000;

  Future<String> chat(
    String userMessage, {
    String extraUserContext = '',
    List<Map<String, String>> history = const [],
  }) async {
    final text = userMessage.trim();
    if (text.isEmpty) return 'Please enter a message.';
    final snapshot = extraUserContext.trim();
    final clipped = snapshot.length > _contextChars ? snapshot.substring(0, _contextChars) : snapshot;
    final contents = <Map<String, dynamic>>[
      for (final turn in history)
        if ((turn['role'] == 'user' || turn['role'] == 'assistant') &&
            (turn['content']?.trim().isNotEmpty ?? false))
          {
            'role': turn['role'] == 'assistant' ? 'model' : 'user',
            'parts': [
              {'text': turn['content']!.trim()},
            ],
          },
      {
        'role': 'user',
        'parts': [
          {
            'text': clipped.isEmpty ? text : 'App snapshot:\n$clipped\n\nUser:\n$text',
          },
        ],
      },
    ];
    final declarations = geminiFunctionDeclarations(AppTools.definitions);
    final system = [
      kGeminiAgentSystem,
      extraSystem.trim(),
    ].where((part) => part.isNotEmpty).join('\n\n');

    for (var step = 0; step < _maxSteps; step++) {
      final turn = await client.generateTurn(
        contents: contents,
        functionDeclarations: declarations,
        system: system,
      );
      if (!turn.hasFunctionCalls) {
        final answer = turn.text.trim();
        return answer.isEmpty ? 'Gemini returned an empty response.' : answer;
      }
      contents.add({
        'role': 'model',
        'parts': [
          if (turn.text.trim().isNotEmpty) {'text': turn.text.trim()},
          for (final call in turn.functionCalls)
            {
              'functionCall': {
                'name': call.name,
                'args': call.args,
              },
            },
        ],
      });
      final responses = <Map<String, dynamic>>[];
      for (final call in turn.functionCalls) {
        final raw = await tools.execute(call.name, call.args);
        responses.add({
          'functionResponse': {
            'name': call.name,
            'response': _asResponseObject(raw),
          },
        });
      }
      contents.add({'role': 'user', 'parts': responses});
    }
    return 'Reached the tool-call limit without a final answer. Try a simpler request.';
  }

  Map<String, dynamic> _asResponseObject(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return const {'result': ''};
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      if (decoded is List) return {'items': decoded};
      return {'result': decoded};
    } catch (_) {
      return {'result': text};
    }
  }
}
