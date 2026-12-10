import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/offline.dart';
import 'package:penguin_core/ui.dart';

import '../../core/elder_providers.dart';
import '../../core/elder_repositories.dart';
import '../../core/models/models.dart';
import 'widgets/lookup_widgets.dart';

/// Full-screen detail view for an infrastructure [ElderEntity].
///
/// Displays entity classification, cloud/region metadata, tags, custom
/// metadata, extracted dependencies, stale-cache badge, and "Ask Elder AI".
class EntityDetailScreen extends StatelessWidget {
  /// Creates an [EntityDetailScreen] for [entityId].
  const EntityDetailScreen({required this.entityId, super.key});

  /// Numeric identifier of the entity to fetch and inspect.
  final int entityId;

  @override
  Widget build(BuildContext context) {
    return LookupDetailScaffold(
      fallbackTitle: 'Entity #$entityId',
      bodyBuilder: (void Function(VoidCallback) registerRefresh) =>
          EntityDetailBody(entityId: entityId, onRefreshReady: registerRefresh),
    );
  }
}

/// Reusable detail body for an infrastructure [ElderEntity] used by both
/// [EntityDetailScreen] and tablet master-detail panes.
class EntityDetailBody extends ConsumerStatefulWidget {
  /// Creates an [EntityDetailBody] for [entityId].
  const EntityDetailBody({
    required this.entityId,
    this.onRefreshReady,
    super.key,
  });

  /// Numeric identifier of the entity to display.
  final int entityId;

  /// Optional callback receiving this widget's refresh trigger for app bars.
  final void Function(VoidCallback refresh)? onRefreshReady;

  @override
  ConsumerState<EntityDetailBody> createState() => _EntityDetailBodyState();
}

class _EntityDetailBodyState extends ConsumerState<EntityDetailBody> {
  bool _isLoading = true;
  CachedSnapshot<ElderEntity>? _snapshot;
  Failure? _failure;

  @override
  void initState() {
    super.initState();
    widget.onRefreshReady?.call(_load);
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant EntityDetailBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entityId != widget.entityId) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _failure = null;
    });
    final result = await ref
        .read(elderLookupRepositoryProvider)
        .fetchEntityDetail(widget.entityId);
    if (!mounted) return;
    switch (result) {
      case Ok(:final value):
        setState(() {
          _snapshot = value;
          _isLoading = false;
        });
      case Err(:final failure):
        setState(() {
          _failure = failure;
          _isLoading = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading && _snapshot == null) {
      return const LoadingView();
    }
    if (_failure != null && _snapshot == null) {
      return ErrorView(failure: _failure!, onRetry: _load);
    }
    final snapshot = _snapshot;
    if (snapshot == null) {
      return const EmptyView(message: 'Entity not found');
    }

    final entity = snapshot.data;
    final clock = ref.watch(clockProvider);
    final dependencies = _extractDependencies(entity);

    final headerCard = LookupSectionCard(
      title: entity.name,
      trailing: snapshot.fromCache
          ? StaleDataChip(fetchedAt: snapshot.fetchedAt, clock: clock)
          : null,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            LookupBadge(label: entity.entityType),
            if (entity.subType != null && entity.subType!.isNotEmpty)
              LookupBadge(label: entity.subType!),
            if (entity.status != null && entity.status!.isNotEmpty)
              LookupBadge(label: entity.status!),
            LookupBadge(label: entity.isManaged ? 'Managed' : 'Unmanaged'),
            if (entity.villageId != null && entity.villageId!.isNotEmpty)
              LookupBadge(label: entity.villageId!),
          ],
        ),
        const SizedBox(height: 12),
        AskElderAiButton(
          question:
              'Inspect entity ${entity.name} (ID ${entity.id}, type ${entity.entityType}'
              '${entity.region != null ? ', region ${entity.region}' : ''}). '
              'What is its current health, dependencies, and any open issues?',
        ),
      ],
    );

    final infraCard = LookupSectionCard(
      title: 'Infrastructure Details',
      children: <Widget>[
        LookupKeyValueRow(label: 'Entity ID', value: '${entity.id}'),
        LookupKeyValueRow(label: 'Type', value: entity.entityType),
        if (entity.subType != null)
          LookupKeyValueRow(label: 'Subtype', value: entity.subType!),
        if (entity.cloudProvider != null)
          LookupKeyValueRow(label: 'Provider', value: entity.cloudProvider!),
        if (entity.region != null)
          LookupKeyValueRow(label: 'Region', value: entity.region!),
        if (entity.externalId != null)
          LookupKeyValueRow(label: 'External ID', value: entity.externalId!),
        if (entity.parentId != null)
          LookupKeyValueRow(
            label: 'Parent Entity',
            value: 'Entity #${entity.parentId}',
            onTap: () => navigateToLookupRoute(
              context,
              '/lookup/entity/${entity.parentId}',
            ),
          ),
        if (entity.organizationId != null)
          LookupKeyValueRow(
            label: 'Organization ID',
            value: '${entity.organizationId}',
          ),
        if (formatLookupTimestamp(entity.lastSeenAt) case final ts?)
          LookupKeyValueRow(label: 'Last Seen', value: ts),
        if (formatLookupTimestamp(entity.updatedAt) case final ts?)
          LookupKeyValueRow(label: 'Updated', value: ts),
      ],
    );

    final tagsCard = LookupSectionCard(
      title: 'Tags & Labels',
      children: <Widget>[
        if (entity.tagLabels.isNotEmpty)
          for (final entry in entity.tagLabels.entries)
            LookupKeyValueRow(label: entry.key, value: entry.value)
        else if (entity.tags.isNotEmpty)
          LookupTagWrap(items: entity.tags)
        else
          const Text('No tags assigned'),
      ],
    );

    final dependenciesCard = LookupSectionCard(
      title: 'Dependencies',
      children: <Widget>[
        if (dependencies.isEmpty)
          const Text('No dependencies recorded')
        else
          for (final dep in dependencies)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: const Icon(Icons.account_tree_outlined, size: 20),
              title: Text(dep.label),
              subtitle: dep.subtitle == null ? null : Text(dep.subtitle!),
              trailing: dep.entityId == null
                  ? null
                  : const Icon(Icons.chevron_right),
              onTap: dep.entityId == null
                  ? null
                  : () => navigateToLookupRoute(
                      context,
                      '/lookup/entity/${dep.entityId}',
                    ),
            ),
      ],
    );

    final metadataEntries = _nonDependencyMetadata(entity.metadata);
    final metadataCard = LookupSectionCard(
      title: 'Metadata',
      children: <Widget>[
        if (metadataEntries.isEmpty)
          const Text('No metadata recorded')
        else
          for (final entry in metadataEntries)
            LookupKeyValueRow(
              label: entry.key,
              value: formatStructuredValue(entry.value),
            ),
      ],
    );

    return RefreshIndicator(
      onRefresh: _load,
      child: AdaptiveLayout(
        phone: (BuildContext context) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            if (_failure != null)
              InlineRefreshFailureBanner(failure: _failure!),
            headerCard,
            const SizedBox(height: 12),
            infraCard,
            const SizedBox(height: 12),
            dependenciesCard,
            const SizedBox(height: 12),
            tagsCard,
            const SizedBox(height: 12),
            metadataCard,
          ],
        ),
        tablet: (BuildContext context) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_failure != null)
                InlineRefreshFailureBanner(failure: _failure!),
              headerCard,
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      children: <Widget>[
                        infraCard,
                        const SizedBox(height: 12),
                        tagsCard,
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      children: <Widget>[
                        dependenciesCard,
                        const SizedBox(height: 12),
                        metadataCard,
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<_EntityDependencyEntry> _extractDependencies(ElderEntity entity) {
    final entries = <_EntityDependencyEntry>[];
    if (entity.parentId != null) {
      entries.add(
        _EntityDependencyEntry(
          label: 'Parent Entity #${entity.parentId}',
          subtitle: 'parent',
          entityId: entity.parentId,
        ),
      );
    }
    final metadata = entity.metadata;
    if (metadata == null) {
      return entries;
    }
    for (final key in const <String>[
      'dependencies',
      'depends_on',
      'upstream',
      'downstream',
    ]) {
      final raw = metadata[key];
      if (raw is! List<Object?>) continue;
      for (final item in raw) {
        if (item is String && item.trim().isNotEmpty) {
          entries.add(
            _EntityDependencyEntry(label: item.trim(), subtitle: key),
          );
        } else if (item is Map<Object?, Object?>) {
          final idRaw = item['entity_id'] ?? item['id'];
          final targetId = idRaw is int ? idRaw : int.tryParse('$idRaw');
          final label =
              (item['name'] ?? item['title'] ?? item['target'])?.toString() ??
              (targetId != null ? 'Entity #$targetId' : 'Dependency');
          final relation =
              (item['relationship'] ?? item['type'])?.toString() ?? key;
          entries.add(
            _EntityDependencyEntry(
              label: label,
              subtitle: relation,
              entityId: targetId,
            ),
          );
        }
      }
    }
    return entries;
  }

  List<MapEntry<String, Object?>> _nonDependencyMetadata(
    Map<String, Object?>? metadata,
  ) {
    if (metadata == null || metadata.isEmpty) {
      return const <MapEntry<String, Object?>>[];
    }
    const depKeys = <String>{
      'dependencies',
      'depends_on',
      'upstream',
      'downstream',
    };
    return metadata.entries
        .where((MapEntry<String, Object?> e) => !depKeys.contains(e.key))
        .toList(growable: false);
  }
}

class _EntityDependencyEntry {
  const _EntityDependencyEntry({
    required this.label,
    this.subtitle,
    this.entityId,
  });

  final String label;
  final String? subtitle;
  final int? entityId;
}

/// Full-screen detail view for an [ElderService], including runtime network
/// attributes and a live Who's On-Call Now card.
class ServiceDetailScreen extends StatelessWidget {
  /// Creates a [ServiceDetailScreen] for [serviceId].
  const ServiceDetailScreen({required this.serviceId, super.key});

  /// Numeric identifier of the service to inspect.
  final int serviceId;

  @override
  Widget build(BuildContext context) {
    return LookupDetailScaffold(
      fallbackTitle: 'Service #$serviceId',
      bodyBuilder: (void Function(VoidCallback) registerRefresh) =>
          ServiceDetailBody(
            serviceId: serviceId,
            onRefreshReady: registerRefresh,
          ),
    );
  }
}

/// Reusable detail body for an [ElderService] pairing runtime metadata with
/// live on-call responder rotations from `fetchCurrentForService`.
class ServiceDetailBody extends ConsumerStatefulWidget {
  /// Creates a [ServiceDetailBody] for [serviceId].
  const ServiceDetailBody({
    required this.serviceId,
    this.onRefreshReady,
    super.key,
  });

  /// Numeric identifier of the service to display.
  final int serviceId;

  /// Optional callback receiving this widget's refresh trigger.
  final void Function(VoidCallback refresh)? onRefreshReady;

  @override
  ConsumerState<ServiceDetailBody> createState() => _ServiceDetailBodyState();
}

class _ServiceDetailBodyState extends ConsumerState<ServiceDetailBody> {
  bool _isLoadingService = true;
  CachedSnapshot<ElderService>? _serviceSnapshot;
  Failure? _serviceFailure;

  bool _isLoadingOnCall = true;
  CachedSnapshot<List<OrgRotationCurrent>>? _onCallSnapshot;
  Failure? _onCallFailure;

  @override
  void initState() {
    super.initState();
    widget.onRefreshReady?.call(_loadAll);
    unawaited(_loadAll());
  }

  @override
  void didUpdateWidget(covariant ServiceDetailBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.serviceId != widget.serviceId) {
      unawaited(_loadAll());
    }
  }

  Future<void> _loadAll() async {
    await Future.wait<void>(<Future<void>>[_loadService(), _loadOnCall()]);
  }

  Future<void> _loadService() async {
    setState(() {
      _isLoadingService = true;
      _serviceFailure = null;
    });
    final result = await ref
        .read(elderLookupRepositoryProvider)
        .fetchServiceDetail(widget.serviceId);
    if (!mounted) return;
    switch (result) {
      case Ok(:final value):
        setState(() {
          _serviceSnapshot = value;
          _isLoadingService = false;
        });
      case Err(:final failure):
        setState(() {
          _serviceFailure = failure;
          _isLoadingService = false;
        });
    }
  }

  Future<void> _loadOnCall() async {
    setState(() {
      _isLoadingOnCall = true;
      _onCallFailure = null;
    });
    final result = await ref
        .read(elderOnCallRepositoryProvider)
        .fetchCurrentForService(widget.serviceId);
    if (!mounted) return;
    switch (result) {
      case Ok(:final value):
        setState(() {
          _onCallSnapshot = value;
          _isLoadingOnCall = false;
        });
      case Err(:final failure):
        setState(() {
          _onCallFailure = failure;
          _isLoadingOnCall = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingService && _serviceSnapshot == null) {
      return const LoadingView();
    }
    if (_serviceFailure != null && _serviceSnapshot == null) {
      return ErrorView(failure: _serviceFailure!, onRetry: _loadAll);
    }
    final serviceSnapshot = _serviceSnapshot;
    if (serviceSnapshot == null) {
      return const EmptyView(message: 'Service not found');
    }

    final service = serviceSnapshot.data;
    final clock = ref.watch(clockProvider);

    final headerCard = LookupSectionCard(
      title: service.name,
      trailing: serviceSnapshot.fromCache
          ? StaleDataChip(fetchedAt: serviceSnapshot.fetchedAt, clock: clock)
          : null,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            if (service.serviceType != null && service.serviceType!.isNotEmpty)
              LookupBadge(label: service.serviceType!),
            if (service.subType != null && service.subType!.isNotEmpty)
              LookupBadge(label: service.subType!),
            if (service.status != null && service.status!.isNotEmpty)
              LookupBadge(label: service.status!),
            if (service.villageId != null && service.villageId!.isNotEmpty)
              LookupBadge(label: service.villageId!),
          ],
        ),
        const SizedBox(height: 12),
        AskElderAiButton(
          question:
              'Summarize service ${service.name} (ID ${service.id}, '
              'cluster ${service.cluster ?? 'unknown'}, '
              'namespace ${service.namespace ?? 'unknown'}), including open '
              'incidents, vulnerabilities, and on-call responder.',
        ),
      ],
    );

    final networkCard = LookupSectionCard(
      title: 'Cluster & Endpoint',
      children: <Widget>[
        LookupKeyValueRow(label: 'Service ID', value: '${service.id}'),
        if (service.cluster != null)
          LookupKeyValueRow(label: 'Cluster', value: service.cluster!),
        if (service.namespace != null)
          LookupKeyValueRow(label: 'Namespace', value: service.namespace!),
        if (service.endpoint != null)
          LookupKeyValueRow(label: 'Endpoint', value: service.endpoint!),
        if (service.port != null)
          LookupKeyValueRow(label: 'Port', value: '${service.port}'),
        if (service.protocol != null)
          LookupKeyValueRow(label: 'Protocol', value: service.protocol!),
        if (service.externalId != null)
          LookupKeyValueRow(label: 'External ID', value: service.externalId!),
        if (formatLookupTimestamp(service.lastSeenAt) case final ts?)
          LookupKeyValueRow(label: 'Last Seen', value: ts),
      ],
    );

    final onCallCard = _buildOnCallCard(context, clock);

    final tagsAndMetaCard = LookupSectionCard(
      title: 'Tags & Metadata',
      children: <Widget>[
        if (service.tags.isNotEmpty) ...<Widget>[
          LookupTagWrap(items: service.tags),
          const SizedBox(height: 12),
        ],
        if (service.metadata != null && service.metadata!.isNotEmpty)
          for (final entry in service.metadata!.entries)
            LookupKeyValueRow(
              label: entry.key,
              value: formatStructuredValue(entry.value),
            )
        else if (service.tags.isEmpty)
          const Text('No tags or metadata recorded'),
      ],
    );

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: AdaptiveLayout(
        phone: (BuildContext context) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            if (_serviceFailure != null)
              InlineRefreshFailureBanner(failure: _serviceFailure!),
            headerCard,
            const SizedBox(height: 12),
            onCallCard,
            const SizedBox(height: 12),
            networkCard,
            const SizedBox(height: 12),
            tagsAndMetaCard,
          ],
        ),
        tablet: (BuildContext context) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_serviceFailure != null)
                InlineRefreshFailureBanner(failure: _serviceFailure!),
              headerCard,
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      children: <Widget>[
                        networkCard,
                        const SizedBox(height: 12),
                        tagsAndMetaCard,
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: onCallCard),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOnCallCard(BuildContext context, Clock clock) {
    final onCallSnapshot = _onCallSnapshot;
    return LookupSectionCard(
      title: "Who's On-Call Now",
      trailing: onCallSnapshot != null && onCallSnapshot.fromCache
          ? StaleDataChip(fetchedAt: onCallSnapshot.fetchedAt, clock: clock)
          : IconButton(
              tooltip: 'Refresh On-Call',
              onPressed: _isLoadingOnCall ? null : _loadOnCall,
              icon: const Icon(Icons.refresh, size: 20),
            ),
      children: <Widget>[
        if (_isLoadingOnCall && onCallSnapshot == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_onCallFailure != null && onCallSnapshot == null)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                ErrorView.messageForFailure(_onCallFailure!),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _loadOnCall,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry On-Call'),
              ),
            ],
          )
        else if (onCallSnapshot == null || onCallSnapshot.data.isEmpty)
          const Text('No active on-call rotations linked to this service')
        else
          Column(
            children: <Widget>[
              if (_onCallFailure != null)
                InlineRefreshFailureBanner(failure: _onCallFailure!),
              for (final rot in onCallSnapshot.data)
                _OnCallRotationTile(rotation: rot),
            ],
          ),
      ],
    );
  }
}

class _OnCallRotationTile extends StatelessWidget {
  const _OnCallRotationTile({required this.rotation});

  final OrgRotationCurrent rotation;

  @override
  Widget build(BuildContext context) {
    final current = rotation.currentOncall;
    final shiftStart = formatLookupTimestamp(current?.shiftStart);
    final shiftEnd = formatLookupTimestamp(current?.shiftEnd);

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.support_agent),
      title: Text(rotation.rotationName),
      subtitle: current == null
          ? const Text('No active shift scheduled')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  current.identityEmail != null
                      ? '${current.identityName} (${current.identityEmail})'
                      : current.identityName,
                ),
                if (shiftStart != null || shiftEnd != null)
                  Text(
                    'Shift: ${shiftStart ?? '?'} → ${shiftEnd ?? '?'}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                if (current.isOverride)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(
                      spacing: 6,
                      children: <Widget>[
                        const LookupBadge(label: 'Override'),
                        if (current.overrideReason != null)
                          Text(current.overrideReason!),
                      ],
                    ),
                  ),
              ],
            ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => navigateToLookupRoute(
        context,
        '/oncall/rotations/${rotation.rotationId}',
      ),
    );
  }
}

/// Full-screen detail view for an SBOM [ElderVulnerability], including CVSS
/// details, affected packages/entities, remediation issue link, and one-tap
/// remediation issue creation.
class VulnerabilityDetailScreen extends StatelessWidget {
  /// Creates a [VulnerabilityDetailScreen] for [vulnerabilityId].
  const VulnerabilityDetailScreen({required this.vulnerabilityId, super.key});

  /// Numeric identifier of the vulnerability to display.
  final int vulnerabilityId;

  @override
  Widget build(BuildContext context) {
    return LookupDetailScaffold(
      fallbackTitle: 'Vulnerability #$vulnerabilityId',
      bodyBuilder: (void Function(VoidCallback) registerRefresh) =>
          VulnerabilityDetailBody(
            vulnerabilityId: vulnerabilityId,
            onRefreshReady: registerRefresh,
          ),
    );
  }
}

/// Reusable detail body for [ElderVulnerability] used by
/// [VulnerabilityDetailScreen] and tablet master-detail panes.
class VulnerabilityDetailBody extends ConsumerStatefulWidget {
  /// Creates a [VulnerabilityDetailBody] for [vulnerabilityId].
  const VulnerabilityDetailBody({
    required this.vulnerabilityId,
    this.onRefreshReady,
    super.key,
  });

  /// Numeric identifier of the vulnerability to fetch.
  final int vulnerabilityId;

  /// Optional callback receiving this widget's refresh trigger.
  final void Function(VoidCallback refresh)? onRefreshReady;

  @override
  ConsumerState<VulnerabilityDetailBody> createState() =>
      _VulnerabilityDetailBodyState();
}

class _VulnerabilityDetailBodyState
    extends ConsumerState<VulnerabilityDetailBody> {
  bool _isLoading = true;
  CachedSnapshot<ElderVulnerability>? _snapshot;
  VulnerabilityIssueSummary? _createdIssue;
  Failure? _failure;

  bool _isCreatingIssue = false;
  Failure? _createIssueFailure;

  @override
  void initState() {
    super.initState();
    widget.onRefreshReady?.call(_load);
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant VulnerabilityDetailBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.vulnerabilityId != widget.vulnerabilityId) {
      _createdIssue = null;
      _createIssueFailure = null;
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _failure = null;
    });
    final result = await ref
        .read(elderLookupRepositoryProvider)
        .fetchVulnerabilityDetail(widget.vulnerabilityId);
    if (!mounted) return;
    switch (result) {
      case Ok(:final value):
        setState(() {
          _snapshot = value;
          _createdIssue = value.data.remediationIssue;
          _isLoading = false;
        });
      case Err(:final failure):
        setState(() {
          _failure = failure;
          _isLoading = false;
        });
    }
  }

  Future<void> _createRemediationIssue(ElderVulnerability vuln) async {
    if (_isCreatingIssue) return;
    setState(() {
      _isCreatingIssue = true;
      _createIssueFailure = null;
    });

    final result = await ref
        .read(elderLookupRepositoryProvider)
        .createVulnerabilityIssue(
          vuln.id,
          organizationId: vuln.ownerOrganizationId,
        );
    if (!mounted) return;

    switch (result) {
      case Ok(:final value):
        final currentSnapshot = _snapshot;
        setState(() {
          _isCreatingIssue = false;
          _createdIssue = value.issue;
          if (currentSnapshot != null) {
            _snapshot = CachedSnapshot<ElderVulnerability>(
              data: value.vulnerability,
              fetchedAt: currentSnapshot.fetchedAt,
              fromCache: currentSnapshot.fromCache,
            );
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Created remediation issue #${value.issue.id}: ${value.issue.title}',
            ),
            action: SnackBarAction(
              label: 'Open',
              onPressed: () =>
                  navigateToLookupRoute(context, '/tickets/${value.issue.id}'),
            ),
          ),
        );
      case Err(:final failure):
        setState(() {
          _isCreatingIssue = false;
          _createIssueFailure = failure;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading && _snapshot == null) {
      return const LoadingView();
    }
    if (_failure != null && _snapshot == null) {
      return ErrorView(failure: _failure!, onRetry: _load);
    }
    final snapshot = _snapshot;
    if (snapshot == null) {
      return const EmptyView(message: 'Vulnerability not found');
    }

    final vuln = snapshot.data;
    final clock = ref.watch(clockProvider);
    final linkedIssue = _createdIssue ?? vuln.remediationIssue;
    final linkedIssueId = linkedIssue?.id ?? vuln.remediationIssueId;

    final headerCard = LookupSectionCard(
      title: vuln.cveId,
      trailing: snapshot.fromCache
          ? StaleDataChip(fetchedAt: snapshot.fetchedAt, clock: clock)
          : null,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            SeverityBadge(severity: vuln.severity),
            if (vuln.cvssScore != null)
              LookupBadge(label: 'CVSS ${vuln.cvssScore!.toStringAsFixed(1)}'),
            if (vuln.adjustedRiskScore != null &&
                vuln.adjustedRiskScore!.isNotEmpty)
              LookupBadge(label: 'Risk: ${vuln.adjustedRiskScore!}'),
            if (vuln.source != null && vuln.source!.isNotEmpty)
              LookupBadge(label: vuln.source!),
            LookupBadge(label: vuln.isActive ? 'Active' : 'Inactive'),
          ],
        ),
        if (vuln.title != null && vuln.title!.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          Text(
            vuln.title!,
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
        if (vuln.description != null &&
            vuln.description!.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          SelectableText(vuln.description!),
        ],
        const SizedBox(height: 12),
        AskElderAiButton(
          question:
              'Analyze vulnerability ${vuln.cveId} (severity ${vuln.severity}'
              '${vuln.cvssScore != null ? ', CVSS ${vuln.cvssScore}' : ''}) '
              'and summarize affected systems and remediation steps.',
        ),
      ],
    );

    final metadataCard = LookupSectionCard(
      title: 'Advisory & Ownership',
      children: <Widget>[
        if (vuln.cvssVector != null)
          LookupKeyValueRow(label: 'CVSS Vector', value: vuln.cvssVector!),
        if (vuln.ownerOrganizationName != null)
          LookupKeyValueRow(
            label: 'Organization',
            value: vuln.ownerOrganizationName!,
          ),
        if (vuln.ownerEntityName != null)
          LookupKeyValueRow(
            label: 'Owner Entity',
            value: vuln.ownerEntityName!,
            onTap: vuln.ownerEntityId == null
                ? null
                : () => navigateToLookupRoute(
                    context,
                    '/lookup/entity/${vuln.ownerEntityId}',
                  ),
          ),
        if (formatLookupTimestamp(vuln.publishedAt) case final ts?)
          LookupKeyValueRow(label: 'Published', value: ts),
        if (formatLookupTimestamp(vuln.modifiedAt) case final ts?)
          LookupKeyValueRow(label: 'Modified', value: ts),
      ],
    );

    final affectedCard = LookupSectionCard(
      title: 'Affected Packages & Entities',
      children: <Widget>[
        Text(
          'Affected Packages',
          style: Theme.of(context).textTheme.labelMedium,
        ),
        const SizedBox(height: 6),
        if (vuln.affectedPackages.isNotEmpty)
          LookupTagWrap(items: vuln.affectedPackages)
        else
          const Text('None reported'),
        const SizedBox(height: 12),
        Text('Fixed Versions', style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: 6),
        if (vuln.fixedVersions.isNotEmpty)
          LookupTagWrap(items: vuln.fixedVersions)
        else
          const Text('No fix version recorded'),
        if (vuln.affectedEntities != null &&
            vuln.affectedEntities!.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          Text(
            'Affected Entities',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: 6),
          for (final item in vuln.affectedEntities!)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: const Icon(Icons.layers_outlined, size: 18),
              title: Text(item.parentName),
              subtitle: Text(
                item.sourceFile != null
                    ? '${item.parentType} · ${item.sourceFile}'
                    : item.parentType,
              ),
            ),
        ],
        if (vuln.aliases.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          Text('Aliases', style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 6),
          LookupTagWrap(items: vuln.aliases),
        ],
        if (vuln.references.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          Text('References', style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 6),
          for (final url in vuln.references)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: SelectableText(url),
            ),
        ],
      ],
    );

    final remediationCard = LookupSectionCard(
      title: 'Remediation',
      children: <Widget>[
        if (linkedIssue != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.confirmation_number_outlined),
            title: Text('#${linkedIssue.id} ${linkedIssue.title}'),
            subtitle: Text('${linkedIssue.status} · ${linkedIssue.priority}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () =>
                navigateToLookupRoute(context, '/tickets/${linkedIssue.id}'),
          )
        else if (linkedIssueId != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.confirmation_number_outlined),
            title: Text('Remediation Issue #$linkedIssueId'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () =>
                navigateToLookupRoute(context, '/tickets/$linkedIssueId'),
          )
        else
          const Text('No remediation issue linked yet.'),
        if (_createIssueFailure != null) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            ErrorView.messageForFailure(_createIssueFailure!),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: 12),
        if (linkedIssueId == null)
          FilledButton.icon(
            onPressed: _isCreatingIssue
                ? null
                : () => _createRemediationIssue(vuln),
            icon: _isCreatingIssue
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.add_task),
            label: const Text('Create Remediation Issue'),
          )
        else
          OutlinedButton.icon(
            onPressed: _isCreatingIssue
                ? null
                : () => _createRemediationIssue(vuln),
            icon: _isCreatingIssue
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.add_task),
            label: const Text('Create Remediation Issue'),
          ),
      ],
    );

    return RefreshIndicator(
      onRefresh: _load,
      child: AdaptiveLayout(
        phone: (BuildContext context) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            if (_failure != null)
              InlineRefreshFailureBanner(failure: _failure!),
            headerCard,
            const SizedBox(height: 12),
            remediationCard,
            const SizedBox(height: 12),
            affectedCard,
            const SizedBox(height: 12),
            metadataCard,
          ],
        ),
        tablet: (BuildContext context) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_failure != null)
                InlineRefreshFailureBanner(failure: _failure!),
              headerCard,
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      children: <Widget>[
                        remediationCard,
                        const SizedBox(height: 12),
                        metadataCard,
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: affectedCard),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-screen read-only viewer for either an [ElderDocument] (`isPage == false`)
/// or an [ElderPage] (`isPage == true`).
class DocumentDetailScreen extends StatelessWidget {
  /// Creates a [DocumentDetailScreen] for [slug].
  const DocumentDetailScreen({
    required this.slug,
    required this.isPage,
    super.key,
  });

  /// URL slug identifying the document or page.
  final String slug;

  /// `true` to load from `/api/v1/pages/{slug}`; `false` for `/api/v1/documents/{slug}`.
  final bool isPage;

  @override
  Widget build(BuildContext context) {
    return LookupDetailScaffold(
      fallbackTitle: isPage ? 'Page' : 'Document',
      bodyBuilder: (void Function(VoidCallback) registerRefresh) =>
          DocumentDetailBody(
            slug: slug,
            isPage: isPage,
            onRefreshReady: registerRefresh,
          ),
    );
  }
}

/// Reusable read-only viewer body for [ElderDocument] and [ElderPage] records.
class DocumentDetailBody extends ConsumerStatefulWidget {
  /// Creates a [DocumentDetailBody] for [slug].
  const DocumentDetailBody({
    required this.slug,
    required this.isPage,
    this.onRefreshReady,
    super.key,
  });

  /// URL slug identifying the document or page.
  final String slug;

  /// Whether this body loads an [ElderPage] (`true`) or [ElderDocument] (`false`).
  final bool isPage;

  /// Optional callback receiving this widget's refresh trigger.
  final void Function(VoidCallback refresh)? onRefreshReady;

  @override
  ConsumerState<DocumentDetailBody> createState() => _DocumentDetailBodyState();
}

class _DocumentDetailBodyState extends ConsumerState<DocumentDetailBody> {
  bool _isLoading = true;
  bool _showRawHtml = false;
  CachedSnapshot<ElderDocument>? _docSnapshot;
  CachedSnapshot<ElderPage>? _pageSnapshot;
  Failure? _failure;

  @override
  void initState() {
    super.initState();
    widget.onRefreshReady?.call(_load);
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant DocumentDetailBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slug != widget.slug || oldWidget.isPage != widget.isPage) {
      _showRawHtml = false;
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _failure = null;
    });
    final repo = ref.read(elderLookupRepositoryProvider);
    if (widget.isPage) {
      final result = await repo.fetchPageDetail(widget.slug);
      if (!mounted) return;
      switch (result) {
        case Ok(:final value):
          setState(() {
            _pageSnapshot = value;
            _docSnapshot = null;
            _isLoading = false;
          });
        case Err(:final failure):
          setState(() {
            _failure = failure;
            _isLoading = false;
          });
      }
    } else {
      final result = await repo.fetchDocumentDetail(widget.slug);
      if (!mounted) return;
      switch (result) {
        case Ok(:final value):
          setState(() {
            _docSnapshot = value;
            _pageSnapshot = null;
            _isLoading = false;
          });
        case Err(:final failure):
          setState(() {
            _failure = failure;
            _isLoading = false;
          });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasData = widget.isPage
        ? _pageSnapshot != null
        : _docSnapshot != null;
    if (_isLoading && !hasData) {
      return const LoadingView();
    }
    if (_failure != null && !hasData) {
      return ErrorView(failure: _failure!, onRetry: _load);
    }
    if (!hasData) {
      return EmptyView(
        message: widget.isPage ? 'Page not found' : 'Document not found',
      );
    }

    final clock = ref.watch(clockProvider);
    final String title;
    final String slug;
    final String status;
    final String? visibility;
    final bool isPublic;
    final String? category;
    final List<String> tags;
    final DateTime? publishedAt;
    final DateTime? updatedAt;
    final bool fromCache;
    final DateTime fetchedAt;
    final String? rawHtml;
    final String readableBody;

    if (widget.isPage) {
      final snap = _pageSnapshot!;
      final page = snap.data;
      title = page.title;
      slug = page.slug;
      status = page.status;
      visibility = page.visibility;
      isPublic = page.isPublic;
      category = null;
      tags = const <String>[];
      publishedAt = page.publishedAt;
      updatedAt = page.updatedAt;
      fromCache = snap.fromCache;
      fetchedAt = snap.fetchedAt;
      rawHtml = page.bodyHtml;
      readableBody = rawHtml == null || rawHtml.trim().isEmpty
          ? ''
          : stripHtmlToReadableText(rawHtml);
    } else {
      final snap = _docSnapshot!;
      final doc = snap.data;
      title = doc.title;
      slug = doc.slug;
      status = doc.status;
      visibility = doc.visibility;
      isPublic = doc.isPublic;
      category = doc.category;
      tags = doc.tags;
      publishedAt = doc.publishedAt;
      updatedAt = doc.updatedAt;
      fromCache = snap.fromCache;
      fetchedAt = snap.fetchedAt;
      rawHtml = doc.bodyHtml;
      readableBody = _resolveDocumentText(doc);
    }

    final hasRawHtml = rawHtml != null && rawHtml.trim().isNotEmpty;
    final displayedText = _showRawHtml && hasRawHtml ? rawHtml : readableBody;

    final headerCard = LookupSectionCard(
      title: title,
      trailing: fromCache
          ? StaleDataChip(fetchedAt: fetchedAt, clock: clock)
          : null,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            LookupBadge(label: widget.isPage ? 'Page' : 'Document'),
            LookupBadge(label: status),
            if (category != null && category.isNotEmpty)
              LookupBadge(label: category),
            LookupBadge(
              label:
                  'Visibility: ${visibility ?? (isPublic ? 'public' : 'private')}',
            ),
          ],
        ),
        if (tags.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          LookupTagWrap(items: tags),
        ],
        const SizedBox(height: 12),
        AskElderAiButton(
          question:
              'Summarize ${widget.isPage ? 'page' : 'document'} "$title" '
              '(slug: $slug) and highlight key operational actions.',
        ),
      ],
    );

    final metadataCard = LookupSectionCard(
      title: 'Metadata',
      children: <Widget>[
        LookupKeyValueRow(label: 'Slug', value: slug),
        LookupKeyValueRow(label: 'Status', value: status),
        LookupKeyValueRow(
          label: 'Visibility',
          value: visibility ?? (isPublic ? 'public' : 'restricted'),
        ),
        if (category != null)
          LookupKeyValueRow(label: 'Category', value: category),
        if (formatLookupTimestamp(publishedAt) case final ts?)
          LookupKeyValueRow(label: 'Published', value: ts),
        if (formatLookupTimestamp(updatedAt) case final ts?)
          LookupKeyValueRow(label: 'Updated', value: ts),
      ],
    );

    final contentCard = LookupSectionCard(
      title: 'Content',
      trailing: hasRawHtml
          ? Wrap(
              spacing: 6,
              children: <Widget>[
                ChoiceChip(
                  label: const Text('Readable'),
                  selected: !_showRawHtml,
                  onSelected: (_) => setState(() => _showRawHtml = false),
                ),
                ChoiceChip(
                  label: const Text('Raw HTML'),
                  selected: _showRawHtml,
                  onSelected: (_) => setState(() => _showRawHtml = true),
                ),
              ],
            )
          : null,
      children: <Widget>[
        if (displayedText.trim().isEmpty)
          const EmptyView(message: 'No content available')
        else
          SelectableText(
            displayedText,
            style: _showRawHtml
                ? Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(fontFamily: 'monospace')
                : Theme.of(context).textTheme.bodyMedium,
          ),
      ],
    );

    return RefreshIndicator(
      onRefresh: _load,
      child: AdaptiveLayout(
        phone: (BuildContext context) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            if (_failure != null)
              InlineRefreshFailureBanner(failure: _failure!),
            headerCard,
            const SizedBox(height: 12),
            contentCard,
            const SizedBox(height: 12),
            metadataCard,
          ],
        ),
        tablet: (BuildContext context) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_failure != null)
                InlineRefreshFailureBanner(failure: _failure!),
              headerCard,
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(flex: 2, child: contentCard),
                  const SizedBox(width: 12),
                  Expanded(flex: 1, child: metadataCard),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _resolveDocumentText(ElderDocument doc) {
    final md = doc.bodyMarkdown?.trim();
    if (md != null && md.isNotEmpty) {
      return doc.bodyMarkdown!;
    }
    final text = doc.bodyText?.trim();
    if (text != null && text.isNotEmpty) {
      return doc.bodyText!;
    }
    final html = doc.bodyHtml?.trim();
    if (html != null && html.isNotEmpty) {
      return stripHtmlToReadableText(doc.bodyHtml!);
    }
    return '';
  }
}
