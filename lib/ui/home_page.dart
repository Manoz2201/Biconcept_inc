import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../agent/catalog_tools.dart';
import '../data/app_update_service.dart';
import '../data/appwrite_auto_sync.dart';
import '../data/catalog_repository.dart';
import '../data/draft_store.dart';
import '../data/incoming_share.dart';
import '../models/estimate_document.dart';
import '../models/estimate_models.dart';
import '../theme/app_theme.dart';
import '../features/realty/presentation/screens/realty_list_screen.dart';
import 'agent_panel.dart';
import 'clients_page.dart';
import 'dashboard_page.dart';
import 'estimates_page.dart';
import 'incoming_share_sheet.dart';
import 'new_estimate_flow.dart';
import 'calendar_page.dart';
import 'quotation_editor.dart';
import 'rate_card_page.dart';
import 'settings_page.dart';
import 'widgets/app_nav.dart';
import 'widgets/ui_kit.dart';

class EstimateHomePage extends StatefulWidget {
  const EstimateHomePage({super.key});

  @override
  State<EstimateHomePage> createState() => _EstimateHomePageState();
}

class _EstimateHomePageState extends State<EstimateHomePage> with WidgetsBindingObserver {
  static const _homeTab = 0;
  static const _estimatesTab = 1;
  static const _clientsTab = 2;
  static const _realtyTab = 3;
  static const _calendarTab = 4;
  static const _ratesTab = 5;
  static const _settingsTab = 6;

  late Future<EstimateCatalog> _catalogFuture;
  int _tab = 0;
  String _query = '';
  EstimateStatus? _statusFilter;
  List<EstimateDraft> _drafts = [];
  bool _showAgent = true;
  final _agentKey = GlobalKey<CollapsibleAgentPanelState>();
  final _clientsKey = GlobalKey<ClientsPageState>();
  final _settingsKey = GlobalKey<SettingsPageState>();
  int _appliedSync = 0;

  bool _handlingShare = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppwriteAutoSync.instance.addListener(_onAutoSync);
    IncomingShareInbox.instance.addListener(_onIncomingShare);
    _catalogFuture = CatalogRepository.instance.load();
    _reloadDrafts();
    unawaited(AppwriteAutoSync.instance.ensureStarted());
    unawaited(IncomingShareInbox.instance.ensureStarted().then((_) => _consumeIncomingShare()));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppwriteAutoSync.instance.removeListener(_onAutoSync);
    IncomingShareInbox.instance.removeListener(_onIncomingShare);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(AppwriteAutoSync.instance.syncOnResume());
    }
  }

  void _onIncomingShare() {
    unawaited(_consumeIncomingShare());
  }

  Future<void> _consumeIncomingShare() async {
    if (!mounted || _handlingShare) return;
    final catalog = CatalogRepository.instance.catalog ?? await _catalogFuture;
    final drafts = _drafts.isEmpty ? await DraftStore().list() : _drafts;
    if (!mounted) return;
    final files = IncomingShareInbox.instance.take();
    if (files.isEmpty) return;
    _handlingShare = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (!mounted) return;
        await handleIncomingShare(
          context: context,
          files: files,
          catalog: catalog,
          drafts: drafts,
          onChanged: _reloadAppData,
        );
      } finally {
        _handlingShare = false;
      }
    });
  }

  void _onAutoSync() {
    final generation = AppwriteAutoSync.instance.applyGeneration;
    if (generation <= _appliedSync) return;
    _appliedSync = generation;
    unawaited(_reloadAfterSync());
  }

  Future<void> _reloadAfterSync() async {
    await _reloadDrafts();
    await _clientsKey.currentState?.reload();
    await CatalogRepository.instance.reload();
  }

  Future<void> _reloadAppData() async {
    await _reloadDrafts();
    await _clientsKey.currentState?.reload();
  }

  Future<void> _reloadDrafts() async {
    final drafts = await DraftStore().list();
    if (!mounted) return;
    setState(() => _drafts = drafts);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<EstimateCatalog>(
      future: _catalogFuture,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(body: Center(child: Text('Could not load catalog: ${snapshot.error}')));
        }
        if (!snapshot.hasData) {
          return Scaffold(
            body: Center(child: CircularProgressIndicator(color: AppColors.primary)),
          );
        }
        return ListenableBuilder(
          listenable: CatalogRepository.instance,
          builder: (context, _) => _shell(CatalogRepository.instance.catalog ?? snapshot.data!),
        );
      },
    );
  }

  Widget _shell(EstimateCatalog catalog) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < AppBreakpoints.compact;
        return Scaffold(
          backgroundColor: AppPalette.of(context).backgroundBase,
          extendBody: compact,
          resizeToAvoidBottomInset: true,
          body: SafeArea(
            bottom: false,
            child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!compact)
                AppSidebar(
                  index: _tab,
                  onSelect: (index) => setState(() {
                    _tab = index;
                    _query = '';
                  }),
                ),
              Expanded(
                child: Column(
                  children: [
                    if (compact)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            SettingsNavButton(
                              selected: _tab == _settingsTab,
                              onPressed: () => setState(() {
                                _tab = _settingsTab;
                                _query = '';
                              }),
                            ),
                            AgentLauncherButton(onPressed: () => _openAgentSheet(catalog)),
                          ],
                        ),
                      ),
                    if (_tab != _settingsTab)
                      ListenableBuilder(
                        listenable: AppUpdateNotice.instance,
                        builder: (context, _) {
                          final notice = AppUpdateNotice.instance;
                          final release = notice.latest;
                          if (!notice.available || release == null) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                            child: Material(
                              color: AppColors.primary.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(16),
                              child: ListTile(
                                leading: Icon(Icons.system_update_alt, color: AppColors.primary),
                                title: Text('BiConcept ${release.display} is ready'),
                                subtitle: const Text('Download and install in the app — GitHub will not open'),
                                trailing: TextButton(
                                  onPressed: () {
                                    setState(() => _tab = _settingsTab);
                                    WidgetsBinding.instance.addPostFrameCallback((_) {
                                      unawaited(_settingsKey.currentState?.installAvailableUpdate() ?? Future<void>.value());
                                    });
                                  },
                                  child: const Text('Install'),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    if (_tab == _clientsTab)
                      AppHeader(
                        title: '',
                        muted: true,
                        compact: compact,
                        searchHint: _searchHint,
                        onSearch: (value) => setState(() => _query = value.trim()),
                      ),
                    Expanded(
                      child: IndexedStack(
                        index: _tab,
                        children: [
                          DashboardPage(
                            drafts: _drafts,
                            onOpenEstimates: () => setState(() {
                              _tab = _estimatesTab;
                              _statusFilter = null;
                            }),
                            onOpenStatus: (status) => setState(() {
                              _tab = _estimatesTab;
                              _statusFilter = status;
                            }),
                            onOpenCalendar: () => setState(() => _tab = _calendarTab),
                            onOpenRealty: () => setState(() => _tab = _realtyTab),
                          ),
                          EstimatesPage(
                            drafts: _drafts,
                            catalog: catalog,
                            compact: compact,
                            statusFilter: _statusFilter,
                            onStatusFilter: (status) => setState(() => _statusFilter = status),
                            onCreate: () => _newEstimate(catalog),
                            onChanged: () async {
                              await _reloadDrafts();
                              await _clientsKey.currentState?.reload();
                            },
                          ),
                          ClientsPage(
                            key: _clientsKey,
                            query: _query,
                            drafts: _drafts,
                            compact: compact,
                            catalog: catalog,
                            onEstimatesChanged: _reloadDrafts,
                            onOpenQuotation: (draft) => _openQuotation(catalog, draft),
                          ),
                          const RealtyListScreen(embedded: true),
                          CalendarPage(drafts: _drafts, compact: compact),
                          RateCardPage(catalog: catalog, query: _query, compact: compact),
                          SettingsPage(
                            key: _settingsKey,
                            embedded: true,
                            onAppDataChanged: () async {
                              await _reloadDrafts();
                              await _clientsKey.currentState?.reload();
                              await CatalogRepository.instance.reload();
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (!compact) ...[
                const VerticalDivider(width: 1),
                CollapsibleAgentPanel(
                  key: _agentKey,
                  catalog: catalog,
                  initiallyExpanded: _showAgent,
                  onExpandedChanged: (value) => setState(() => _showAgent = value),
                  settingsSelected: _tab == _settingsTab,
                  onOpenSettings: () => setState(() {
                    _tab = _settingsTab;
                    _query = '';
                  }),
                  actions: AgentActions(
                    onNavigate: (screen) => _navigate(screen),
                    onOpenQuotation: (draft) => _openQuotation(catalog, draft),
                    onEstimatesChanged: _reloadDrafts,
                    onAppDataChanged: _reloadAppData,
                  ),
                ),
              ],
            ],
            ),
          ),
          floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
          floatingActionButton: _tab == _estimatesTab
              ? FloatingActionButton(
                  onPressed: () => _newEstimate(catalog),
                  tooltip: 'New estimate',
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                  child: const Icon(Icons.add, size: 28),
                )
              : _tab == _clientsTab
                  ? FloatingActionButton(
                      onPressed: () => _addClient(),
                      tooltip: 'New client',
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      child: const Icon(Icons.add, size: 28),
                    )
                  : _tab == _realtyTab
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            FloatingActionButton.extended(
                              heroTag: 'home-realty-buyer',
                              onPressed: () => context.push('/realty/interest/new'),
                              tooltip: 'Add buyer',
                              icon: const Icon(Icons.person_add_outlined),
                              label: const Text('Add buyer'),
                            ),
                            const SizedBox(height: 12),
                            FloatingActionButton.extended(
                              heroTag: 'home-realty-project',
                              onPressed: () => context.push('/realty/new'),
                              tooltip: 'Add project',
                              icon: const Icon(Icons.add),
                              label: const Text('Add project'),
                            ),
                          ],
                        )
                      : null,
          bottomNavigationBar: compact
              ? AppBottomNav(
                  selectedIndex: _tab,
                  onSelect: (index) => setState(() {
                    _tab = index;
                    _query = '';
                  }),
                )
              : null,
        );
      },
    );
  }

  void _navigate(String screen) {
    setState(() {
      switch (screen) {
        case 'dashboard':
          _tab = _homeTab;
        case 'estimates':
          _tab = _estimatesTab;
        case 'clients':
        case 'client':
        case 'crm':
          _tab = _clientsTab;
        case 'realty':
        case 'real estate':
        case 'realestate':
        case 'inventory':
          _tab = _realtyTab;
        case 'calendar':
        case 'accounts':
        case 'payments':
          _tab = _calendarTab;
        case 'rate_card':
        case 'rate card':
          _tab = _ratesTab;
        case 'settings':
          _tab = _settingsTab;
      }
    });
  }

  Future<void> _openQuotation(EstimateCatalog catalog, EstimateDraft draft) async {
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => QuotationEditorPage(catalog: catalog, draft: draft),
      ),
    );
    await _reloadDrafts();
  }

  void _openAgentSheet(EstimateCatalog catalog) {
    showAgentSheet(
      context: context,
      panel: AgentPanel(
        catalog: catalog,
        onCollapse: () => Navigator.pop(context),
        settingsSelected: _tab == _settingsTab,
        onOpenSettings: () {
          Navigator.pop(context);
          setState(() {
            _tab = _settingsTab;
            _query = '';
          });
        },
        actions: AgentActions(
          onNavigate: (screen) {
            Navigator.pop(context);
            _navigate(screen);
          },
          onOpenQuotation: (draft) async {
            Navigator.pop(context);
            await _openQuotation(catalog, draft);
          },
          onEstimatesChanged: _reloadDrafts,
          onAppDataChanged: _reloadAppData,
        ),
      ),
    );
  }

  String get _searchHint => switch (_tab) {
        _estimatesTab => 'Search client or project',
        _clientsTab => 'Search client, phone or project',
        _ratesTab => 'Search work type, scope or area',
        _ => 'Search',
      };

  Future<void> _addClient() async {
    await _clientsKey.currentState?.addClient();
  }

  Future<void> _newEstimate(EstimateCatalog catalog) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => NewEstimateFlow(catalog: catalog)),
    );
    await _reloadDrafts();
  }
}
