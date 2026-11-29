import 'dart:io';

import 'package:biconcept/data/json_disk.dart';
import 'package:biconcept/features/realty/data/realty_store.dart';
import 'package:biconcept/features/realty/domain/realty_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('realty project keeps inventory type and details', () async {
    final dir = await Directory.systemTemp.createTemp('biconcept-realty');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final disk = JsonDisk(relativePath: 'realty', prefsPrefix: 'test.realty.');
    disk.overrideDataDir = dir;
    final store = RealtyStore(disk: disk);

    final project = RealtyProject(
      id: 'rp_1',
      name: 'Sector 150 Heights',
      type: RealtyProjectType.residential,
      city: 'Noida',
      location: 'Sector 150',
      description: 'High-rise with clubhouse',
      units: [
        RealtyInventoryUnit(
          id: 'ru_1',
          projectId: 'rp_1',
          unitNumber: 'A-1204',
          type: RealtyUnitType.apartment,
          status: RealtyUnitStatus.available,
          areaSqft: 1450,
          price: 12500000,
          details: '3 BHK corner',
        ),
      ],
    );
    await store.save(project);

    final restored = await store.getById('rp_1');
    expect(restored?.name, 'Sector 150 Heights');
    expect(restored?.type, RealtyProjectType.residential);
    expect(restored?.units, hasLength(1));
    expect(restored?.units.first.type, RealtyUnitType.apartment);
    expect(restored?.units.first.details, '3 BHK corner');
    expect(restored?.availableCount, 1);

    restored!.units.first.status = RealtyUnitStatus.sold;
    await store.save(restored);
    expect((await store.getById('rp_1'))?.soldCount, 1);
  });
}
