import 'dart:io';

import 'package:biconcept/data/draft_store.dart';
import 'package:biconcept/data/estimate_revisions.dart';
import 'package:biconcept/models/estimate_document.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('revising a quote keeps the first version on file', () async {
    final dir = await Directory.systemTemp.createTemp('biconcept-revisions');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final store = DraftStore()..overrideDirectory = dir;
    final first = EstimateDraft(
      id: 'e1',
      client: 'Asha',
      project: 'Villa',
      lines: [
        EstimateLine(
          id: 'l1',
          workTypeId: 'wt',
          workType: 'Furniture',
          serialNo: 1,
          scopeId: 's1',
          name: 'Sofa',
          description: '',
          unit: 'pcs',
          quantity: 1,
          quantityConfirmed: true,
          unitRate: 80000,
        ),
      ],
    );
    await store.save(first, syncToCloud: false);

    final second = await reviseEstimate(
      first,
      note: 'Client asked to reduce sofa',
      store: store,
      existing: await store.list(),
    );
    second.lines.first.unitRate = 65000;
    await store.save(second, syncToCloud: false);

    final all = await store.list();
    expect(all, hasLength(2));
    expect(currentEstimateRevisions(all), hasLength(1));
    expect(currentEstimateRevisions(all).single.id, second.id);
    expect(currentEstimateRevisions(all).single.revision, 2);

    final history = estimateRevisionHistory(all, second);
    expect(history.map((item) => item.revision), [2, 1]);
    expect(history.last.superseded, isTrue);
    expect(history.last.lines.first.unitRate, 80000);
    expect(history.last.revisionNote, isEmpty);
    expect(history.first.revisionNote, 'Client asked to reduce sofa');
    expect(history.first.familyId, history.last.familyId);
    expect(estimateDisplayCode(history.first), contains('R2'));
  });

  test('deleting the current revision brings back the previous record', () async {
    final dir = await Directory.systemTemp.createTemp('biconcept-revisions-del');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final store = DraftStore()..overrideDirectory = dir;
    final first = EstimateDraft(id: 'e1', client: 'Asha');
    await store.save(first, syncToCloud: false);
    final second = await reviseEstimate(first, store: store, existing: await store.list());
    await deleteEstimateKeepingHistory(second, store: store, existing: await store.list());

    final remaining = await store.list();
    expect(remaining, hasLength(1));
    expect(remaining.single.id, 'e1');
    expect(remaining.single.superseded, isFalse);
  });
}
