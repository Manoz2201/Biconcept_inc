import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/permission_gate.dart';
import '../../../../theme/app_theme.dart';
import '../../../rbac/domain/permission.dart';
import '../../domain/realty_models.dart';
import '../realty_providers.dart';

class RealtyProjectFormScreen extends ConsumerStatefulWidget {
  const RealtyProjectFormScreen({super.key, this.projectId});

  final String? projectId;

  @override
  ConsumerState<RealtyProjectFormScreen> createState() => _RealtyProjectFormScreenState();
}

class _RealtyProjectFormScreenState extends ConsumerState<RealtyProjectFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _city = TextEditingController();
  final _location = TextEditingController();
  final _address = TextEditingController();
  final _developer = TextEditingController();
  final _rera = TextEditingController();
  final _description = TextEditingController();
  final _amenities = TextEditingController();
  RealtyProjectType _type = RealtyProjectType.residential;
  RealtyProject? _existing;
  var _loading = false;

  bool get _editing => widget.projectId != null;

  @override
  void initState() {
    super.initState();
    if (_editing) _hydrate();
  }

  Future<void> _hydrate() async {
    final project = await ref.read(realtyStoreProvider).getById(widget.projectId!);
    if (!mounted || project == null) return;
    setState(() {
      _existing = project;
      _name.text = project.name;
      _city.text = project.city;
      _location.text = project.location;
      _address.text = project.address;
      _developer.text = project.developer;
      _rera.text = project.rera;
      _description.text = project.description;
      _amenities.text = project.amenities;
      _type = project.type;
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _city.dispose();
    _location.dispose();
    _address.dispose();
    _developer.dispose();
    _rera.dispose();
    _description.dispose();
    _amenities.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_formKey.currentState?.validate() != true) return;
    setState(() => _loading = true);
    final project = RealtyProject(
      id: _existing?.id ?? 'rp_${DateTime.now().microsecondsSinceEpoch}',
      name: _name.text.trim(),
      type: _type,
      city: _city.text.trim(),
      location: _location.text.trim(),
      address: _address.text.trim(),
      developer: _developer.text.trim(),
      rera: _rera.text.trim(),
      description: _description.text.trim(),
      amenities: _amenities.text.trim(),
      units: _existing?.units ?? [],
      createdAt: _existing?.createdAt,
    );
    await ref.read(realtyStoreProvider).save(project);
    ref.invalidate(realtyProjectsProvider);
    ref.invalidate(realtyProjectProvider(project.id));
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
      if (!_editing) context.push('/realty/${project.id}');
    } else {
      context.go('/realty/${project.id}');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: _editing ? Permission.realtyEdit : Permission.realtyCreate,
      fallback: const Scaffold(body: Center(child: Text('No access'))),
      child: Scaffold(
        appBar: AppBar(title: Text(_editing ? 'Edit project' : 'New project')),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              MediaQuery.sizeOf(context).width < AppBreakpoints.compact
                  ? AppBreakpoints.navClearance
                  : 32,
            ),
            children: [
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Project name'),
                validator: (value) => (value == null || value.trim().isEmpty) ? 'Enter a project name' : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<RealtyProjectType>(
                initialValue: _type,
                decoration: const InputDecoration(labelText: 'Project type'),
                items: [
                  for (final type in RealtyProjectType.values)
                    DropdownMenuItem(value: type, child: Text(type.label)),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _type = value);
                },
              ),
              const SizedBox(height: 12),
              TextFormField(controller: _city, decoration: const InputDecoration(labelText: 'City')),
              const SizedBox(height: 12),
              TextFormField(controller: _location, decoration: const InputDecoration(labelText: 'Location / sector')),
              const SizedBox(height: 12),
              TextFormField(controller: _address, minLines: 2, maxLines: 3, decoration: const InputDecoration(labelText: 'Address')),
              const SizedBox(height: 12),
              TextFormField(controller: _developer, decoration: const InputDecoration(labelText: 'Developer')),
              const SizedBox(height: 12),
              TextFormField(controller: _rera, decoration: const InputDecoration(labelText: 'RERA / registration')),
              const SizedBox(height: 12),
              TextFormField(
                controller: _description,
                minLines: 3,
                maxLines: 5,
                decoration: const InputDecoration(labelText: 'Project details'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amenities,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Amenities'),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _loading ? null : _save,
                child: Text(_editing ? 'Save project' : 'Create project'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
