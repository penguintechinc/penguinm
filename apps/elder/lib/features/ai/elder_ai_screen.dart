import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:penguin_ai/penguin_ai.dart';
import 'package:penguin_core/api.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/offline.dart';
import 'package:penguin_core/ui.dart';

import '../../core/elder_providers.dart';
import '../../core/elder_repositories.dart' show CachedSnapshot;
import '../../core/models/lookup_models.dart';
import 'citation_router.dart';

const String _aiResourcesCacheCollection = 'elder_ai_resources';
const String _unfilteredCacheKey = 'ai_resources';

const List<({String value, String label})> _resourceTypeFilters =
    <({String value, String label})>[
      (value: 'llm', label: 'LLM'),
      (value: 'ai_gateway', label: 'AI Gateway'),
      (value: 'mcp_server', label: 'MCP Server'),
      (value: 'code_mode_server', label: 'Code Mode'),
      (value: 'utcp_server', label: 'UTCP Server'),
    ];

enum _ElderAiTab { research, inventory }

/// Elder's combined AI workspace featuring a top [SegmentedButton] to switch
/// between **AI Research** (`AiCopilotView`) and **AI Inventory**
/// (`GET /api/v1/ai/resources` with offline SQLite fallback).
class ElderAiScreen extends ConsumerStatefulWidget {
  /// Creates an [ElderAiScreen], optionally pre-filling/running [initialQuery]
  /// in AI Research or opening [initialTab] (`'research'` or `'inventory'`).
  const ElderAiScreen({super.key, this.initialQuery, this.initialTab});

  /// Optional search prompt pre-populated into the AI Research composer.
  final String? initialQuery;

  /// Optional initial tab key (`'inventory'` opens AI Inventory directly).
  final String? initialTab;

  @override
  ConsumerState<ElderAiScreen> createState() => _ElderAiScreenState();
}

class _ElderAiScreenState extends ConsumerState<ElderAiScreen> {
  late _ElderAiTab _activeTab;
  late bool _researchMounted;
  late bool _inventoryMounted;

  @override
  void initState() {
    super.initState();
    _activeTab = _resolveTab(widget.initialTab);
    _researchMounted = _activeTab == _ElderAiTab.research;
    _inventoryMounted = _activeTab == _ElderAiTab.inventory;
  }

  @override
  void didUpdateWidget(covariant ElderAiScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTab != oldWidget.initialTab) {
      final target = _resolveTab(widget.initialTab);
      _selectTab(target);
      return;
    }
    final nextQuery = widget.initialQuery?.trim();
    if (widget.initialQuery != oldWidget.initialQuery &&
        nextQuery != null &&
        nextQuery.isNotEmpty &&
        _resolveTab(widget.initialTab) == _ElderAiTab.research) {
      _selectTab(_ElderAiTab.research);
    }
  }

  _ElderAiTab _resolveTab(String? rawTab) {
    return rawTab?.trim().toLowerCase() == 'inventory'
        ? _ElderAiTab.inventory
        : _ElderAiTab.research;
  }

  void _selectTab(_ElderAiTab nextTab) {
    if (_activeTab == nextTab &&
        ((nextTab == _ElderAiTab.research && _researchMounted) ||
            (nextTab == _ElderAiTab.inventory && _inventoryMounted))) {
      return;
    }
    setState(() {
      _activeTab = nextTab;
      if (nextTab == _ElderAiTab.research) {
        _researchMounted = true;
      } else {
        _inventoryMounted = true;
      }
    });
  }

  void _handleCitationTap(BuildContext context, AiCitation citation) {
    final route = routeForAiCitation(citation);
    if (route == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            'Unsupported citation type "${citation.resourceType}" '
            'for ${citation.name}.',
          ),
        ),
      );
      return;
    }
    if (route == '/ai?tab=inventory') {
      _selectTab(_ElderAiTab.inventory);
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      unawaited(router.push(route));
      return;
    }
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text('Navigation unavailable for $route.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Elder AI')),
      body: Column(
        children: <Widget>[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: colorScheme.outlineVariant),
              ),
            ),
            child: SegmentedButton<_ElderAiTab>(
              segments: const <ButtonSegment<_ElderAiTab>>[
                ButtonSegment<_ElderAiTab>(
                  value: _ElderAiTab.research,
                  label: Text('AI Research'),
                  icon: Icon(Icons.auto_awesome),
                ),
                ButtonSegment<_ElderAiTab>(
                  value: _ElderAiTab.inventory,
                  label: Text('AI Inventory'),
                  icon: Icon(Icons.inventory_2_outlined),
                ),
              ],
              selected: <_ElderAiTab>{_activeTab},
              onSelectionChanged: (selection) {
                if (selection.isNotEmpty) {
                  _selectTab(selection.first);
                }
              },
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: _activeTab == _ElderAiTab.research ? 0 : 1,
              children: <Widget>[
                if (_researchMounted)
                  AiCopilotView(
                    initialQuery: widget.initialQuery,
                    presets: elderOnCallPresets,
                    showAppBar: false,
                    onCitationTap: (citation) =>
                        _handleCitationTap(context, citation),
                  )
                else
                  const SizedBox.shrink(),
                if (_inventoryMounted)
                  const _AiInventoryTab()
                else
                  const SizedBox.shrink(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AiInventoryTab extends ConsumerStatefulWidget {
  const _AiInventoryTab();

  @override
  ConsumerState<_AiInventoryTab> createState() => _AiInventoryTabState();
}

class _AiInventoryTabState extends ConsumerState<_AiInventoryTab> {
  final TextEditingController _searchController = TextEditingController();

  List<ElderAiResource> _items = const <ElderAiResource>[];
  String? _selectedResourceType;
  int _page = 1;
  int _totalPages = 1;
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _fromCache = false;
  DateTime? _cachedAt;
  Failure? _failure;
  int _requestGeneration = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_loadInventory());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadInventory({int page = 1, bool append = false}) async {
    final generation = ++_requestGeneration;
    final search = _searchController.text.trim();
    final resourceType = _selectedResourceType;

    setState(() {
      _failure = null;
      if (append) {
        _isLoadingMore = true;
      } else {
        _isLoading = true;
      }
    });

    final result = await ref
        .read(elderLookupRepositoryProvider)
        .fetchAiResources(
          search: search.isEmpty ? null : search,
          resourceType: resourceType,
          page: page,
          perPage: 50,
        );
    if (!mounted || generation != _requestGeneration) {
      return;
    }

    switch (result) {
      case Ok(:final value):
        final mergedItems = append
            ? List<ElderAiResource>.unmodifiable(<ElderAiResource>[
                ..._items,
                ...value.items,
              ])
            : List<ElderAiResource>.unmodifiable(value.items);
        final mergedPage = PagedResult<ElderAiResource>(
          items: mergedItems,
          total: value.total,
          page: value.page,
          perPage: value.perPage,
          pages: value.pages,
        );
        await _persistCacheSnapshot(
          search: search,
          resourceType: resourceType,
          snapshot: mergedPage,
        );
        if (!mounted || generation != _requestGeneration) {
          return;
        }
        setState(() {
          _items = mergedItems;
          _page = value.page;
          _totalPages = value.pages;
          _fromCache = false;
          _cachedAt = null;
          _failure = null;
          _isLoading = false;
          _isLoadingMore = false;
        });
      case Err(:final failure):
        if (!append && failure is NetworkFailure) {
          final cached = await _readCachedSnapshot(
            search: search,
            resourceType: resourceType,
          );
          if (!mounted || generation != _requestGeneration) {
            return;
          }
          if (cached != null) {
            setState(() {
              _items = cached.data.items;
              _page = cached.data.page;
              _totalPages = cached.data.pages;
              _fromCache = true;
              _cachedAt = cached.fetchedAt;
              _failure = null;
              _isLoading = false;
              _isLoadingMore = false;
            });
            return;
          }
        }
        if (append) {
          setState(() {
            _isLoadingMore = false;
          });
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(content: Text(ErrorView.messageForFailure(failure))),
          );
          return;
        }
        setState(() {
          _items = const <ElderAiResource>[];
          _fromCache = false;
          _cachedAt = null;
          _failure = failure;
          _isLoading = false;
          _isLoadingMore = false;
        });
    }
  }

  Future<void> _persistCacheSnapshot({
    required String search,
    required String? resourceType,
    required PagedResult<ElderAiResource> snapshot,
  }) async {
    final store = ref.read(offlineStoreProvider);
    final now = ref.read(clockProvider).now().toUtc();
    final key = _cacheKey(search: search, resourceType: resourceType);
    await store.put(
      _aiResourcesCacheCollection,
      key,
      _serializePagedResources(snapshot),
      fetchedAt: now,
    );
  }

  Future<CachedSnapshot<PagedResult<ElderAiResource>>?> _readCachedSnapshot({
    required String search,
    required String? resourceType,
  }) async {
    final store = ref.read(offlineStoreProvider);
    final exactKey = _cacheKey(search: search, resourceType: resourceType);
    final exactEntry = await store.get(_aiResourcesCacheCollection, exactKey);
    if (exactEntry != null) {
      final parsed = _parseCachedPage(exactEntry.data);
      if (parsed != null) {
        return CachedSnapshot<PagedResult<ElderAiResource>>(
          data: parsed,
          fetchedAt: exactEntry.fetchedAt.toUtc(),
          fromCache: true,
        );
      }
    }

    if (search.isEmpty && resourceType == null) {
      return null;
    }

    final fallbackEntry = await store.get(
      _aiResourcesCacheCollection,
      _unfilteredCacheKey,
    );
    if (fallbackEntry == null) {
      return null;
    }
    final unfiltered = _parseCachedPage(fallbackEntry.data);
    if (unfiltered == null) {
      return null;
    }
    final filtered = _filterResourcesLocally(
      unfiltered.items,
      search: search,
      resourceType: resourceType,
    );
    return CachedSnapshot<PagedResult<ElderAiResource>>(
      data: PagedResult<ElderAiResource>(
        items: filtered,
        total: filtered.length,
        page: 1,
        perPage: unfiltered.perPage,
        pages: 1,
      ),
      fetchedAt: fallbackEntry.fetchedAt.toUtc(),
      fromCache: true,
    );
  }

  PagedResult<ElderAiResource>? _parseCachedPage(Map<String, Object?> data) {
    try {
      return PagedResult<ElderAiResource>.fromJson(
        data,
        ElderAiResource.fromJson,
      );
    } on FormatException {
      return null;
    }
  }

  void _toggleResourceType(String? resourceType) {
    final nextType = _selectedResourceType == resourceType
        ? null
        : resourceType;
    setState(() {
      _selectedResourceType = nextType;
    });
    unawaited(_loadInventory());
  }

  void _clearSearch() {
    if (_searchController.text.isEmpty) {
      return;
    }
    _searchController.clear();
    setState(() {});
    unawaited(_loadInventory());
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        _buildFilterHeader(context),
        if (_fromCache && _cachedAt != null) _buildOfflineBanner(context),
        Expanded(child: _buildBody(context)),
      ],
    );
  }

  Widget _buildFilterHeader(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasSearchText = _searchController.text.isNotEmpty;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => unawaited(_loadInventory()),
                  decoration: InputDecoration(
                    hintText: 'Search AI resources...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: hasSearchText
                        ? IconButton(
                            tooltip: 'Clear search',
                            onPressed: _clearSearch,
                            icon: const Icon(Icons.clear),
                          )
                        : null,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Search AI inventory',
                onPressed: _isLoading
                    ? null
                    : () => unawaited(_loadInventory()),
                icon: const Icon(Icons.search),
              ),
              IconButton(
                tooltip: 'Refresh AI inventory',
                onPressed: _isLoading
                    ? null
                    : () => unawaited(_loadInventory()),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                FilterChip(
                  label: const Text('All'),
                  selected: _selectedResourceType == null,
                  onSelected: _isLoading
                      ? null
                      : (_) {
                          if (_selectedResourceType != null) {
                            _toggleResourceType(null);
                          }
                        },
                ),
                for (final filter in _resourceTypeFilters) ...<Widget>[
                  const SizedBox(width: 8),
                  FilterChip(
                    key: ValueKey<String>('ai-type-chip-${filter.value}'),
                    label: Text(filter.label),
                    selected: _selectedResourceType == filter.value,
                    onSelected: _isLoading
                        ? null
                        : (_) => _toggleResourceType(filter.value),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOfflineBanner(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final clock = ref.watch(clockProvider);

    return Material(
      color: colorScheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: <Widget>[
            Icon(
              Icons.cloud_off,
              size: 18,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Showing cached AI inventory',
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 8),
            StaleDataChip(fetchedAt: _cachedAt!, clock: clock),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_isLoading && _items.isEmpty) {
      return const LoadingView();
    }

    final failure = _failure;
    if (failure != null && _items.isEmpty) {
      return ErrorView(
        failure: failure,
        onRetry: () => unawaited(_loadInventory()),
      );
    }

    if (_items.isEmpty) {
      return const EmptyView(message: 'No AI resources match your filters.');
    }

    final hasMore = _page < _totalPages && !_fromCache;
    final itemCount = _items.length + (hasMore ? 1 : 0);

    return Column(
      children: <Widget>[
        if (_isLoading) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _loadInventory(),
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: itemCount,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                if (index >= _items.length) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: OutlinedButton(
                        onPressed: _isLoadingMore
                            ? null
                            : () => unawaited(
                                _loadInventory(page: _page + 1, append: true),
                              ),
                        child: _isLoadingMore
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Load more'),
                      ),
                    ),
                  );
                }
                return _AiResourceCard(resource: _items[index]);
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _AiResourceCard extends StatelessWidget {
  const _AiResourceCard({required this.resource});

  final ElderAiResource resource;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final description = resource.description?.trim();
    final modelName = resource.modelName?.trim();
    final provider = resource.provider?.trim();
    final agreementLevel = resource.agreementLevel?.trim();
    final budgetMonthly = resource.budgetMonthly;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Text(resource.name, style: textTheme.titleMedium),
                ),
                const SizedBox(width: 8),
                _StatusBadge(status: resource.status),
              ],
            ),
            if (description != null && description.isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                description,
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: <Widget>[
                _MetadataTag(
                  icon: Icons.category_outlined,
                  label: _formatResourceType(resource.resourceType),
                ),
                if (modelName != null && modelName.isNotEmpty)
                  _MetadataTag(
                    icon: Icons.memory_outlined,
                    label: 'Model: $modelName',
                  ),
                if (provider != null && provider.isNotEmpty)
                  _MetadataTag(
                    icon: Icons.cloud_outlined,
                    label: 'Provider: $provider',
                  ),
                if (agreementLevel != null && agreementLevel.isNotEmpty)
                  _MetadataTag(
                    icon: Icons.verified_user_outlined,
                    label: 'Agreement: $agreementLevel',
                  ),
                if (budgetMonthly != null && budgetMonthly.isFinite)
                  _MetadataTag(
                    icon: Icons.payments_outlined,
                    label: 'Budget: ${_formatMonthlyBudget(budgetMonthly)}',
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final style = _resolveStatusStyle(status, colorScheme);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: style.background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(style.icon, size: 14, color: style.foreground),
          const SizedBox(width: 4),
          Text(
            style.label,
            style: textTheme.labelSmall?.copyWith(
              color: style.foreground,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  ({String label, IconData icon, Color background, Color foreground})
  _resolveStatusStyle(String rawStatus, ColorScheme colorScheme) {
    return switch (rawStatus.trim().toLowerCase()) {
      'allowed' => (
        label: 'Allowed',
        icon: Icons.check_circle_outline,
        background: colorScheme.primaryContainer,
        foreground: colorScheme.onPrimaryContainer,
      ),
      'pending_review' => (
        label: 'Pending review',
        icon: Icons.hourglass_top,
        background: colorScheme.tertiaryContainer,
        foreground: colorScheme.onTertiaryContainer,
      ),
      'restricted' => (
        label: 'Restricted',
        icon: Icons.shield_outlined,
        background: colorScheme.secondaryContainer,
        foreground: colorScheme.onSecondaryContainer,
      ),
      'not_allowed' => (
        label: 'Not allowed',
        icon: Icons.block,
        background: colorScheme.errorContainer,
        foreground: colorScheme.onErrorContainer,
      ),
      _ => (
        label: rawStatus,
        icon: Icons.help_outline,
        background: colorScheme.surfaceContainerHighest,
        foreground: colorScheme.onSurfaceVariant,
      ),
    };
  }
}

class _MetadataTag extends StatelessWidget {
  const _MetadataTag({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 15, color: colorScheme.onSurfaceVariant),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            label,
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

String _formatResourceType(String rawType) {
  final normalized = rawType.trim().toLowerCase();
  for (final filter in _resourceTypeFilters) {
    if (filter.value == normalized) {
      return filter.label;
    }
  }
  return rawType;
}

String _formatMonthlyBudget(double budget) {
  final isWholeDollar = budget == budget.roundToDouble();
  final formatted = NumberFormat.currency(
    symbol: r'$',
    decimalDigits: isWholeDollar ? 0 : 2,
  ).format(budget);
  return '$formatted/mo';
}

String _cacheKey({required String search, required String? resourceType}) {
  final parts = <String>[
    if (search.isNotEmpty) 'search=${Uri.encodeQueryComponent(search)}',
    if (resourceType != null && resourceType.isNotEmpty)
      'resource_type=${Uri.encodeQueryComponent(resourceType)}',
  ];
  return parts.isEmpty
      ? _unfilteredCacheKey
      : '$_unfilteredCacheKey?${parts.join('&')}';
}

List<ElderAiResource> _filterResourcesLocally(
  List<ElderAiResource> items, {
  required String search,
  required String? resourceType,
}) {
  final needle = search.toLowerCase();
  return List<ElderAiResource>.unmodifiable(<ElderAiResource>[
    for (final item in items)
      if ((resourceType == null || item.resourceType == resourceType) &&
          (needle.isEmpty ||
              item.name.toLowerCase().contains(needle) ||
              (item.description?.toLowerCase().contains(needle) ?? false) ||
              (item.provider?.toLowerCase().contains(needle) ?? false) ||
              (item.modelName?.toLowerCase().contains(needle) ?? false)))
        item,
  ]);
}

Map<String, Object?> _serializePagedResources(
  PagedResult<ElderAiResource> page,
) {
  return <String, Object?>{
    'items': <Map<String, Object?>>[
      for (final item in page.items) _serializeAiResource(item),
    ],
    'total': page.total,
    'page': page.page,
    'per_page': page.perPage,
    'pages': page.pages,
  };
}

Map<String, Object?> _serializeAiResource(ElderAiResource resource) {
  return <String, Object?>{
    'id': resource.id,
    'tenant_id': resource.tenantId,
    'village_id': resource.villageId,
    'organization_id': resource.organizationId,
    'name': resource.name,
    'description': resource.description,
    'resource_type': resource.resourceType,
    'provider': resource.provider,
    'model_name': resource.modelName,
    'endpoint_url': resource.endpointUrl,
    'status': resource.status,
    'agreement_level': resource.agreementLevel,
    'plan_info': resource.planInfo,
    'budget_monthly': resource.budgetMonthly,
    'cost_per_10m_tokens': resource.costPer10mTokens,
    'seats': resource.seats,
    'parent_system_id': resource.parentSystemId,
    'owner_id': resource.ownerId,
    'notes': resource.notes,
    'tags': resource.tags,
    'metadata': resource.metadata,
    'is_active': resource.isActive,
    'created_at': resource.createdAt?.toUtc().toIso8601String(),
    'updated_at': resource.updatedAt?.toUtc().toIso8601String(),
  };
}
