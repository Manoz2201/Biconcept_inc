import 'package:biconcept/data/appwrite_backend.dart';
import 'package:biconcept/data/appwrite_sync.dart';
import 'package:biconcept/data/local_cache.dart';
import 'package:biconcept/data/studio_cloud.dart';
import 'package:biconcept/features/realty/domain/realty_models.dart';
import 'package:biconcept/models/client_record.dart';
import 'package:biconcept/models/estimate_document.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('normalizeAppwriteEndpoint strips trailing slashes', () {
    expect(
      normalizeAppwriteEndpoint('https://fra.cloud.appwrite.io/v1/'),
      'https://fra.cloud.appwrite.io/v1',
    );
  });

  test('looksLikeAppwriteApiKey accepts Cloud standard keys only', () {
    expect(looksLikeAppwriteApiKey('standard_${'a' * 40}'), isTrue);
    expect(looksLikeAppwriteApiKey('  standard_${'b' * 48}  '), isTrue);
    expect(looksLikeAppwriteApiKey('AIzaSyNotGemini'), isFalse);
    expect(looksLikeAppwriteApiKey('A5-short-token'), isFalse);
    expect(looksLikeAppwriteApiKey(''), isFalse);
  });

  test('appwriteRowId sanitizes and truncates ids', () {
    expect(appwriteRowId('1734567890123'), '1734567890123');
    expect(appwriteRowId('_oops'), 'r_oops');
    expect(appwriteRowId('a b/c'), 'a_b_c');
    expect(appwriteRowId('x' * 40).length, 36);
  });

  test('client row round-trips through payload JSON', () {
    final client = ClientRecord(
      id: 'c1',
      name: 'Asha',
      phone: '8178869148',
      project: 'Villa',
      stage: CrmStage.quotation,
      updatedAt: DateTime.utc(2026, 8, 20, 6, 30),
    );
    final restored = clientFromAppwriteRow(clientToAppwriteRow(client));
    expect(restored.id, 'c1');
    expect(restored.name, 'Asha');
    expect(restored.phone, '8178869148');
    expect(restored.stage, CrmStage.quotation);
  });

  test('clientFromAppwriteRow keeps payload id even when row id differs', () {
    final restored = clientFromAppwriteRow(
      {
        'payload': {
          'id': 'c1',
          'name': 'Asha',
        },
      },
      rowId: 'other-row',
    );
    expect(restored.id, 'c1');
  });

  test('clientFromAppwriteRow uses row id when payload has no id', () {
    final restored = clientFromAppwriteRow(
      {
        'payload': {
          'name': 'Asha',
        },
      },
      rowId: 'row-1',
    );
    expect(restored.id, 'row-1');
    expect(restored.name, 'Asha');
  });

  test('estimate row round-trips through payload JSON', () {
    final draft = EstimateDraft(
      id: 'e1',
      client: 'Asha',
      project: 'Villa',
      status: EstimateStatus.completed,
      updatedAt: DateTime.utc(2026, 8, 20),
      lines: [
        EstimateLine(
          id: 'l1',
          workTypeId: 'wt',
          workType: 'Flooring',
          serialNo: 1,
          scopeId: 's1',
          name: 'Tiles',
          description: 'vitrified',
          unit: 'sqft',
          quantity: 10,
          quantityConfirmed: true,
          unitRate: 150,
        ),
      ],
    );
    final restored = estimateFromAppwriteRow(estimateToAppwriteRow(draft));
    expect(restored.id, 'e1');
    expect(restored.client, 'Asha');
    expect(restored.status, EstimateStatus.completed);
    expect(restored.lines, hasLength(1));
    expect(restored.lines.first.name, 'Tiles');
    expect(restored.lines.first.netPrice, 1500);
  });

  test('AppwriteCloudSettings is configured with project coordinates', () {
    expect(const AppwriteCloudSettings().isConfigured, isTrue);
    expect(const AppwriteCloudSettings().hasApiKey, isFalse);
    expect(
      const AppwriteCloudSettings(endpoint: '', projectId: '', databaseId: '').isConfigured,
      isFalse,
    );
    expect(const AppwriteCloudSettings(apiKey: 'key').hasApiKey, isFalse);
    expect(AppwriteCloudSettings(apiKey: 'standard_${'c' * 40}').hasApiKey, isTrue);
  });

  test('Appwrite backend pins the project database without Settings fields', () {
    expect(AppwriteBackend.endpoint, AppwriteCloudSettings.defaultEndpoint);
    expect(AppwriteBackend.projectId, appwriteProjectIdDefault);
    expect(AppwriteBackend.databaseId, appwriteDatabaseIdDefault);
    expect(
      AppwriteBackend.settings(apiKey: 'key').isConfigured,
      isTrue,
    );
  });

  test('mergeCatalogOverlays keeps the newer item by id', () {
    final merged = mergeCatalogOverlays(
      {
        'areas': [
          {'id': 'a1', 'name': 'Local', 'updatedAt': '2026-08-20T12:00:00.000Z'},
        ],
        'workTypes': [],
        'scopes': [],
      },
      {
        'areas': [
          {'id': 'a1', 'name': 'Remote', 'updatedAt': '2026-08-01T12:00:00.000Z'},
          {'id': 'a2', 'name': 'Extra', 'updatedAt': '2026-08-18T12:00:00.000Z'},
        ],
        'workTypes': [],
        'scopes': [],
      },
    );
    final areas = (merged['areas'] as List).cast<Map<String, dynamic>>();
    expect(areas.map((item) => item['id']), containsAll(['a1', 'a2']));
    expect(areas.firstWhere((item) => item['id'] == 'a1')['name'], 'Local');
  });

  test('company prefs round-trip through the Appwrite company row', () {
    final prefs = AppPrefsCache(
      brand: 'BiConcept',
      companyAddress: 'Noida',
      companyPhone: '+91 8178869148',
      estimateLogoFileId: 'logo-file-1',
      gstPercent: 18,
      hvacGstPercent: 28,
      cfAccountId: 'account-1',
      cfApiToken: 'cf-token',
      githubToken: 'gh-token',
      geminiApiKey: 'gemini-key',
      geminiModel: 'gemini-2.0-flash',
      appwriteApiKey: 'standard_${'d' * 40}',
      pinA: '1111',
      pinB: '2222',
      pinV: '3333',
      savedAt: DateTime.utc(2026, 8, 21, 2),
    );
    final restored = companyFromAppwriteRow(companyToAppwriteRow(prefs));
    expect(restored.brand, 'BiConcept');
    expect(restored.companyAddress, 'Noida');
    expect(restored.companyPhone, '+91 8178869148');
    expect(restored.estimateLogoFileId, 'logo-file-1');
    expect(restored.gstPercent, 18);
    expect(restored.hvacGstPercent, 28);
    expect(restored.cfAccountId, 'account-1');
    expect(restored.cfApiToken, 'cf-token');
    expect(restored.githubToken, 'gh-token');
    expect(restored.geminiApiKey, 'gemini-key');
    expect(restored.geminiModel, 'gemini-2.0-flash');
    expect(restored.appwriteApiKey, 'standard_${'d' * 40}');
    expect(restored.pinA, '1111');
    expect(restored.pinB, '2222');
    expect(restored.pinV, '3333');
  });

  test('mergeCompanyPrefs keeps credentials when the newer snapshot omits them', () {
    final older = AppPrefsCache(
      brand: 'Old',
      cfAccountId: 'account-1',
      cfApiToken: 'cf-token',
      githubToken: 'gh-token',
      geminiApiKey: 'gemini-key',
      geminiModel: 'gemini-2.0-flash',
      appwriteApiKey: 'standard_${'e' * 40}',
      pinA: '4444',
      pinB: '5555',
      pinV: '6666',
      savedAt: DateTime.utc(2026, 1, 1),
    );
    final newer = AppPrefsCache(brand: 'New', savedAt: DateTime.utc(2026, 8, 20));
    final merged = mergeCompanyPrefs(newer, older);
    expect(merged.brand, 'New');
    expect(merged.cfAccountId, 'account-1');
    expect(merged.cfApiToken, 'cf-token');
    expect(merged.githubToken, 'gh-token');
    expect(merged.geminiApiKey, 'gemini-key');
    expect(merged.geminiModel, 'gemini-2.0-flash');
    expect(merged.appwriteApiKey, 'standard_${'e' * 40}');
    expect(merged.pinA, '4444');
    expect(merged.pinB, '5555');
    expect(merged.pinV, '6666');
  });

  test('mergeCompanyPrefs keeps the newer savedAt', () {
    final older = AppPrefsCache(brand: 'Old', savedAt: DateTime.utc(2026, 1, 1));
    final newer = AppPrefsCache(brand: 'New', savedAt: DateTime.utc(2026, 8, 20));
    expect(mergeCompanyPrefs(older, newer).brand, 'New');
    expect(mergeCompanyPrefs(newer, older).brand, 'New');
  });

  test('realty row round-trips through payload JSON', () {
    final project = RealtyProject(
      id: 'rp1',
      name: 'Sector 150',
      city: 'Noida',
      type: RealtyProjectType.residential,
      updatedAt: DateTime.utc(2026, 8, 20, 6),
      units: [
        RealtyInventoryUnit(
          id: 'u1',
          projectId: 'rp1',
          unitNumber: 'A-1',
          price: 12000000,
        ),
      ],
    );
    final restored = realtyFromAppwriteRow(realtyToAppwriteRow(project));
    expect(restored.id, 'rp1');
    expect(restored.name, 'Sector 150');
    expect(restored.units, hasLength(1));
    expect(restored.units.first.unitNumber, 'A-1');
  });

  test('mergeRealtyProjects keeps the newer project by updatedAt', () {
    final local = [
      RealtyProject(id: 'rp1', name: 'Local', updatedAt: DateTime.utc(2026, 8, 20)),
    ];
    final remote = [
      RealtyProject(id: 'rp1', name: 'Remote', updatedAt: DateTime.utc(2026, 1, 1)),
      RealtyProject(id: 'rp2', name: 'Cloud only', updatedAt: DateTime.utc(2026, 8, 18)),
    ];
    final merged = mergeRealtyProjects(local, remote);
    expect(merged.map((item) => item.id), containsAll(['rp1', 'rp2']));
    expect(merged.firstWhere((item) => item.id == 'rp1').name, 'Local');
  });

  test('mergeOfficePayload unions events and prefers the newer snapshot on conflicts', () {
    final local = {
      'updatedAt': '2026-08-20T12:00:00.000Z',
      'events': [
        {'id': 'e1', 'title': 'Local meet', 'kind': 'meeting', 'start': '2026-08-21T09:00:00.000Z'},
      ],
      'installments': const [],
      'payments': const [],
    };
    final remote = {
      'updatedAt': '2026-08-01T12:00:00.000Z',
      'events': [
        {'id': 'e1', 'title': 'Remote meet', 'kind': 'meeting', 'start': '2026-08-21T09:00:00.000Z'},
        {'id': 'e2', 'title': 'Follow-up', 'kind': 'followUp', 'start': '2026-08-22T09:00:00.000Z'},
      ],
      'installments': const [],
      'payments': const [],
    };
    final merged = mergeOfficePayload(local, remote);
    final events = (merged['events'] as List).cast<Map<String, dynamic>>();
    expect(events.map((item) => item['id']), containsAll(['e1', 'e2']));
    expect(events.firstWhere((item) => item['id'] == 'e1')['title'], 'Local meet');
  });
}
