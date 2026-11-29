import 'dart:io';

import 'package:biconcept/data/client_store.dart';
import 'package:biconcept/data/draft_store.dart';
import 'package:biconcept/data/github_sync.dart';
import 'package:biconcept/models/client_record.dart';
import 'package:biconcept/models/estimate_document.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('deleted estimates stay gone after a cloud snapshot apply', () async {
    final dir = await Directory.systemTemp.createTemp('biconcept_estimates');
    addTearDown(() => dir.delete(recursive: true));
    final store = DraftStore()..overrideDirectory = dir;
    final draft = EstimateDraft(id: 'e1', client: 'Asha', project: 'Villa');
    await store.save(draft, syncToCloud: false);
    await store.delete(draft.id, syncToCloud: false);

    expect(await store.list(), isEmpty);
    expect(await store.isForgotten('e1'), isTrue);

    await store.save(EstimateDraft(id: 'e1', client: 'Asha', project: 'Villa'), syncToCloud: false);
    expect(await store.list(), isEmpty);
  });

  test('dropForgottenRecords removes deleted clients and estimates', () async {
    final clientsDir = await Directory.systemTemp.createTemp('biconcept_clients');
    final draftsDir = await Directory.systemTemp.createTemp('biconcept_estimates');
    addTearDown(() => clientsDir.delete(recursive: true));
    addTearDown(() => draftsDir.delete(recursive: true));
    final clients = ClientStore()..overrideDirectory = clientsDir;
    final drafts = DraftStore()..overrideDirectory = draftsDir;
    await clients.save(ClientRecord(id: 'c1', name: 'Asha'), syncToCloud: false);
    await drafts.save(EstimateDraft(id: 'e1', client: 'Asha'), syncToCloud: false);
    await clients.delete('c1', syncToCloud: false);
    await drafts.delete('e1', syncToCloud: false);

    final pruned = await dropForgottenRecords(
      CloudSnapshot(
        clients: [ClientRecord(id: 'c1', name: 'Asha'), ClientRecord(id: 'c2', name: 'Ravi')],
        estimates: [EstimateDraft(id: 'e1', client: 'Asha'), EstimateDraft(id: 'e2', client: 'Ravi')],
      ),
      clients: clients,
      drafts: drafts,
    );

    expect(pruned.clients.map((item) => item.id), ['c2']);
    expect(pruned.estimates.map((item) => item.id), ['e2']);
  });
}
