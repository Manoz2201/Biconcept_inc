import '../../../data/json_disk.dart';
import '../domain/realty_models.dart';

class RealtyInterestStore {
  RealtyInterestStore({JsonDisk? disk})
      : _disk = disk ??
            JsonDisk(
              relativePath: 'biconcept/realty_interests',
              prefsPrefix: 'biconcept.realty.interests.',
            );

  final JsonDisk _disk;

  Future<List<RealtyBuyerInterest>> list() async {
    final names = await _disk.listNames();
    final interests = <RealtyBuyerInterest>[];
    for (final name in names) {
      if (name.startsWith('_')) continue;
      try {
        final json = await _disk.readJson(name);
        if (json == null) continue;
        json['id'] = json['id']?.toString().isNotEmpty == true ? json['id'] : _idFromName(name);
        interests.add(RealtyBuyerInterest.fromJson(json));
      } catch (_) {}
    }
    interests.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return interests;
  }

  Future<RealtyBuyerInterest?> getById(String id) async {
    final json = await _disk.readJson('$id.json');
    if (json == null) return null;
    json['id'] = json['id']?.toString().isNotEmpty == true ? json['id'] : id;
    return RealtyBuyerInterest.fromJson(json);
  }

  Future<void> save(RealtyBuyerInterest interest) async {
    interest.updatedAt = DateTime.now();
    await _disk.writeJson('${interest.id}.json', interest.toJson());
  }

  Future<void> delete(String id) async {
    await _disk.delete('$id.json');
  }

  Future<List<RealtyBuyerInterest>> forProject(String projectId) async {
    return [for (final item in await list()) if (item.projectId == projectId) item];
  }

  Future<List<RealtyBuyerInterest>> forUnit(String projectId, String unitId) async {
    return [
      for (final item in await list())
        if (item.projectId == projectId && item.coversUnit(unitId)) item,
    ];
  }

  Future<void> dropProject(String projectId) async {
    for (final item in await forProject(projectId)) {
      await delete(item.id);
    }
  }

  Future<void> dropUnit(String projectId, String unitId) async {
    for (final item in await forProject(projectId)) {
      if (!item.unitIds.contains(unitId)) continue;
      item.unitIds.remove(unitId);
      if (item.unitIds.isEmpty) {
        await delete(item.id);
      } else {
        await save(item);
      }
    }
  }

  String _idFromName(String name) {
    return name.endsWith('.json') ? name.substring(0, name.length - 5) : name;
  }
}
