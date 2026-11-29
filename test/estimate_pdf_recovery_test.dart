import 'dart:io';
import 'dart:typed_data';

import 'package:biconcept/data/client_store.dart';
import 'package:biconcept/data/draft_store.dart';
import 'package:biconcept/export/estimate_pdf_recovery.dart';
import 'package:biconcept/export/quotation_pdf.dart';
import 'package:biconcept/models/client_record.dart';
import 'package:biconcept/models/estimate_document.dart';
import 'package:flutter_test/flutter_test.dart';

EstimateDraft _sampleDraft() {
  return EstimateDraft(
    id: 'est_deleted_1',
    client: 'Asha Kapoor',
    project: 'Sector 150 Villa',
    date: DateTime(2026, 3, 18),
    gstPercent: 18,
    hvacGstPercent: 28,
    termsAndConditions: const ['30% advance before site mobilisation'],
    lines: [
      EstimateLine(
        id: '1',
        workTypeId: 'wt_dismantling',
        workType: 'Dismantling and Debris',
        serialNo: 1,
        scopeId: 'a',
        workScopeCode: 'A',
        name: 'Dismantling existing partitions',
        description: 'as/Site Visit',
        unit: 'lumpsum',
        quantity: 1,
        quantityConfirmed: true,
        unitRate: 20000,
        discountPercent: 5,
      ),
    ],
  );
}

void main() {
  test('filename-only recover can mutate lines after empty parse', () {
    final restored = parseEstimatePdfText(
      'unreadable scan',
      fileName: 'estimate_ANUJ_22-11-2026.pdf',
    );
    restored.normalizeScopeSeries();
    restored.replaceLines(const []);
    expect(restored.client.toLowerCase(), contains('anuj'));
    expect(restored.date, DateTime(2026, 11, 22));
    expect(restored.lines, isEmpty);
  });

  test('visible PDF text restores client, project, date and a line', () {
    const plain = '''
INTERIOR ESTIMATE
CLIENT: ASHA KAPOOR
PROJECT: SECTOR 150 VILLA
DATE: 18/03/2026
S.NO. WORK TYPE DESCRIPTION UNIT QTY UNIT RATE PRICE DISC % NET PRICE
1 DISMANTLING AND DEBRIS
A Dismantling existing partitions as/Site Visit lumsum 1 20,000.00 20,000.00 5 19,000.00
TOTAL (1) 19,000.00
GST 18%
OTHER TERMS AND CONDITIONS-
1. 30% advance before site mobilisation
''';
    final restored = parseEstimatePdfText(plain);
    expect(restored.client, 'Asha Kapoor');
    expect(restored.project, 'Sector 150 Villa');
    expect(restored.date, DateTime(2026, 3, 18));
    expect(restored.termsAndConditions, contains('30% advance before site mobilisation'));
    expect(restored.lines, hasLength(1));
    expect(restored.lines.first.workScopeCode, 'A');
    expect(restored.lines.first.quantity, 1);
    expect(restored.lines.first.unitRate, 20000);
    expect(restored.lines.first.discountPercent, 5);
    expect(restored.lines.first.netPrice, 19000);
  });

  test('Recover from PDF restores the Anuj Wave One quotation', () {
    final file = File('test/fixtures/estimate_ANUJ_22-11-2026.pdf');
    expect(file.existsSync(), isTrue, reason: 'Anuj fixture PDF is required for recover accuracy');
    final restored = parseEstimatePdf(
      file.readAsBytesSync(),
      fileName: 'estimate_ANUJ_22-11-2026.pdf',
    );
    expect(restored.client, 'Anuj');
    expect(restored.project, contains('Wave One'));
    expect(restored.date, DateTime(2026, 11, 22));
    expect(restored.gstPercent, 18);
    expect(restored.hvacGstPercent, 28);
    expect(restored.includeGst, isTrue);
    expect(restored.lines, hasLength(49));
    expect(restored.lines.where((line) => line.workType.toLowerCase().contains('dismantl')), isNotEmpty);
    expect(restored.lines.where((line) => line.workType.toLowerCase() == 'hvac'), isNotEmpty);
    expect(restored.lines.where((line) => line.workType.toLowerCase() == 'furniture').length, 31);
    final flooring = restored.lines.firstWhere((line) => line.workType.toLowerCase() == 'flooring');
    expect(flooring.quantity, 2000);
    expect(flooring.unitRate, 180);
    final electrical = restored.lines.firstWhere((line) => line.workType.toLowerCase().contains('electrical'));
    expect(electrical.quantity, 1500);
    expect(electrical.unitRate, 350);
    final hvac = restored.lines.firstWhere((line) => line.workType.toLowerCase() == 'hvac');
    expect(hvac.quantity, 1500);
    expect(hvac.unitRate, 650);
    expect(restored.totals.subtotal, closeTo(4394615, 1));
    expect(restored.termsAndConditions.length, 6);
    expect(restored.termsAndConditions.first.toLowerCase(), contains('payment'));
  });

  test('recovery payload round-trips an estimate', () {
    final draft = _sampleDraft();
    final wrapped = attachEstimateRecoveryPayload(Uint8List.fromList('PDF'.codeUnits), draft);
    final json = readEstimateRecoveryPayload(wrapped);
    expect(json, isNotNull);
    final restored = EstimateDraft.fromJson(json!);
    expect(restored.client, 'Asha Kapoor');
    expect(restored.project, 'Sector 150 Villa');
    expect(restored.lines, hasLength(1));
    expect(restored.lines.first.discountPercent, 5);
    expect(restored.lines.first.netPrice, 19000);
  });

  test('revives deleted client and estimate from PDF payload', () async {
    final clientsDir = await Directory.systemTemp.createTemp('biconcept-pdf-clients');
    final draftsDir = await Directory.systemTemp.createTemp('biconcept-pdf-drafts');
    addTearDown(() async {
      if (await clientsDir.exists()) await clientsDir.delete(recursive: true);
      if (await draftsDir.exists()) await draftsDir.delete(recursive: true);
    });
    final clients = ClientStore()..overrideDirectory = clientsDir;
    final drafts = DraftStore()..overrideDirectory = draftsDir;
    final draft = _sampleDraft();
    await clients.save(ClientRecord(id: 'c1', name: draft.client, project: draft.project, phone: '9999999999'), syncToCloud: false);
    await drafts.save(draft, syncToCloud: false);
    await clients.delete('c1', syncToCloud: false);
    await drafts.delete(draft.id, syncToCloud: false);
    expect(await drafts.list(), isEmpty);
    expect(await clients.list(), isEmpty);

    final pdf = attachEstimateRecoveryPayload(Uint8List.fromList('%PDF-1.4'.codeUnits), draft);
    final result = await EstimatePdfRecovery(drafts: drafts, clients: clients).restoreBytes(pdf, syncToCloud: false);
    expect(result.exact, isTrue);
    expect(result.skipped, isFalse);
    expect((await drafts.list()).map((item) => item.client), ['Asha Kapoor']);
    expect((await clients.list()).map((item) => item.name), ['Asha Kapoor']);
    expect(result.draft.lines.first.name, 'Dismantling existing partitions');
  });

  test('exported quotation PDF can restore client and lines', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final clientsDir = await Directory.systemTemp.createTemp('biconcept-pdf-clients2');
    final draftsDir = await Directory.systemTemp.createTemp('biconcept-pdf-drafts2');
    addTearDown(() async {
      if (await clientsDir.exists()) await clientsDir.delete(recursive: true);
      if (await draftsDir.exists()) await draftsDir.delete(recursive: true);
    });
    final draft = _sampleDraft();
    final bytes = await QuotationPdf().buildBytes(draft);
    expect(readEstimateRecoveryPayload(bytes), isNotNull);

    final result = await EstimatePdfRecovery(
      drafts: DraftStore()..overrideDirectory = draftsDir,
      clients: ClientStore()..overrideDirectory = clientsDir,
    ).restoreBytes(bytes, fileName: 'estimate_Asha Kapoor_18-03-2026.pdf', syncToCloud: false);
    expect(result.draft.client, 'Asha Kapoor');
    expect(result.client.name, 'Asha Kapoor');
    expect(result.draft.lines, isNotEmpty);
  });

  test('older PDFs without a payload still recover the client from visible text', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final draft = _sampleDraft();
    final bytes = await QuotationPdf().buildBytes(draft);
    final latin = String.fromCharCodes(bytes);
    final cut = latin.indexOf(estimateRecoveryMarker);
    expect(cut, greaterThan(0));
    final stripped = Uint8List.fromList(bytes.sublist(0, cut));
    expect(readEstimateRecoveryPayload(stripped), isNull);
    final restored = parseEstimatePdf(stripped, fileName: 'estimate_Asha Kapoor_18-03-2026.pdf');
    expect(restored.client.toLowerCase(), contains('asha'));
    expect(restored.lines, isNotEmpty);
    expect(restored.lines.first.name.toLowerCase(), contains('dismantling'));
  });
}
