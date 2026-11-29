import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/permission_gate.dart';
import '../../../../theme/app_theme.dart';
import '../../../../ui/widgets/app_pull_to_sync.dart';
import '../../../rbac/domain/permission.dart';
import '../../domain/realty_models.dart';
import '../realty_providers.dart';

class RealtyListScreen extends ConsumerStatefulWidget {
  const RealtyListScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  ConsumerState<RealtyListScreen> createState() => _RealtyListScreenState();
}

class _RealtyListScreenState extends ConsumerState<RealtyListScreen> {
  final _search = TextEditingController();
  RealtyProjectType? _type;
  var _buyers = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(realtyProjectsProvider);
    final compact = MediaQuery.sizeOf(context).width < AppBreakpoints.compact;
    final addAction = widget.embedded
        ? null
        : PermissionGate(
            permission: Permission.realtyCreate,
            child: Padding(
              padding: EdgeInsets.only(bottom: compact ? AppBreakpoints.navClearance : 0),
              child: FloatingActionButton.extended(
                onPressed: () => context.push(_buyers ? '/realty/interest/new' : '/realty/new'),
                icon: Icon(_buyers ? Icons.person_add_outlined : Icons.add),
                label: Text(_buyers ? 'Add buyer' : 'Add project'),
              ),
            ),
          );
    return PermissionGate(
      permission: Permission.realtyView,
      fallback: const Scaffold(body: Center(child: Text('No access'))),
      child: Scaffold(
        appBar: widget.embedded ? null : AppBar(title: const Text('Real estate')),
        floatingActionButton: addAction,
        body: async.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(child: Text('$error')),
          data: (projects) {
            return Column(
              children: [
                if (widget.embedded)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'real estate',
                        style: TextStyle(
                          color: AppColors.text,
                          fontSize: compact ? 32 : 48,
                          height: 1.15,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.8,
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('Projects'), icon: Icon(Icons.apartment_outlined)),
                        ButtonSegment(value: true, label: Text('Buyers'), icon: Icon(Icons.people_outline)),
                      ],
                      selected: {_buyers},
                      onSelectionChanged: (value) => setState(() => _buyers = value.first),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    controller: _search,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: _buyers
                          ? 'Search buyer, phone, or project'
                          : 'Search project, city, or location',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                if (!_buyers)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        FilterChip(
                          label: const Text('All types'),
                          selected: _type == null,
                          onSelected: (_) => setState(() => _type = null),
                        ),
                        for (final type in RealtyProjectType.values)
                          Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: FilterChip(
                              label: Text(type.label),
                              selected: _type == type,
                              onSelected: (_) => setState(() => _type = type),
                            ),
                          ),
                      ],
                    ),
                  ),
                if (widget.embedded && _buyers)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: PermissionGate(
                        permission: Permission.realtyCreate,
                        child: FilledButton.icon(
                          onPressed: () => context.push('/realty/interest/new'),
                          icon: const Icon(Icons.person_add_outlined),
                          label: const Text('Add buyer interest'),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                Expanded(
                  child: AppPullToSync(
                    onSynced: () async {
                      ref.invalidate(realtyProjectsProvider);
                      ref.invalidate(realtyInterestsProvider);
                    },
                    child: _buyers
                        ? _BuyersPane(
                            projects: projects,
                            query: _search.text.trim().toLowerCase(),
                            compact: compact,
                          )
                        : _ProjectsPane(
                            projects: projects,
                            query: _search.text.trim().toLowerCase(),
                            type: _type,
                            compact: compact,
                          ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ProjectsPane extends StatelessWidget {
  const _ProjectsPane({
    required this.projects,
    required this.query,
    required this.type,
    required this.compact,
  });

  final List<RealtyProject> projects;
  final String query;
  final RealtyProjectType? type;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final filtered = [
      for (final project in projects)
        if ((type == null || project.type == type) &&
            (query.isEmpty ||
                project.name.toLowerCase().contains(query) ||
                project.city.toLowerCase().contains(query) ||
                project.location.toLowerCase().contains(query)))
          project,
    ];
    if (filtered.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 120),
          Text(
            'No real-estate projects yet. Add a project to start inventory.',
            style: TextStyle(color: AppColors.muted),
            textAlign: TextAlign.center,
          ),
        ],
      );
    }
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, 8, 16, compact ? AppBreakpoints.navClearance : 88),
      itemCount: filtered.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final project = filtered[index];
        return ListTile(
          tileColor: AppColors.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(project.name),
          subtitle: Text(
            [
              project.type.label,
              if (project.city.isNotEmpty) project.city,
              '${project.units.length} units · ${project.availableCount} available',
            ].join(' · '),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/realty/${project.id}'),
        );
      },
    );
  }
}

class _BuyersPane extends ConsumerWidget {
  const _BuyersPane({
    required this.projects,
    required this.query,
    required this.compact,
  });

  final List<RealtyProject> projects;
  final String query;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(realtyInterestsProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(child: Text('$error')),
      data: (interests) {
        final byId = {for (final project in projects) project.id: project};
        final filtered = [
          for (final interest in interests)
            if (query.isEmpty ||
                interest.clientName.toLowerCase().contains(query) ||
                interest.clientPhone.toLowerCase().contains(query) ||
                (byId[interest.projectId]?.name.toLowerCase().contains(query) ?? false))
              interest,
        ];
        if (filtered.isEmpty) {
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              const SizedBox(height: 120),
              Text(
                'No buyer interests yet. Add a buyer and mark the units they want.',
                style: TextStyle(color: AppColors.muted),
                textAlign: TextAlign.center,
              ),
            ],
          );
        }
        return ListView.separated(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(16, 8, 16, compact ? AppBreakpoints.navClearance : 88),
          itemCount: filtered.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final interest = filtered[index];
            final project = byId[interest.projectId];
            return ListTile(
              tileColor: AppColors.card,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              leading: const Icon(Icons.person_outline),
              title: Text(interest.clientName.isEmpty ? 'Buyer' : interest.clientName),
              subtitle: Text(
                [
                  project?.name ?? 'Project',
                  realtyInterestUnitsLabel(project, interest),
                  interest.stage.label,
                  if (interest.clientPhone.isNotEmpty) interest.clientPhone,
                ].join(' · '),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/realty/interest/${interest.id}'),
            );
          },
        );
      },
    );
  }
}
