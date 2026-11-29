import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/permission_gate.dart';
import '../../../../data/client_store.dart';
import '../../../../models/client_record.dart';
import '../../../../theme/app_theme.dart';
import '../../../rbac/domain/permission.dart';
import '../../domain/realty_models.dart';
import '../realty_providers.dart';

class RealtyInterestFormScreen extends ConsumerStatefulWidget {
  const RealtyInterestFormScreen({
    super.key,
    this.interestId,
    this.projectId,
    this.unitId,
  });

  final String? interestId;
  final String? projectId;
  final String? unitId;

  @override
  ConsumerState<RealtyInterestFormScreen> createState() => _RealtyInterestFormScreenState();
}

class _RealtyInterestFormScreenState extends ConsumerState<RealtyInterestFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _note = TextEditingController();
  String? _projectId;
  final _unitIds = <String>{};
  RealtyInterestStage _stage = RealtyInterestStage.interested;
  ClientRecord? _picked;
  RealtyBuyerInterest? _existing;
  var _loading = false;

  bool get _editing => widget.interestId != null;

  @override
  void initState() {
    super.initState();
    _projectId = widget.projectId;
    if (widget.unitId != null) _unitIds.add(widget.unitId!);
    if (_editing) {
      _hydrate();
    }
  }

  Future<void> _hydrate() async {
    final interest = await ref.read(realtyInterestStoreProvider).getById(widget.interestId!);
    if (!mounted || interest == null) return;
    setState(() {
      _existing = interest;
      _projectId = interest.projectId;
      _unitIds
        ..clear()
        ..addAll(interest.unitIds);
      _stage = interest.stage;
      _name.text = interest.clientName;
      _phone.text = interest.clientPhone;
      _email.text = interest.clientEmail;
      _note.text = interest.note;
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_formKey.currentState?.validate() != true) return;
    if (_projectId == null || _projectId!.isEmpty) return;
    setState(() => _loading = true);
    try {
      final store = ClientStore();
      var client = _picked ??
          await store.findByName(_name.text) ??
          ClientRecord(
            name: _name.text.trim(),
            phone: _phone.text.trim(),
            email: _email.text.trim(),
            source: 'Realty',
          );
      client
        ..name = _name.text.trim()
        ..phone = _phone.text.trim()
        ..email = _email.text.trim();
      await store.save(client);

      final interest = RealtyBuyerInterest(
        id: _existing?.id ?? 'ri_${DateTime.now().microsecondsSinceEpoch}',
        clientId: client.id,
        clientName: client.name.trim(),
        clientPhone: client.phone.trim(),
        clientEmail: client.email.trim(),
        projectId: _projectId!,
        unitIds: _unitIds.toList()..sort(),
        stage: _stage,
        note: _note.text.trim(),
        createdAt: _existing?.createdAt,
      );
      await ref.read(realtyInterestStoreProvider).save(interest);
      invalidateRealtyInterest(ref, projectId: interest.projectId);
      if (!mounted) return;
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/app');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _delete() async {
    if (_existing == null) return;
    await ref.read(realtyInterestStoreProvider).delete(_existing!.id);
    invalidateRealtyInterest(ref, projectId: _existing!.projectId);
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/app');
    }
  }

  void _applyClient(ClientRecord client) {
    setState(() {
      _picked = client;
      _name.text = client.name;
      _phone.text = client.phone;
      _email.text = client.email;
    });
  }

  List<ClientRecord> _clientMatches(List<ClientRecord> clients) {
    final query = _name.text.trim().toLowerCase();
    if (query.isEmpty) return const [];
    return [
      for (final client in clients)
        if (client.id != _picked?.id &&
            (client.name.toLowerCase().contains(query) ||
                client.phone.toLowerCase().contains(query) ||
                client.email.toLowerCase().contains(query)))
          client,
    ].take(6).toList();
  }

  @override
  Widget build(BuildContext context) {
    final projects = ref.watch(realtyProjectsProvider).value ?? const <RealtyProject>[];
    final clients = ref.watch(realtyClientsProvider).value ?? const <ClientRecord>[];
    final compact = MediaQuery.sizeOf(context).width < AppBreakpoints.compact;
    RealtyProject? project;
    for (final item in projects) {
      if (item.id == _projectId) project = item;
    }

    return PermissionGate(
      permission: _editing ? Permission.realtyEdit : Permission.realtyCreate,
      fallback: const Scaffold(body: Center(child: Text('No access'))),
      child: Scaffold(
        appBar: AppBar(
          title: Text(_editing ? 'Edit buyer interest' : 'Add buyer interest'),
          actions: [
            if (_editing)
              PermissionGate(
                permission: Permission.realtyDelete,
                child: IconButton(
                  tooltip: 'Remove interest',
                  onPressed: _loading ? null : _delete,
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
          ],
        ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              compact ? AppBreakpoints.navClearance : 32,
            ),
            children: [
              Text('Buyer', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(
                'Pick a client from Clients, or enter a new buyer. They stay in Clients and show under Realty → Buyers.',
                style: TextStyle(color: AppColors.muted),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Client name',
                  hintText: 'Search existing or type a new name',
                ),
                validator: (value) =>
                    (value == null || value.trim().isEmpty) ? 'Enter the buyer name' : null,
                onChanged: (value) {
                  if (_picked != null && value.trim().toLowerCase() != _picked!.name.toLowerCase()) {
                    setState(() => _picked = null);
                  } else {
                    setState(() {});
                  }
                },
              ),
              if (_clientMatches(clients).isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final client in _clientMatches(clients))
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.person_outline),
                    title: Text(client.name),
                    subtitle: Text(
                      [
                        if (client.phone.isNotEmpty) client.phone,
                        if (client.email.isNotEmpty) client.email,
                      ].join(' · '),
                    ),
                    selected: _picked?.id == client.id,
                    onTap: () => _applyClient(client),
                  ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email'),
              ),
              const SizedBox(height: 24),
              Text('Project & inventory', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey('${_projectId ?? ''}-${projects.length}'),
                initialValue: project == null ? null : _projectId,
                decoration: const InputDecoration(labelText: 'Project'),
                items: [
                  for (final item in projects)
                    DropdownMenuItem(value: item.id, child: Text(item.name)),
                ],
                validator: (value) => (value == null || value.isEmpty) ? 'Choose a project' : null,
                onChanged: (value) {
                  setState(() {
                    _projectId = value;
                    _unitIds.clear();
                    if (widget.unitId != null && value == widget.projectId) {
                      _unitIds.add(widget.unitId!);
                    }
                  });
                },
              ),
              const SizedBox(height: 16),
              Text('Interested inventory', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(
                'Select one or more units. Leave none selected if they are open to the whole project.',
                style: TextStyle(color: AppColors.muted, fontSize: 13),
              ),
              const SizedBox(height: 8),
              if (project == null)
                Text('Choose a project first.', style: TextStyle(color: AppColors.muted))
              else if (project.units.isEmpty)
                Text('This project has no inventory yet.', style: TextStyle(color: AppColors.muted))
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilterChip(
                      label: const Text('Whole project'),
                      selected: _unitIds.isEmpty,
                      onSelected: (_) => setState(_unitIds.clear),
                    ),
                    for (final unit in project.units)
                      FilterChip(
                        label: Text(
                          [
                            unit.unitNumber,
                            unit.type.label,
                            if (unit.status != RealtyUnitStatus.available) unit.status.label,
                          ].join(' · '),
                        ),
                        selected: _unitIds.contains(unit.id),
                        onSelected: (selected) {
                          setState(() {
                            if (selected) {
                              _unitIds.add(unit.id);
                            } else {
                              _unitIds.remove(unit.id);
                            }
                          });
                        },
                      ),
                  ],
                ),
              const SizedBox(height: 16),
              DropdownButtonFormField<RealtyInterestStage>(
                initialValue: _stage,
                decoration: const InputDecoration(labelText: 'Stage'),
                items: [
                  for (final stage in RealtyInterestStage.values)
                    DropdownMenuItem(value: stage, child: Text(stage.label)),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _stage = value);
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _note,
                minLines: 3,
                maxLines: 5,
                decoration: const InputDecoration(labelText: 'Notes'),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _loading ? null : _save,
                child: Text(_editing ? 'Save interest' : 'Save buyer interest'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
