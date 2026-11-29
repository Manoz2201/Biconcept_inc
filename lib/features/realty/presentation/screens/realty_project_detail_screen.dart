import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/permission_gate.dart';
import '../../../../theme/app_theme.dart';
import '../../../../util/format.dart';
import '../../../rbac/domain/permission.dart';
import '../../domain/realty_models.dart';
import '../realty_providers.dart';

class RealtyProjectDetailScreen extends ConsumerWidget {
  const RealtyProjectDetailScreen({super.key, required this.projectId});

  final String projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(realtyProjectProvider(projectId));
    return PermissionGate(
      permission: Permission.realtyView,
      fallback: const Scaffold(body: Center(child: Text('No access'))),
      child: async.when(
        loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
        error: (error, _) => Scaffold(body: Center(child: Text('$error'))),
        data: (project) {
          if (project == null) {
            return const Scaffold(body: Center(child: Text('Project not found')));
          }
          return Scaffold(
            appBar: AppBar(
              title: Text(project.name),
              actions: [
                PermissionGate(
                  permission: Permission.realtyEdit,
                  child: IconButton(
                    tooltip: 'Edit project',
                    onPressed: () => context.push('/realty/$projectId/edit'),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                ),
                PermissionGate(
                  permission: Permission.realtyDelete,
                  child: IconButton(
                    tooltip: 'Delete project',
                    onPressed: () => _deleteProject(context, ref, project),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ),
              ],
            ),
            floatingActionButton: PermissionGate(
              permission: Permission.realtyCreate,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  FloatingActionButton.extended(
                    heroTag: 'realty-interest',
                    onPressed: () => context.push('/realty/interest/new?projectId=$projectId'),
                    icon: const Icon(Icons.person_add_outlined),
                    label: const Text('Add buyer'),
                  ),
                  const SizedBox(height: 12),
                  FloatingActionButton.extended(
                    heroTag: 'realty-unit',
                    onPressed: () => context.push('/realty/$projectId/units/new'),
                    icon: const Icon(Icons.add),
                    label: const Text('Add inventory'),
                  ),
                ],
              ),
            ),
            body: ListView(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                MediaQuery.sizeOf(context).width < AppBreakpoints.compact
                    ? AppBreakpoints.navClearance + 72
                    : 160,
              ),
              children: [
                Text(project.type.label, style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Text(
                  [
                    if (project.location.isNotEmpty) project.location,
                    if (project.city.isNotEmpty) project.city,
                  ].join(', '),
                  style: TextStyle(color: AppColors.muted, fontSize: 15),
                ),
                if (project.address.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(project.address),
                ],
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _chip('${project.units.length} units'),
                    _chip('${project.availableCount} available'),
                    _chip('${project.soldCount} sold'),
                    if (project.developer.isNotEmpty) _chip(project.developer),
                    if (project.rera.isNotEmpty) _chip(project.rera),
                  ],
                ),
                if (project.description.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Text('Details', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text(project.description),
                ],
                if (project.amenities.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text('Amenities', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text(project.amenities),
                ],
                const SizedBox(height: 24),
                Text('Inventory', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                if (project.units.isEmpty)
                  Text('No inventory yet. Add a unit, plot, or apartment.', style: TextStyle(color: AppColors.muted))
                else
                  for (final unit in project.units)
                    Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        title: Text('${unit.unitNumber} · ${unit.type.label}'),
                        subtitle: Text(
                          [
                            unit.status.label,
                            if (unit.tower.isNotEmpty) 'Tower ${unit.tower}',
                            if (unit.floor.isNotEmpty) 'Floor ${unit.floor}',
                            if (unit.areaSqft != null) '${formatQty(unit.areaSqft)} sqft',
                            if (unit.price != null) inr(unit.price!),
                          ].join(' · '),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push('/realty/$projectId/units/${unit.id}'),
                      ),
                    ),
                const SizedBox(height: 24),
                Text('Interested buyers', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                _ProjectBuyers(project: project),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _chip(String label) {
    return Chip(label: Text(label), visualDensity: VisualDensity.compact);
  }

  Future<void> _deleteProject(BuildContext context, WidgetRef ref, RealtyProject project) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete project'),
        content: Text('Remove "${project.name}" and all of its inventory?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(realtyInterestStoreProvider).dropProject(project.id);
    await ref.read(realtyStoreProvider).delete(project.id);
    ref.invalidate(realtyProjectsProvider);
    invalidateRealtyInterest(ref, projectId: project.id);
    if (!context.mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/app');
    }
  }
}

class _ProjectBuyers extends ConsumerWidget {
  const _ProjectBuyers({required this.project});

  final RealtyProject project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(realtyProjectInterestsProvider(project.id));
    return async.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => Text('$error'),
      data: (interests) {
        if (interests.isEmpty) {
          return Text(
            'No buyers yet. Add a client and mark the units they are interested in.',
            style: TextStyle(color: AppColors.muted),
          );
        }
        return Column(
          children: [
            for (final interest in interests)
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
      },
    );
  }
}
