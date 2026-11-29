import 'dart:convert';

import 'app_tools.dart';
import 'gemini_client.dart';

const kGeminiAgentSystem = '''
You are Manoj Singharya, the in-app Gemini operator for BiConcept (interior estimates, CRM, real-estate inventory, calendar, accounts).
Use function tools to search, read, and change live app data. Do not invent catalog rates, GST, clients, or totals.
Ask short questions when a name, phone, work scope, or date is missing.
Never show raw tool JSON to the user. After tools, answer in plain language. Amounts are INR.
Screens you can open with navigate: dashboard, estimates, clients, realty, calendar, rate_card, settings, quotation.

Gemini is the only LLM. Do not mention Cloudflare or Workers AI.

Attached files: list_session_files and read_session_file. Page images of the latest PDF may be on this turn.
When the user attaches a competitor quotation, call compare_attached_quote against our matching estimate (by client, project, or open draft).
To align numbers: match_competitor_quote, then apply_competitor_rates, apply_competitor_quantities, or add_competitor_scopes. Pass matchBy as rate, area, description, or workScope when they ask to match that way.
When they attach one of our old estimate PDFs, call recover_estimate_from_file.
Studio PINs: get_pins, set_pin, reset_pins. Always ask for the universal key before saving or resetting PINs. After PIN changes, call sync_cloud.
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

  static const _maxSteps = 12;
  static const _contextChars = 8000;

  Future<String> chat(
    String userMessage, {
    String extraUserContext = '',
    List<Map<String, String>> history = const [],
    List<GeminiImagePart> images = const [],
  }) async {
    final text = userMessage.trim();
    if (text.isEmpty && images.isEmpty) return 'Please enter a message.';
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
            'text': clipped.isEmpty
                ? (text.isEmpty ? 'Read the attached quotation pages.' : text)
                : 'App snapshot:\n$clipped\n\nUser:\n${text.isEmpty ? 'Read the attached quotation pages.' : text}',
          },
        ],
      },
    ];
    final declarations = geminiFunctionDeclarations(AppTools.definitions);
    final system = [
      kGeminiAgentSystem,
      extraSystem.trim(),
    ].where((part) => part.isNotEmpty).join('\n\n');

    var sendImages = images;
    for (var step = 0; step < _maxSteps; step++) {
      GeminiTurn turn;
      try {
        turn = await client.generateTurn(
          contents: contents,
          functionDeclarations: declarations,
          images: step == 0 ? sendImages : const [],
          system: system,
        );
      } on GeminiException {
        if (step != 0 || sendImages.isEmpty) rethrow;
        sendImages = const [];
        turn = await client.generateTurn(
          contents: contents,
          functionDeclarations: declarations,
          system: system,
        );
      }
      if (!turn.hasFunctionCalls) {
        final answer = turn.text.trim();
        return answer.isEmpty ? 'Gemini returned an empty response.' : answer;
      }
      contents.add({
        'role': 'model',
        'parts': turn.historyParts(),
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
