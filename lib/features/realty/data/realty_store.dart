import '../../../data/json_disk.dart';
import '../domain/realty_models.dart';

class RealtyStore {
  RealtyStore({JsonDisk? disk})
      : _disk = disk ??
            JsonDisk(
              relativePath: 'biconcept/realty',
              prefsPrefix: 'biconcept.realty.',
            );

  final JsonDisk _disk;

  Future<List<RealtyProject>> list() async {
    final names = await _disk.listNames();
    final projects = <RealtyProject>[];
    for (final name in names) {
      try {
        final json = await _disk.readJson(name);
        if (json == null) continue;
        json['id'] = json['id']?.toString().isNotEmpty == true ? json['id'] : _idFromName(name);
        projects.add(RealtyProject.fromJson(json));
      } catch (_) {}
    }
    projects.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return projects;
  }

  Future<RealtyProject?> getById(String id) async {
    final json = await _disk.readJson('$id.json');
    if (json == null) return null;
    json['id'] = json['id']?.toString().isNotEmpty == true ? json['id'] : id;
    return RealtyProject.fromJson(json);
  }

  Future<void> save(RealtyProject project) async {
    project.updatedAt = DateTime.now();
    await _disk.writeJson('${project.id}.json', project.toJson());
  }

  Future<void> delete(String id) async {
    await _disk.delete('$id.json');
  }

  String _idFromName(String name) {
    return name.endsWith('.json') ? name.substring(0, name.length - 5) : name;
  }
}
