import 'package:biconcept/agent/app_tools.dart';
import 'package:biconcept/agent/gemini_agent.dart';
import 'package:biconcept/agent/gemini_client.dart';
import 'package:biconcept/data/pdf_page_ocr.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('OpenAI tool schemas convert to Gemini function declarations', () {
    final declarations = geminiFunctionDeclarations(AppTools.definitions);
    expect(declarations, isNotEmpty);
    final names = {for (final item in declarations) item['name']};
    expect(
      names,
      containsAll([
        'app_overview',
        'list_clients',
        'list_estimates',
        'list_realty_projects',
        'search_app',
        'compare_attached_quote',
        'match_competitor_quote',
        'apply_competitor_rates',
        'apply_competitor_quantities',
        'add_competitor_scopes',
        'get_pins',
        'set_pin',
        'reset_pins',
        'recover_estimate_from_file',
      ]),
    );
    final overview = declarations.firstWhere((item) => item['name'] == 'app_overview');
    expect(overview['parameters']['type'], 'OBJECT');
    final save = declarations.firstWhere((item) => item['name'] == 'save_client');
    expect(save['parameters']['properties']['name']['type'], 'STRING');
  });

  test('geminiJsonSchema uppercases types and keeps required', () {
    final schema = geminiJsonSchema({
      'type': 'object',
      'properties': {
        'query': {'type': 'string', 'description': 'Search'},
        'limit': {'type': 'integer'},
        'tags': {
          'type': 'array',
          'items': {'type': 'string'},
        },
      },
      'required': ['query'],
    });
    expect(schema['type'], 'OBJECT');
    expect(schema['required'], ['query']);
    expect(schema['properties']['query']['type'], 'STRING');
    expect(schema['properties']['limit']['type'], 'INTEGER');
    expect(schema['properties']['tags']['type'], 'ARRAY');
    expect(schema['properties']['tags']['items']['type'], 'STRING');
  });

  test('Gemini agent prompt uses Gemini only', () {
    expect(kGeminiAgentSystem.toLowerCase(), contains('gemini'));
    expect(kGeminiAgentSystem, contains('compare_attached_quote'));
    expect(kGeminiAgentSystem, contains('apply_competitor_rates'));
    expect(kGeminiPdfPagePrompt, contains('NAME\tWORK TYPE\tAREA\tSPEC\tUNIT\tQTY\tRATE\tAMOUNT'));
  });

  test('GeminiTurn keeps thoughtSignature on functionCall parts', () {
    final turn = GeminiTurn.fromResponse({
      'candidates': [
        {
          'content': {
            'parts': [
              {
                'functionCall': {
                  'name': 'compare_attached_quote',
                  'args': {'client': 'Anuj'},
                },
                'thoughtSignature': 'sig-abc',
              },
              {
                'functionCall': {
                  'name': 'list_estimates',
                  'args': {},
                },
              },
            ],
          },
        },
      ],
    });
    expect(turn.functionCalls.map((call) => call.name), ['compare_attached_quote', 'list_estimates']);
    expect(turn.functionCalls.first.thoughtSignature, 'sig-abc');
    final parts = turn.historyParts();
    expect(parts.first['thoughtSignature'], 'sig-abc');
    expect(parts.first['functionCall']['name'], 'compare_attached_quote');
    expect(parts[1]['functionCall']['name'], 'list_estimates');
  });

  test('offline Gemini errors stay user-facing and do not include the API key', () {
    const raw =
        "ClientException with SocketException: Failed host lookup: 'generativelanguage.googleapis.com' "
        '(OS Error: No address associated with hostname, errno = 7), '
        'uri=https://generativelanguage.googleapis.com/v1beta/models/gemini-4-hydrogen:generateContent?key=secret-token';
    expect(geminiLooksOffline(raw), isTrue);
    expect(geminiUserFacingError(raw), 'Could not reach Gemini. Check Wi-Fi or mobile data and try again.');
    expect(geminiUserFacingError(raw), isNot(contains('secret-token')));
    expect(geminiUserFacingError(raw), isNot(contains('googleapis.com')));
  });

  test('reconstructed functionCall parts include a skip signature when Gemini omitted one', () {
    const turn = GeminiTurn(
      functionCalls: [
        GeminiFunctionCall(name: 'app_overview'),
      ],
    );
    expect(turn.historyParts().single['thoughtSignature'], 'skip_thought_signature_validator');
  });
}
