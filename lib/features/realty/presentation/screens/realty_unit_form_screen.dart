import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/permission_gate.dart';
import '../../../../theme/app_theme.dart';
import '../../../../util/format.dart';
import '../../../rbac/domain/permission.dart';
import '../../domain/realty_models.dart';
import '../realty_providers.dart';

class RealtyUnitFormScreen extends ConsumerStatefulWidget {
  const RealtyUnitFormScreen({super.key, required this.projectId, this.unitId});

  final String projectId;
  final String? unitId;

  @override
  ConsumerState<RealtyUnitFormScreen> createState() => _RealtyUnitFormScreenState();
}

class _RealtyUnitFormScreenState extends ConsumerState<RealtyUnitFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _number = TextEditingController();
  final _tower = TextEditingController();
  final _floor = TextEditingController();
  final _bedrooms = TextEditingController();
  final _bathrooms = TextEditingController();
  final _area = TextEditingController();
  final _price = TextEditingController();
  final _facing = TextEditingController();
  final _details = TextEditingController();
  RealtyUnitType _type = RealtyUnitType.apartment;
  RealtyUnitStatus _status = RealtyUnitStatus.available;
  var _loading = false;

  bool get _editing => widget.unitId != null;

  @override
  void initState() {
    super.initState();
    if (_editing) _hydrate();
  }

  Future<void> _hydrate() async {
    final project = await ref.read(realtyStoreProvider).getById(widget.projectId);
    final unit = project?.units.cast<RealtyInventoryUnit?>().firstWhere(
          (item) => item?.id == widget.unitId,
          orElse: () => null,
        );
    if (!mounted || unit == null) return;
    setState(() {
      _number.text = unit.unitNumber;
      _tower.text = unit.tower;
      _floor.text = unit.floor;
      _bedrooms.text = formatQty(unit.bedrooms);
      _bathrooms.text = formatQty(unit.bathrooms);
      _area.text = formatQty(unit.areaSqft);
      _price.text = formatQty(unit.price);
      _facing.text = unit.facing;
      _details.text = unit.details;
      _type = unit.type;
      _status = unit.status;
    });
  }

  @override
  void dispose() {
    _number.dispose();
    _tower.dispose();
    _floor.dispose();
    _bedrooms.dispose();
    _bathrooms.dispose();
    _area.dispose();
    _price.dispose();
    _facing.dispose();
    _details.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_formKey.currentState?.validate() != true) return;
    final store = ref.read(realtyStoreProvider);
    final project = await store.getById(widget.projectId);
    if (project == null || !mounted) return;
    setState(() => _loading = true);
    final unit = RealtyInventoryUnit(
      id: widget.unitId ?? 'ru_${DateTime.now().microsecondsSinceEpoch}',
      projectId: widget.projectId,
      unitNumber: _number.text.trim(),
      type: _type,
      status: _status,
      tower: _tower.text.trim(),
      floor: _floor.text.trim(),
      bedrooms: parseNumber(_bedrooms.text),
      bathrooms: parseNumber(_bathrooms.text),
      areaSqft: parseNumber(_area.text),
      price: parseNumber(_price.text),
      facing: _facing.text.trim(),
      details: _details.text.trim(),
    );
    final next = [
      for (final item in project.units)
        if (item.id != unit.id) item,
      unit,
    ];
    next.sort((a, b) => a.unitNumber.compareTo(b.unitNumber));
    project.units
      ..clear()
      ..addAll(next);
    await store.save(project);
    ref.invalidate(realtyProjectsProvider);
    ref.invalidate(realtyProjectProvider(project.id));
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/realty/${project.id}');
    }
  }

  Future<void> _delete() async {
    final store = ref.read(realtyStoreProvider);
    final project = await store.getById(widget.projectId);
    if (project == null || widget.unitId == null || !mounted) return;
    project.units.removeWhere((item) => item.id == widget.unitId);
    await store.save(project);
    await ref.read(realtyInterestStoreProvider).dropUnit(project.id, widget.unitId!);
    ref.invalidate(realtyProjectsProvider);
    ref.invalidate(realtyProjectProvider(project.id));
    invalidateRealtyInterest(ref, projectId: project.id);
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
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
        appBar: AppBar(
          title: Text(_editing ? 'Edit inventory' : 'Add inventory'),
          actions: [
            if (_editing)
              PermissionGate(
                permission: Permission.realtyDelete,
                child: IconButton(
                  tooltip: 'Remove unit',
                  onPressed: _loading ? null : _delete,
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
          ],
        ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              TextFormField(
                controller: _number,
                decoration: const InputDecoration(labelText: 'Unit / plot no.'),
                validator: (value) => (value == null || value.trim().isEmpty) ? 'Enter a unit number' : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<RealtyUnitType>(
                initialValue: _type,
                decoration: const InputDecoration(labelText: 'Inventory type'),
                items: [
                  for (final type in RealtyUnitType.values)
                    DropdownMenuItem(value: type, child: Text(type.label)),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _type = value);
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<RealtyUnitStatus>(
                initialValue: _status,
                decoration: const InputDecoration(labelText: 'Status'),
                items: [
                  for (final status in RealtyUnitStatus.values)
                    DropdownMenuItem(value: status, child: Text(status.label)),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _status = value);
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: TextFormField(controller: _tower, decoration: const InputDecoration(labelText: 'Tower / block'))),
                  const SizedBox(width: 12),
                  Expanded(child: TextFormField(controller: _floor, decoration: const InputDecoration(labelText: 'Floor'))),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: TextFormField(controller: _bedrooms, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Bedrooms'))),
                  const SizedBox(width: 12),
                  Expanded(child: TextFormField(controller: _bathrooms, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Bathrooms'))),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: TextFormField(controller: _area, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Area (sqft)'))),
                  const SizedBox(width: 12),
                  Expanded(child: TextFormField(controller: _price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Price'))),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(controller: _facing, decoration: const InputDecoration(labelText: 'Facing')),
              const SizedBox(height: 12),
              TextFormField(
                controller: _details,
                minLines: 3,
                maxLines: 5,
                decoration: const InputDecoration(labelText: 'Unit details'),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _loading ? null : _save,
                child: Text(_editing ? 'Save inventory' : 'Add inventory'),
              ),
              if (_editing) ...[
                const SizedBox(height: 28),
                Text('Interested buyers', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                _UnitBuyers(projectId: widget.projectId, unitId: widget.unitId!),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => context.push(
                    '/realty/interest/new?projectId=${widget.projectId}&unitId=${widget.unitId}',
                  ),
                  icon: const Icon(Icons.person_add_outlined),
                  label: const Text('Add buyer to this unit'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _UnitBuyers extends ConsumerWidget {
  const _UnitBuyers({required this.projectId, required this.unitId});

  final String projectId;
  final String unitId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(realtyProjectProvider(projectId)).value;
    final interests = ref.watch(realtyProjectInterestsProvider(projectId)).value ?? const <RealtyBuyerInterest>[];
    final matching = [for (final item in interests) if (item.coversUnit(unitId)) item];
    if (matching.isEmpty) {
      return Text(
        'No buyers marked for this unit yet.',
        style: TextStyle(color: AppColors.muted),
      );
    }
    return Column(
      children: [
        for (final interest in matching)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(interest.clientName.isEmpty ? 'Buyer' : interest.clientName),
              subtitle: Text(
                [
                  realtyInterestUnitsLabel(project, interest),
                  interest.stage.label,
                  if (interest.clientPhone.isNotEmpty) interest.clientPhone,
                ].join(' · '),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/realty/interest/${interest.id}'),
            ),
          ),
      ],
    );
  }
}
