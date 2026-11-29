import 'dart:io';

import 'package:biconcept/data/json_disk.dart';
import 'package:biconcept/features/realty/data/realty_interest_store.dart';
import 'package:biconcept/features/realty/domain/realty_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('buyer interest can cover one or many inventory units', () async {
    final dir = await Directory.systemTemp.createTemp('biconcept-realty-interest');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final disk = JsonDisk(relativePath: 'interests', prefsPrefix: 'test.realty.interests.');
    disk.overrideDataDir = dir;
    final store = RealtyInterestStore(disk: disk);

    final interest = RealtyBuyerInterest(
      id: 'ri_1',
      clientId: 'c_1',
      clientName: 'Amit Sharma',
      clientPhone: '9999999999',
      projectId: 'rp_1',
      unitIds: ['ru_1', 'ru_2'],
      stage: RealtyInterestStage.siteVisit,
      note: 'Wants dual aspect',
    );
    await store.save(interest);

    final restored = await store.getById('ri_1');
    expect(restored?.clientName, 'Amit Sharma');
    expect(restored?.unitIds, ['ru_1', 'ru_2']);
    expect(restored?.coversUnit('ru_1'), isTrue);
    expect(restored?.coversUnit('ru_3'), isFalse);
    expect(restored?.isProjectWide, isFalse);

    await store.dropUnit('rp_1', 'ru_1');
    expect((await store.getById('ri_1'))?.unitIds, ['ru_2']);

    await store.dropUnit('rp_1', 'ru_2');
    expect(await store.getById('ri_1'), isNull);
  });

  test('empty unit list means interest in the whole project', () async {
    final interest = RealtyBuyerInterest(
      id: 'ri_2',
      clientId: 'c_2',
      clientName: 'Neha',
      projectId: 'rp_1',
    );
    expect(interest.isProjectWide, isTrue);
    expect(interest.coversUnit('any'), isTrue);
  });
}
