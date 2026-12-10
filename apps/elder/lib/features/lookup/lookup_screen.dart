import 'dart:async' show Timer, unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_core/api.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_diagram_viewer/penguin_diagram_viewer.dart';
import 'package:penguin_core/offline.dart';
import 'package:penguin_core/ui.dart';

import '../../core/elder_providers.dart';
import '../../core/elder_repositories.dart';
import '../../core/models/models.dart';
import 'resource_detail_screens.dart';
import 'static_views_screens.dart';
import 'village_id_detector.dart';
import 'widgets/lookup_widgets.dart';

/// Filter category tabs exposed on [LookupScreen].
enum LookupCategory {
  /// Universal search and Village ID resolution mode.
  search('Search', 'search'),

  /// Infrastructure entities inventory (`GET /api/v1/entities`).
  entities('Entities', 'entities'),

  /// Runtime services catalog (`GET /api/v1/services`).
  services('Services', 'services'),

  /// SBOM vulnerabilities (`GET /api/v1/vulnerabilities`).
  vulnerabilities('Vulnerabilities', 'vulnerabilities'),

  /// Knowledge documents and portal pages (`/documents` and `/pages`).
  runbooks('Runbooks', 'runbooks'),

  /// Read-only architecture diagrams (`GET /api/v1/diagrams`).
  diagrams('Diagrams', 'diagrams'),

  /// Read-only CI/CD release flows and automation stream playbooks.
  flowsAndStreams('Flows & Streams', 'flows'),

  /// Serverless CodeRun functions (`GET /api/v1/runs`).
  codeRuns('CodeRuns', 'runs');

  const LookupCategory(this.label, this.queryValue);

  /// Human-readable filter chip label.
  final String label;

  /// Canonical query parameter identifier for deep links.
  final String queryValue;

  /// Resolves a URL query string [raw] to its [LookupCategory], defaulting to
  /// [LookupCategory.search] when `null` or unrecognized.
  static LookupCategory fromQueryParam(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) {
      return LookupCategory.search;
    }
    return switch (normalized) {
      'search' => LookupCategory.search,
      'entities' || 'entity' => LookupCategory.entities,
      'services' || 'service' => LookupCategory.services,
      'vulnerabilities' ||
      'vulnerability' ||
      'vulns' ||
      'vuln' => LookupCategory.vulnerabilities,
      'runbooks' ||
      'runbook' ||
      'documents' ||
      'document' ||
      'docs' ||
      'pages' ||
      'page' => LookupCategory.runbooks,
      'diagrams' || 'diagram' => LookupCategory.diagrams,
      'flows' ||
      'flow' ||
      'streams' ||
      'stream' ||
      'playbooks' ||
      'flows_and_streams' ||
      'flows-and-streams' => LookupCategory.flowsAndStreams,
      'runs' ||
      'run' ||
      'coderuns' ||
      'code_runs' ||
      'code-runs' => LookupCategory.codeRuns,
      _ => LookupCategory.search,
    };
  }
}

enum _RunbookSubTab { documents, pages }

sealed class _SelectedLookupResource {
  const _SelectedLookupResource();

  String get title;
  String get route;
  Object? get extra => null;
}

final class _SelectedEntityResource extends _SelectedLookupResource {
  const _SelectedEntityResource({required this.id, required this.name});
  final int id;
  final String name;
  @override
  String get title => name;
  @override
  String get route => '/lookup/entity/$id';
}

final class _SelectedServiceResource extends _SelectedLookupResource {
  const _SelectedServiceResource({required this.id, required this.name});
  final int id;
  final String name;
  @override
  String get title => name;
  @override
  String get route => '/lookup/service/$id';
}

final class _SelectedVulnerabilityResource extends _SelectedLookupResource {
  const _SelectedVulnerabilityResource({required this.id, required this.cveId});
  final int id;
  final String cveId;
  @override
  String get title => cveId;
  @override
  String get route => '/lookup/vuln/$id';
}

final class _SelectedDocumentResource extends _SelectedLookupResource {
  const _SelectedDocumentResource({
    required this.slug,
    required this.docTitle,
    required this.isPage,
  });
  final String slug;
  final String docTitle;
  final bool isPage;
  @override
  String get title => docTitle;
  @override
  String get route =>
      '${isPage ? '/lookup/page' : '/lookup/doc'}/${Uri.encodeComponent(slug)}';
}

final class _SelectedDiagramResource extends _SelectedLookupResource {
  const _SelectedDiagramResource({
    required this.id,
    required this.diagramTitle,
    this.preview,
  });
  final int id;
  final String diagramTitle;
  final DiagramPreview? preview;
  @override
  String get title => diagramTitle;
  @override
  String get route => '/lookup/diagram/$id';
  @override
  Object? get extra => preview;
}

final class _SelectedFlowResource extends _SelectedLookupResource {
  const _SelectedFlowResource({required this.id, required this.flowName});
  final int id;
  final String flowName;
  @override
  String get title => flowName;
  @override
  String get route => '/lookup/flow/$id';
}

final class _SelectedStreamResource extends _SelectedLookupResource {
  const _SelectedStreamResource({required this.id, required this.streamName});
  final int id;
  final String streamName;
  @override
  String get title => streamName;
  @override
  String get route => '/lookup/stream/$id';
}

final class _SelectedCodeRunResource extends _SelectedLookupResource {
  const _SelectedCodeRunResource({required this.id, required this.fnName});
  final int id;
  final String fnName;
  @override
  String get title => fnName;
  @override
  String get route => '/lookup/run/$id';
}

/// Universal Lookup & Inventory screen providing cross-resource search,
/// autocomplete suggestions, automatic `village_id` detection/resolution, and
/// browsable category lists for Entities, Services, Vulnerabilities, Runbooks,
/// Diagrams, Flows & Streams, and CodeRuns.
class LookupScreen extends ConsumerStatefulWidget {
  /// Creates a [LookupScreen], optionally pre-filled with [initialQuery] and
  /// [initialCategory].
  const LookupScreen({
    this.initialQuery,
    this.initialCategory,
    this.suggestDebounce = const Duration(milliseconds: 150),
    super.key,
  });

  /// Initial search or Village ID text populated from `/lookup?q=...`.
  final String? initialQuery;

  /// Initial category tab key populated from `/lookup?category=...`.
  final String? initialCategory;

  /// Delay applied before issuing autocomplete `/search/suggest` calls.
  final Duration suggestDebounce;

  @override
  ConsumerState<LookupScreen> createState() => _LookupScreenState();
}

class _LookupScreenState extends ConsumerState<LookupScreen> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _suggestTimer;

  late LookupCategory _category;
  _RunbookSubTab _runbookSubTab = _RunbookSubTab.documents;
  String? _vulnSeverityFilter;

  bool _isLoadingSearch = false;
  Failure? _searchFailure;
  ElderSearchResults? _searchResults;
  List<ElderSearchSuggestion> _suggestions = const <ElderSearchSuggestion>[];

  bool _isResolvingVillageId = false;
  VillageIdResolution? _villageResolution;
  Failure? _villageFailure;

  bool _isLoadingEntities = false;
  CachedSnapshot<PagedResult<ElderEntity>>? _entitiesSnapshot;
  Failure? _entitiesFailure;

  bool _isLoadingServices = false;
  CachedSnapshot<PagedResult<ElderService>>? _servicesSnapshot;
  Failure? _servicesFailure;

  bool _isLoadingVulns = false;
  CachedSnapshot<PagedResult<ElderVulnerability>>? _vulnsSnapshot;
  Failure? _vulnsFailure;

  bool _isLoadingDocs = false;
  PagedResult<ElderDocument>? _docsPage;
  Failure? _docsFailure;

  bool _isLoadingPages = false;
  PagedResult<ElderPage>? _pagesPage;
  Failure? _pagesFailure;

  bool _isLoadingDiagrams = false;
  PagedResult<ElderDiagramSummary>? _diagramsPage;
  Failure? _diagramsFailure;

  bool _isLoadingFlows = false;
  PagedResult<ElderFlowSummary>? _flowsPage;
  Failure? _flowsFailure;

  bool _isLoadingStreams = false;
  PagedResult<ElderStreamSummary>? _streamsPage;
  Failure? _streamsFailure;

  bool _isLoadingRuns = false;
  PagedResult<ElderRunFunction>? _runsPage;
  Failure? _runsFailure;

  _SelectedLookupResource? _tabletSelected;

  String get _trimmedQuery => _searchController.text.trim();

  @override
  void initState() {
    super.initState();
    _category = LookupCategory.fromQueryParam(widget.initialCategory);
    final initial = widget.initialQuery?.trim() ?? '';
    if (initial.isNotEmpty) {
      _searchController.text = initial;
    }

    if (initial.isNotEmpty && isVillageId(initial)) {
      unawaited(_resolveVillageId(initial));
    } else if (_category == LookupCategory.search) {
      if (initial.isNotEmpty) {
        unawaited(_performSearch(initial));
      }
    } else {
      unawaited(_loadCategory(_category));
    }
  }

  @override
  void didUpdateWidget(covariant LookupScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialCategory != widget.initialCategory) {
      final nextCat = LookupCategory.fromQueryParam(widget.initialCategory);
      if (nextCat != _category) {
        _category = nextCat;
        if (_category != LookupCategory.search) {
          unawaited(_loadCategory(_category));
        }
      }
    }
    if (oldWidget.initialQuery != widget.initialQuery) {
      final nextQuery = widget.initialQuery?.trim() ?? '';
      if (nextQuery != _trimmedQuery) {
        _searchController.text = nextQuery;
        if (nextQuery.isNotEmpty && isVillageId(nextQuery)) {
          unawaited(_resolveVillageId(nextQuery));
        } else if (_category == LookupCategory.search && nextQuery.isNotEmpty) {
          unawaited(_performSearch(nextQuery));
        }
      }
    }
  }

  @override
  void dispose() {
    _suggestTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _suggestTimer?.cancel();
    final trimmed = value.trim();

    if (trimmed.isEmpty) {
      setState(() {
        _suggestions = const <ElderSearchSuggestion>[];
        _villageResolution = null;
        _villageFailure = null;
        _searchFailure = null;
      });
      return;
    }

    if (isVillageId(trimmed)) {
      setState(() {
        _suggestions = const <ElderSearchSuggestion>[];
      });
      unawaited(_resolveVillageId(trimmed));
      return;
    }

    setState(() {
      _villageResolution = null;
      _villageFailure = null;
    });

    if (_category == LookupCategory.search && trimmed.length >= 2) {
      if (widget.suggestDebounce <= Duration.zero) {
        unawaited(_loadSuggestions(trimmed));
      } else {
        _suggestTimer = Timer(
          widget.suggestDebounce,
          () => unawaited(_loadSuggestions(trimmed)),
        );
      }
    } else if (_suggestions.isNotEmpty) {
      setState(() {
        _suggestions = const <ElderSearchSuggestion>[];
      });
    }
  }

  Future<void> _loadSuggestions(String query) async {
    final result = await ref.read(elderLookupRepositoryProvider).suggest(query);
    if (!mounted || _trimmedQuery != query) return;
    switch (result) {
      case Ok(:final value):
        setState(() {
          _suggestions = value;
        });
      case Err():
        setState(() {
          _suggestions = const <ElderSearchSuggestion>[];
        });
    }
  }

  Future<void> _resolveVillageId(
    String villageId, {
    bool navigateOnSuccess = false,
  }) async {
    setState(() {
      _isResolvingVillageId = true;
      _villageFailure = null;
    });
    final result = await ref
        .read(elderLookupRepositoryProvider)
        .resolveVillageId(villageId);
    if (!mounted || _trimmedQuery != villageId) return;

    switch (result) {
      case Ok(:final value):
        setState(() {
          _villageResolution = value;
          _isResolvingVillageId = false;
        });
        if (navigateOnSuccess) {
          final route = routeForVillageResolution(value);
          if (route != null) {
            navigateToLookupRoute(context, route);
          }
        }
      case Err(:final failure):
        setState(() {
          _villageResolution = null;
          _villageFailure = failure;
          _isResolvingVillageId = false;
        });
    }
  }

  Future<void> _onSearchSubmitted([String? raw]) async {
    _suggestTimer?.cancel();
    final query = (raw ?? _searchController.text).trim();
    setState(() {
      _suggestions = const <ElderSearchSuggestion>[];
    });

    if (query.isNotEmpty && isVillageId(query)) {
      final existing = _villageResolution;
      if (existing != null &&
          existing.villageId.toLowerCase() == query.toLowerCase()) {
        final route = routeForVillageResolution(existing);
        if (route != null) {
          navigateToLookupRoute(context, route);
          return;
        }
      }
      await _resolveVillageId(query, navigateOnSuccess: true);
      return;
    }

    if (_category == LookupCategory.search) {
      if (query.isEmpty) {
        setState(() {
          _searchResults = null;
          _searchFailure = null;
        });
        return;
      }
      await _performSearch(query);
    } else {
      await _loadCategory(_category);
    }
  }

  Future<void> _performSearch(String query) async {
    setState(() {
      _isLoadingSearch = true;
      _searchFailure = null;
    });
    final result = await ref.read(elderLookupRepositoryProvider).search(query);
    if (!mounted) return;
    switch (result) {
      case Ok(:final value):
        setState(() {
          _searchResults = value;
          _isLoadingSearch = false;
        });
      case Err(:final failure):
        setState(() {
          _searchFailure = failure;
          _isLoadingSearch = false;
        });
    }
  }

  void _selectCategory(LookupCategory category) {
    if (_category == category && category != LookupCategory.search) {
      return;
    }
    setState(() {
      _category = category;
      _suggestions = const <ElderSearchSuggestion>[];
    });
    if (category != LookupCategory.search) {
      unawaited(_loadCategory(category));
    }
  }

  Future<void> _loadCategory(LookupCategory category) async {
    final q = _trimmedQuery.isEmpty || isVillageId(_trimmedQuery)
        ? null
        : _trimmedQuery;
    final repo = ref.read(elderLookupRepositoryProvider);

    switch (category) {
      case LookupCategory.search:
        if (q != null) {
          await _performSearch(q);
        }
      case LookupCategory.entities:
        setState(() {
          _isLoadingEntities = true;
          _entitiesFailure = null;
        });
        final res = await repo.fetchEntities(name: q);
        if (!mounted) return;
        switch (res) {
          case Ok(:final value):
            setState(() {
              _entitiesSnapshot = value;
              _isLoadingEntities = false;
            });
          case Err(:final failure):
            setState(() {
              _entitiesFailure = failure;
              _isLoadingEntities = false;
            });
        }
      case LookupCategory.services:
        setState(() {
          _isLoadingServices = true;
          _servicesFailure = null;
        });
        final res = await repo.fetchServices(search: q);
        if (!mounted) return;
        switch (res) {
          case Ok(:final value):
            setState(() {
              _servicesSnapshot = value;
              _isLoadingServices = false;
            });
          case Err(:final failure):
            setState(() {
              _servicesFailure = failure;
              _isLoadingServices = false;
            });
        }
      case LookupCategory.vulnerabilities:
        setState(() {
          _isLoadingVulns = true;
          _vulnsFailure = null;
        });
        final res = await repo.fetchVulnerabilities(
          search: q,
          severity: _vulnSeverityFilter,
        );
        if (!mounted) return;
        switch (res) {
          case Ok(:final value):
            setState(() {
              _vulnsSnapshot = value;
              _isLoadingVulns = false;
            });
          case Err(:final failure):
            setState(() {
              _vulnsFailure = failure;
              _isLoadingVulns = false;
            });
        }
      case LookupCategory.runbooks:
        if (_runbookSubTab == _RunbookSubTab.documents) {
          setState(() {
            _isLoadingDocs = true;
            _docsFailure = null;
          });
          final res = await repo.fetchDocuments(q: q);
          if (!mounted) return;
          switch (res) {
            case Ok(:final value):
              setState(() {
                _docsPage = value;
                _isLoadingDocs = false;
              });
            case Err(:final failure):
              setState(() {
                _docsFailure = failure;
                _isLoadingDocs = false;
              });
          }
        } else {
          setState(() {
            _isLoadingPages = true;
            _pagesFailure = null;
          });
          final res = await repo.fetchPages();
          if (!mounted) return;
          switch (res) {
            case Ok(:final value):
              setState(() {
                _pagesPage = value;
                _isLoadingPages = false;
              });
            case Err(:final failure):
              setState(() {
                _pagesFailure = failure;
                _isLoadingPages = false;
              });
          }
        }
      case LookupCategory.diagrams:
        setState(() {
          _isLoadingDiagrams = true;
          _diagramsFailure = null;
        });
        final res = await repo.fetchDiagrams(q: q);
        if (!mounted) return;
        switch (res) {
          case Ok(:final value):
            setState(() {
              _diagramsPage = value;
              _isLoadingDiagrams = false;
            });
          case Err(:final failure):
            setState(() {
              _diagramsFailure = failure;
              _isLoadingDiagrams = false;
            });
        }
      case LookupCategory.flowsAndStreams:
        await Future.wait<void>(<Future<void>>[_loadFlows(q), _loadStreams(q)]);
      case LookupCategory.codeRuns:
        setState(() {
          _isLoadingRuns = true;
          _runsFailure = null;
        });
        final res = await repo.fetchRuns(search: q);
        if (!mounted) return;
        switch (res) {
          case Ok(:final value):
            setState(() {
              _runsPage = value;
              _isLoadingRuns = false;
            });
          case Err(:final failure):
            setState(() {
              _runsFailure = failure;
              _isLoadingRuns = false;
            });
        }
    }
  }

  Future<void> _loadFlows(String? q) async {
    setState(() {
      _isLoadingFlows = true;
      _flowsFailure = null;
    });
    final res = await ref
        .read(elderLookupRepositoryProvider)
        .fetchFlows(search: q);
    if (!mounted) return;
    switch (res) {
      case Ok(:final value):
        setState(() {
          _flowsPage = value;
          _isLoadingFlows = false;
        });
      case Err(:final failure):
        setState(() {
          _flowsFailure = failure;
          _isLoadingFlows = false;
        });
    }
  }

  Future<void> _loadStreams(String? q) async {
    setState(() {
      _isLoadingStreams = true;
      _streamsFailure = null;
    });
    final res = await ref
        .read(elderLookupRepositoryProvider)
        .fetchStreams(q: q);
    if (!mounted) return;
    switch (res) {
      case Ok(:final value):
        setState(() {
          _streamsPage = value;
          _isLoadingStreams = false;
        });
      case Err(:final failure):
        setState(() {
          _streamsFailure = failure;
          _isLoadingStreams = false;
        });
    }
  }

  void _openLookupResource(
    _SelectedLookupResource resource, {
    required bool isTabletPane,
  }) {
    if (isTabletPane) {
      setState(() {
        _tabletSelected = resource;
      });
      return;
    }
    navigateToLookupRoute(context, resource.route, extra: resource.extra);
  }

  void _clearSearch() {
    _suggestTimer?.cancel();
    _searchController.clear();
    setState(() {
      _suggestions = const <ElderSearchSuggestion>[];
      _villageResolution = null;
      _villageFailure = null;
      _searchResults = null;
      _searchFailure = null;
    });
    if (_category != LookupCategory.search) {
      unawaited(_loadCategory(_category));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Lookup'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => unawaited(_loadCategory(_category)),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: AdaptiveLayout(
        phone: (BuildContext context) =>
            _buildPrimaryColumn(context, isTabletPane: false),
        tablet: (BuildContext context) => Row(
          children: <Widget>[
            SizedBox(
              width: 380,
              child: _buildPrimaryColumn(context, isTabletPane: true),
            ),
            const VerticalDivider(width: 1),
            Expanded(child: _buildTabletDetailPane(context)),
          ],
        ),
        expanded: (BuildContext context) => Row(
          children: <Widget>[
            SizedBox(
              width: 420,
              child: _buildPrimaryColumn(context, isTabletPane: true),
            ),
            const VerticalDivider(width: 1),
            Expanded(child: _buildTabletDetailPane(context)),
          ],
        ),
      ),
    );
  }

  Widget _buildPrimaryColumn(
    BuildContext context, {
    required bool isTabletPane,
  }) {
    final villageMatch = _trimmedQuery.isNotEmpty && isVillageId(_trimmedQuery);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            key: const Key('lookupSearchField'),
            controller: _searchController,
            textInputAction: TextInputAction.search,
            onChanged: _onQueryChanged,
            onSubmitted: _onSearchSubmitted,
            decoration: InputDecoration(
              hintText: 'Search entities, issues, or paste Village ID',
              prefixIcon: const Icon(Icons.search),
              border: const OutlineInputBorder(),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (_searchController.text.isNotEmpty)
                    IconButton(
                      key: const Key('lookupSearchClearButton'),
                      tooltip: 'Clear search',
                      onPressed: _clearSearch,
                      icon: const Icon(Icons.clear),
                    ),
                  IconButton(
                    key: const Key('lookupSearchSubmitButton'),
                    tooltip: 'Run search',
                    onPressed: () => unawaited(_onSearchSubmitted()),
                    icon: const Icon(Icons.arrow_forward),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (villageMatch)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _buildVillageIdBanner(context),
          ),
        if (_suggestions.isNotEmpty && !villageMatch)
          _buildSuggestionsList(context),
        _buildCategoryChips(),
        const Divider(height: 1),
        Expanded(
          child: _buildActiveCategoryBody(context, isTabletPane: isTabletPane),
        ),
      ],
    );
  }

  Widget _buildVillageIdBanner(BuildContext context) {
    if (_isResolvingVillageId) {
      return const Card(
        margin: EdgeInsets.only(bottom: 8),
        child: Padding(
          padding: EdgeInsets.all(12),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 12),
              Text('Resolving Village ID...'),
            ],
          ),
        ),
      );
    }

    if (_villageFailure != null) {
      return Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: <Widget>[
              Icon(
                Icons.error_outline,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(ErrorView.messageForFailure(_villageFailure!)),
              ),
              TextButton(
                onPressed: () => unawaited(_resolveVillageId(_trimmedQuery)),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    final resolved = _villageResolution;
    if (resolved == null) {
      return const SizedBox.shrink();
    }

    final route = routeForVillageResolution(resolved);
    return Card(
      key: const Key('villageIdResolvedCard'),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(Icons.link, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    resolved.title ?? resolved.resourceId,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                LookupBadge(label: resolved.resourceType),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Village ID: ${resolved.villageId} · Module: ${resolved.module}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            if (route != null)
              FilledButton.icon(
                key: const Key('villageIdOpenButton'),
                onPressed: () => navigateToLookupRoute(context, route),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('Open'),
              )
            else
              Text(
                'No direct mobile screen registered for "${resolved.resourceType}"',
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSuggestionsList(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Card(
        margin: EdgeInsets.zero,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final suggestion in _suggestions)
              ListTile(
                dense: true,
                leading: const Icon(Icons.search, size: 18),
                title: Text(suggestion.text),
                trailing: LookupBadge(label: suggestion.type),
                onTap: () {
                  _suggestTimer?.cancel();
                  _searchController.text = suggestion.text;
                  setState(() {
                    _suggestions = const <ElderSearchSuggestion>[];
                  });
                  unawaited(_performSearch(suggestion.text));
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryChips() {
    final chips = <Widget>[
      for (final category in LookupCategory.values)
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: FilterChip(
            label: Text(category.label),
            selected: _category == category,
            onSelected: (_) => _selectCategory(category),
          ),
        ),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(children: chips),
    );
  }

  Widget _scrollableError(Failure failure, VoidCallback onRetry) {
    return Center(
      child: SingleChildScrollView(
        child: ErrorView(failure: failure, onRetry: onRetry),
      ),
    );
  }

  Widget _buildActiveCategoryBody(
    BuildContext context, {
    required bool isTabletPane,
  }) {
    return switch (_category) {
      LookupCategory.search => _buildSearchBody(context, isTabletPane),
      LookupCategory.entities => _buildEntitiesBody(context, isTabletPane),
      LookupCategory.services => _buildServicesBody(context, isTabletPane),
      LookupCategory.vulnerabilities => _buildVulnerabilitiesBody(
        context,
        isTabletPane,
      ),
      LookupCategory.runbooks => _buildRunbooksBody(context, isTabletPane),
      LookupCategory.diagrams => _buildDiagramsBody(context, isTabletPane),
      LookupCategory.flowsAndStreams => _buildFlowsAndStreamsBody(
        context,
        isTabletPane,
      ),
      LookupCategory.codeRuns => _buildCodeRunsBody(context, isTabletPane),
    };
  }

  Widget _buildSearchBody(BuildContext context, bool isTabletPane) {
    if (_isLoadingSearch) {
      return const LoadingView();
    }
    if (_searchFailure != null) {
      return _scrollableError(
        _searchFailure!,
        () => unawaited(_onSearchSubmitted()),
      );
    }

    final results = _searchResults;
    if (results == null) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: EmptyView(
          message:
              'Search entities, organizations, and issues, or paste a Village ID',
        ),
      );
    }

    if (results.totalCount == 0 &&
        results.entities.isEmpty &&
        results.organizations.isEmpty &&
        results.issues.isEmpty) {
      return EmptyView(message: 'No results found for "${results.query}"');
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        Text(
          '${results.totalCount} results for "${results.query}"',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(height: 12),
        if (results.entities.isNotEmpty) ...<Widget>[
          _SectionHeading(title: 'Entities (${results.entitiesCount})'),
          for (final entity in results.entities)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const Icon(Icons.dns_outlined),
                title: Text(entity.name),
                subtitle: Text(
                  '${entity.entityType}'
                  '${entity.subType != null ? ' · ${entity.subType}' : ''}'
                  '${entity.region != null ? ' · ${entity.region}' : ''}',
                ),
                trailing: entity.status != null
                    ? LookupBadge(label: entity.status!)
                    : const Icon(Icons.chevron_right),
                onTap: () => _openLookupResource(
                  _SelectedEntityResource(id: entity.id, name: entity.name),
                  isTabletPane: isTabletPane,
                ),
              ),
            ),
          const SizedBox(height: 8),
        ],
        if (results.organizations.isNotEmpty) ...<Widget>[
          _SectionHeading(
            title: 'Organizations (${results.organizationsCount})',
          ),
          for (final org in results.organizations)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const Icon(Icons.corporate_fare_outlined),
                title: Text(org.displayName ?? org.name),
                subtitle: Text(
                  '${org.organizationType ?? 'organization'}'
                  '${org.region != null ? ' · ${org.region}' : ''}',
                ),
                trailing: LookupBadge(
                  label: org.isActive ? 'active' : 'inactive',
                ),
                onTap: () => _showOrganizationSheet(context, org),
              ),
            ),
          const SizedBox(height: 8),
        ],
        if (results.issues.isNotEmpty) ...<Widget>[
          _SectionHeading(title: 'Issues (${results.issuesCount})'),
          for (final issue in results.issues)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Icon(
                  issue.isIncident
                      ? Icons.warning_amber_outlined
                      : Icons.bug_report_outlined,
                ),
                title: Text('#${issue.id} ${issue.title}'),
                subtitle: Text('${issue.issueType} · ${issue.status}'),
                trailing: SeverityBadge(severity: issue.priority),
                onTap: () =>
                    navigateToLookupRoute(context, '/tickets/${issue.id}'),
              ),
            ),
        ],
      ],
    );
  }

  Future<void> _showOrganizationSheet(
    BuildContext context,
    ElderOrganization org,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      builder: (BuildContext sheetContext) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                org.displayName ?? org.name,
                style: Theme.of(sheetContext).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              if (org.description != null) ...<Widget>[
                Text(org.description!),
                const SizedBox(height: 12),
              ],
              if (org.cloudProvider != null)
                LookupKeyValueRow(label: 'Provider', value: org.cloudProvider!),
              if (org.region != null)
                LookupKeyValueRow(label: 'Region', value: org.region!),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  AskElderAiButton(
                    question:
                        'Summarize organization "${org.displayName ?? org.name}" '
                        '(ID ${org.id}) health and open issues.',
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      _selectCategory(LookupCategory.entities);
                    },
                    icon: const Icon(Icons.dns_outlined),
                    label: const Text('Browse Entities'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildEntitiesBody(BuildContext context, bool isTabletPane) {
    if (_isLoadingEntities && _entitiesSnapshot == null) {
      return const LoadingView();
    }
    if (_entitiesFailure != null && _entitiesSnapshot == null) {
      return _scrollableError(
        _entitiesFailure!,
        () => unawaited(_loadCategory(LookupCategory.entities)),
      );
    }
    final snapshot = _entitiesSnapshot;
    if (snapshot == null || snapshot.data.items.isEmpty) {
      return const EmptyView(message: 'No entities found');
    }

    final clock = ref.watch(clockProvider);
    final items = snapshot.data.items;
    return RefreshIndicator(
      onRefresh: () => _loadCategory(LookupCategory.entities),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          if (_entitiesFailure != null)
            InlineRefreshFailureBanner(failure: _entitiesFailure!),
          if (snapshot.fromCache)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: StaleDataChip(
                  fetchedAt: snapshot.fetchedAt,
                  clock: clock,
                ),
              ),
            ),
          for (final entity in items)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const Icon(Icons.dns_outlined),
                title: Text(entity.name),
                subtitle: Text(
                  '${entity.entityType}'
                  '${entity.subType != null ? ' · ${entity.subType}' : ''}'
                  '${entity.region != null ? ' · ${entity.region}' : ''}',
                ),
                trailing: entity.status != null
                    ? LookupBadge(label: entity.status!)
                    : const Icon(Icons.chevron_right),
                onTap: () => _openLookupResource(
                  _SelectedEntityResource(id: entity.id, name: entity.name),
                  isTabletPane: isTabletPane,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildServicesBody(BuildContext context, bool isTabletPane) {
    if (_isLoadingServices && _servicesSnapshot == null) {
      return const LoadingView();
    }
    if (_servicesFailure != null && _servicesSnapshot == null) {
      return _scrollableError(
        _servicesFailure!,
        () => unawaited(_loadCategory(LookupCategory.services)),
      );
    }
    final snapshot = _servicesSnapshot;
    if (snapshot == null || snapshot.data.items.isEmpty) {
      return const EmptyView(message: 'No services found');
    }

    final clock = ref.watch(clockProvider);
    final items = snapshot.data.items;
    return RefreshIndicator(
      onRefresh: () => _loadCategory(LookupCategory.services),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          if (_servicesFailure != null)
            InlineRefreshFailureBanner(failure: _servicesFailure!),
          if (snapshot.fromCache)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: StaleDataChip(
                  fetchedAt: snapshot.fetchedAt,
                  clock: clock,
                ),
              ),
            ),
          for (final service in items)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const Icon(Icons.hub_outlined),
                title: Text(service.name),
                subtitle: Text(
                  <String>[
                    if (service.cluster != null) service.cluster!,
                    if (service.namespace != null) service.namespace!,
                    if (service.protocol != null) service.protocol!,
                  ].join(' · '),
                ),
                trailing: service.status != null
                    ? LookupBadge(label: service.status!)
                    : const Icon(Icons.chevron_right),
                onTap: () => _openLookupResource(
                  _SelectedServiceResource(id: service.id, name: service.name),
                  isTabletPane: isTabletPane,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildVulnerabilitiesBody(BuildContext context, bool isTabletPane) {
    final severityFilters = <String?>[
      null,
      'critical',
      'high',
      'medium',
      'low',
    ];
    final headerFilterBar = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: <Widget>[
          for (final sev in severityFilters)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(sev == null ? 'All Severities' : sev.toUpperCase()),
                selected: _vulnSeverityFilter == sev,
                onSelected: (_) {
                  setState(() {
                    _vulnSeverityFilter = sev;
                  });
                  unawaited(_loadCategory(LookupCategory.vulnerabilities));
                },
              ),
            ),
        ],
      ),
    );

    if (_isLoadingVulns && _vulnsSnapshot == null) {
      return Column(
        children: <Widget>[
          headerFilterBar,
          const Expanded(child: LoadingView()),
        ],
      );
    }
    if (_vulnsFailure != null && _vulnsSnapshot == null) {
      return Column(
        children: <Widget>[
          headerFilterBar,
          Expanded(
            child: _scrollableError(
              _vulnsFailure!,
              () => unawaited(_loadCategory(LookupCategory.vulnerabilities)),
            ),
          ),
        ],
      );
    }

    final snapshot = _vulnsSnapshot;
    if (snapshot == null || snapshot.data.items.isEmpty) {
      return Column(
        children: <Widget>[
          headerFilterBar,
          const Expanded(child: EmptyView(message: 'No vulnerabilities found')),
        ],
      );
    }

    final clock = ref.watch(clockProvider);
    final items = snapshot.data.items;
    return Column(
      children: <Widget>[
        headerFilterBar,
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _loadCategory(LookupCategory.vulnerabilities),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                if (_vulnsFailure != null)
                  InlineRefreshFailureBanner(failure: _vulnsFailure!),
                if (snapshot.fromCache)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: StaleDataChip(
                        fetchedAt: snapshot.fetchedAt,
                        clock: clock,
                      ),
                    ),
                  ),
                for (final vuln in items)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: const Icon(Icons.security_outlined),
                      title: Text(
                        vuln.title != null && vuln.title!.isNotEmpty
                            ? '${vuln.cveId} — ${vuln.title}'
                            : vuln.cveId,
                      ),
                      subtitle: Text(
                        <String>[
                          if (vuln.cvssScore != null)
                            'CVSS ${vuln.cvssScore!.toStringAsFixed(1)}',
                          if (vuln.ownerEntityName != null)
                            vuln.ownerEntityName!,
                          if (vuln.remediationIssueId != null)
                            'Issue #${vuln.remediationIssueId}',
                        ].join(' · '),
                      ),
                      trailing: SeverityBadge(severity: vuln.severity),
                      onTap: () => _openLookupResource(
                        _SelectedVulnerabilityResource(
                          id: vuln.id,
                          cveId: vuln.cveId,
                        ),
                        isTabletPane: isTabletPane,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRunbooksBody(BuildContext context, bool isTabletPane) {
    final toggleBar = Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: <Widget>[
          ChoiceChip(
            label: const Text('Documents'),
            selected: _runbookSubTab == _RunbookSubTab.documents,
            onSelected: (_) {
              if (_runbookSubTab == _RunbookSubTab.documents) return;
              setState(() => _runbookSubTab = _RunbookSubTab.documents);
              unawaited(_loadCategory(LookupCategory.runbooks));
            },
          ),
          const SizedBox(width: 8),
          ChoiceChip(
            label: const Text('Pages'),
            selected: _runbookSubTab == _RunbookSubTab.pages,
            onSelected: (_) {
              if (_runbookSubTab == _RunbookSubTab.pages) return;
              setState(() => _runbookSubTab = _RunbookSubTab.pages);
              unawaited(_loadCategory(LookupCategory.runbooks));
            },
          ),
        ],
      ),
    );

    if (_runbookSubTab == _RunbookSubTab.documents) {
      if (_isLoadingDocs && _docsPage == null) {
        return Column(
          children: <Widget>[
            toggleBar,
            const Expanded(child: LoadingView()),
          ],
        );
      }
      if (_docsFailure != null && _docsPage == null) {
        return Column(
          children: <Widget>[
            toggleBar,
            Expanded(
              child: _scrollableError(
                _docsFailure!,
                () => unawaited(_loadCategory(LookupCategory.runbooks)),
              ),
            ),
          ],
        );
      }
      final docs = _docsPage?.items ?? const <ElderDocument>[];
      return Column(
        children: <Widget>[
          toggleBar,
          Expanded(
            child: docs.isEmpty
                ? const EmptyView(message: 'No documents found')
                : RefreshIndicator(
                    onRefresh: () => _loadCategory(LookupCategory.runbooks),
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(16),
                      children: <Widget>[
                        for (final doc in docs)
                          Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              leading: const Icon(Icons.menu_book_outlined),
                              title: Text(doc.title),
                              subtitle: Text(
                                '${doc.category ?? 'document'} · ${doc.slug}',
                              ),
                              trailing: LookupBadge(label: doc.status),
                              onTap: () => _openLookupResource(
                                _SelectedDocumentResource(
                                  slug: doc.slug,
                                  docTitle: doc.title,
                                  isPage: false,
                                ),
                                isTabletPane: isTabletPane,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        ],
      );
    }

    if (_isLoadingPages && _pagesPage == null) {
      return Column(
        children: <Widget>[
          toggleBar,
          const Expanded(child: LoadingView()),
        ],
      );
    }
    if (_pagesFailure != null && _pagesPage == null) {
      return Column(
        children: <Widget>[
          toggleBar,
          Expanded(
            child: _scrollableError(
              _pagesFailure!,
              () => unawaited(_loadCategory(LookupCategory.runbooks)),
            ),
          ),
        ],
      );
    }

    final rawPages = _pagesPage?.items ?? const <ElderPage>[];
    final qLower = _trimmedQuery.toLowerCase();
    final pages = qLower.isEmpty || isVillageId(_trimmedQuery)
        ? rawPages
        : rawPages
              .where(
                (ElderPage p) =>
                    p.title.toLowerCase().contains(qLower) ||
                    p.slug.toLowerCase().contains(qLower),
              )
              .toList(growable: false);

    return Column(
      children: <Widget>[
        toggleBar,
        Expanded(
          child: pages.isEmpty
              ? const EmptyView(message: 'No pages found')
              : RefreshIndicator(
                  onRefresh: () => _loadCategory(LookupCategory.runbooks),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    children: <Widget>[
                      for (final page in pages)
                        Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            leading: const Icon(Icons.article_outlined),
                            title: Text(page.title),
                            subtitle: Text('${page.visibility} · ${page.slug}'),
                            trailing: LookupBadge(label: page.status),
                            onTap: () => _openLookupResource(
                              _SelectedDocumentResource(
                                slug: page.slug,
                                docTitle: page.title,
                                isPage: true,
                              ),
                              isTabletPane: isTabletPane,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildDiagramsBody(BuildContext context, bool isTabletPane) {
    if (_isLoadingDiagrams && _diagramsPage == null) {
      return const LoadingView();
    }
    if (_diagramsFailure != null && _diagramsPage == null) {
      return _scrollableError(
        _diagramsFailure!,
        () => unawaited(_loadCategory(LookupCategory.diagrams)),
      );
    }
    final diagrams = _diagramsPage?.items ?? const <ElderDiagramSummary>[];
    if (diagrams.isEmpty) {
      return const EmptyView(message: 'No diagrams found');
    }

    return RefreshIndicator(
      onRefresh: () => _loadCategory(LookupCategory.diagrams),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          for (final diagram in diagrams)
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _openLookupResource(
                  _SelectedDiagramResource(
                    id: diagram.id,
                    diagramTitle: diagram.title,
                    preview: diagram.preview,
                  ),
                  isTabletPane: isTabletPane,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const Icon(Icons.schema_outlined),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              diagram.title,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          LookupBadge(label: diagram.status),
                        ],
                      ),
                      if (diagram.description != null &&
                          diagram.description!.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 6),
                        Text(diagram.description!),
                      ],
                      const SizedBox(height: 8),
                      if (diagram.preview != null) ...<Widget>[
                        Text(
                          '${diagram.preview!.shapes.length} shapes · '
                          '${diagram.preview!.connectors.length} connectors',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (diagram.preview!.shapes.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 8),
                          SizedBox(
                            height: 110,
                            width: double.infinity,
                            child: IgnorePointer(
                              child: StaticDiagramCanvas(
                                preview: diagram.preview!,
                              ),
                            ),
                          ),
                        ],
                      ] else
                        Text(
                          'No vector preview available',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFlowsAndStreamsBody(BuildContext context, bool isTabletPane) {
    final loadingBoth =
        _isLoadingFlows &&
        _isLoadingStreams &&
        _flowsPage == null &&
        _streamsPage == null;
    if (loadingBoth) {
      return const LoadingView();
    }
    if (_flowsFailure != null &&
        _streamsFailure != null &&
        _flowsPage == null &&
        _streamsPage == null) {
      return _scrollableError(
        _flowsFailure!,
        () => unawaited(_loadCategory(LookupCategory.flowsAndStreams)),
      );
    }

    final flows = _flowsPage?.items ?? const <ElderFlowSummary>[];
    final streams = _streamsPage?.items ?? const <ElderStreamSummary>[];

    return RefreshIndicator(
      onRefresh: () => _loadCategory(LookupCategory.flowsAndStreams),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          const _SectionHeading(title: 'CI/CD Flows'),
          if (_flowsFailure != null)
            _InlineSectionError(
              failure: _flowsFailure!,
              onRetry: () => unawaited(
                _loadFlows(
                  _trimmedQuery.isEmpty || isVillageId(_trimmedQuery)
                      ? null
                      : _trimmedQuery,
                ),
              ),
            )
          else if (_isLoadingFlows && _flowsPage == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (flows.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text('No CI/CD flows found'),
            )
          else
            for (final flow in flows)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: const Icon(Icons.account_tree_outlined),
                  title: Text(flow.name),
                  subtitle: Text(
                    '${flow.repositoryName} · ${flow.defaultBranch}',
                  ),
                  trailing: LookupBadge(label: flow.status),
                  onTap: () => _openLookupResource(
                    _SelectedFlowResource(id: flow.id, flowName: flow.name),
                    isTabletPane: isTabletPane,
                  ),
                ),
              ),
          const SizedBox(height: 12),
          const _SectionHeading(title: 'Automation Streams'),
          if (_streamsFailure != null)
            _InlineSectionError(
              failure: _streamsFailure!,
              onRetry: () => unawaited(
                _loadStreams(
                  _trimmedQuery.isEmpty || isVillageId(_trimmedQuery)
                      ? null
                      : _trimmedQuery,
                ),
              ),
            )
          else if (_isLoadingStreams && _streamsPage == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (streams.isEmpty)
            const Text('No automation streams found')
          else
            for (final stream in streams)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: const Icon(Icons.bolt_outlined),
                  title: Text(stream.name),
                  subtitle: Text(
                    '${stream.triggerType ?? 'manual'} · '
                    '${stream.executionCount} runs',
                  ),
                  trailing: LookupBadge(label: stream.status),
                  onTap: () => _openLookupResource(
                    _SelectedStreamResource(
                      id: stream.id,
                      streamName: stream.name,
                    ),
                    isTabletPane: isTabletPane,
                  ),
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildCodeRunsBody(BuildContext context, bool isTabletPane) {
    if (_isLoadingRuns && _runsPage == null) {
      return const LoadingView();
    }
    if (_runsFailure != null && _runsPage == null) {
      return _scrollableError(
        _runsFailure!,
        () => unawaited(_loadCategory(LookupCategory.codeRuns)),
      );
    }
    final runs = _runsPage?.items ?? const <ElderRunFunction>[];
    if (runs.isEmpty) {
      return const EmptyView(message: 'No CodeRun functions found');
    }

    return RefreshIndicator(
      onRefresh: () => _loadCategory(LookupCategory.codeRuns),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          for (final fn in runs)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const Icon(Icons.code),
                title: Text(fn.name),
                subtitle: Text(
                  '${fn.runtime} · ${fn.timeoutSeconds}s · ${fn.memoryMb} MB'
                  '${fn.scheduleCron != null ? ' · ${fn.scheduleCron}' : ''}',
                ),
                trailing: LookupBadge(
                  label: fn.isEnabled ? 'enabled' : 'disabled',
                ),
                onTap: () => _openLookupResource(
                  _SelectedCodeRunResource(id: fn.id, fnName: fn.name),
                  isTabletPane: isTabletPane,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTabletDetailPane(BuildContext context) {
    final selected = _tabletSelected;
    if (selected == null) {
      return const EmptyView(
        message: 'Select a resource from the list to inspect details',
      );
    }

    final Widget detailBody = switch (selected) {
      _SelectedEntityResource(:final id) => EntityDetailBody(entityId: id),
      _SelectedServiceResource(:final id) => ServiceDetailBody(serviceId: id),
      _SelectedVulnerabilityResource(:final id) => VulnerabilityDetailBody(
        vulnerabilityId: id,
      ),
      _SelectedDocumentResource(:final slug, :final isPage) =>
        DocumentDetailBody(slug: slug, isPage: isPage),
      _SelectedDiagramResource(:final id, :final preview) => StaticDiagramBody(
        diagramId: id,
        initialPreview: preview,
      ),
      _SelectedFlowResource(:final id) => StaticFlowBody(flowId: id),
      _SelectedStreamResource(:final id) => StaticStreamBody(streamId: id),
      _SelectedCodeRunResource(:final id) => CodeRunDetailBody(functionId: id),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Material(
          elevation: 0,
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    selected.title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => navigateToLookupRoute(
                    context,
                    selected.route,
                    extra: selected.extra,
                  ),
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: const Text('Open Full View'),
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(child: detailBody),
      ],
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: Theme.of(
          context,
        ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _InlineSectionError extends StatelessWidget {
  const _InlineSectionError({required this.failure, required this.onRetry});

  final Failure failure;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: <Widget>[
            Icon(
              Icons.error_outline,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(ErrorView.messageForFailure(failure))),
            TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}
