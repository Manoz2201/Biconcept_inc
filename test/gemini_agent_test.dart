import 'package:biconcept/agent/app_tools.dart';
import 'package:biconcept/agent/gemini_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('OpenAI tool schemas convert to Gemini function declarations', () {
    final declarations = geminiFunctionDeclarations(AppTools.definitions);
    expect(declarations, isNotEmpty);
    final names = {for (final item in declarations) item['name']};
    expect(names, containsAll(['app_overview', 'list_clients', 'list_estimates', 'list_realty_projects', 'search_app']));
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
}
