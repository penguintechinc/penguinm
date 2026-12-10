import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_core/api.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_diagram_viewer/penguin_diagram_viewer.dart';
import 'package:penguin_core/flags.dart';
import 'package:penguin_core/offline.dart';
import 'package:penguin_core/ui.dart';

import '../../core/elder_providers.dart';
import '../../core/elder_repositories.dart';
import '../../core/models/models.dart';
import 'widgets/lookup_widgets.dart';

/// Read-only diagram viewer screen rendering [StaticDiagramCanvas] without any
/// editing controls.
class StaticDiagramScreen extends StatelessWidget {
  /// Creates a [StaticDiagramScreen] for [diagramId], optionally seeded with
  /// [initialPreview] from the diagrams list.
  const StaticDiagramScreen({
    required this.diagramId,
    this.initialPreview,
    super.key,
  });

  /// Numeric identifier of the diagram to fetch and display.
  final int diagramId;

  /// Lightweight preview geometry passed via route `extra` as a fallback.
  final DiagramPreview? initialPreview;

  @override
  Widget build(BuildContext context) {
    return LookupDetailScaffold(
      fallbackTitle: 'Diagram #$diagramId',
      bodyBuilder: (void Function(VoidCallback) registerRefresh) =>
          StaticDiagramBody(
            diagramId: diagramId,
            initialPreview: initialPreview,
            onRefreshReady: registerRefresh,
          ),
    );
  }
}

/// Reusable read-only diagram viewer body used by [StaticDiagramScreen] and
/// tablet master-detail panes.
class StaticDiagramBody extends ConsumerStatefulWidget {
  /// Creates a [StaticDiagramBody] for [diagramId].
  const StaticDiagramBody({
    required this.diagramId,
    this.initialPreview,
    this.onRefreshReady,
    super.key,
  });

  /// Numeric identifier of the diagram to load.
  final int diagramId;

  /// Optional lightweight preview geometry used when detail nodes are empty.
  final DiagramPreview? initialPreview;

  /// Optional callback receiving this widget's refresh trigger.
  final void Function(VoidCallback refresh)? onRefreshReady;

  @override
  ConsumerState<StaticDiagramBody> createState() => _StaticDiagramBodyState();
}

class _StaticDiagramBodyState extends ConsumerState<StaticDiagramBody> {
  bool _isLoading = true;
  CachedSnapshot<ElderDiagramDetail>? _snapshot;
  Failure? _failure;

  @override
  void initState() {
    super.initState();
    widget.onRefreshReady?.call(_load);
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant StaticDiagramBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.diagramId != widget.diagramId) {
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
        .fetchDiagramDetail(widget.diagramId);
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

  DiagramPreview _resolvePreview(ElderDiagramDetail detail) {
    if (detail.contentPreview.shapes.isNotEmpty) {
      return detail.contentPreview;
    }
    if (detail.content.containsKey('nodes')) {
      final parsed = DiagramPreview.fromReactFlowJson(
        Map<String, dynamic>.from(detail.content),
      );
      if (parsed.shapes.isNotEmpty) {
        return parsed;
      }
    }
    return widget.initialPreview ?? detail.contentPreview;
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
      return const EmptyView(message: 'Diagram not found');
    }

    final detail = snapshot.data;
    final clock = ref.watch(clockProvider);
    final preview = _resolvePreview(detail);

    final infoCard = LookupSectionCard(
      title: detail.title,
      trailing: snapshot.fromCache
          ? StaleDataChip(fetchedAt: snapshot.fetchedAt, clock: clock)
          : null,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            LookupBadge(label: detail.status),
            if (detail.isTemplate) const LookupBadge(label: 'Template'),
            LookupBadge(
              label:
                  '${preview.shapes.length} shapes · '
                  '${preview.connectors.length} connectors',
            ),
          ],
        ),
        if (detail.description != null &&
            detail.description!.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          Text(detail.description!),
        ],
        if (detail.tags.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          LookupTagWrap(items: detail.tags),
        ],
        const SizedBox(height: 12),
        AskElderAiButton(
          question:
              'Explain architecture diagram "${detail.title}" (ID ${detail.id}) '
              'and its key components and connections.',
        ),
      ],
    );

    final canvasCard = LookupSectionCard(
      title: 'Diagram Canvas (Read-Only)',
      children: <Widget>[
        SizedBox(
          height: 340,
          width: double.infinity,
          child: StaticDiagramCanvas(preview: preview),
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
            infoCard,
            const SizedBox(height: 12),
            canvasCard,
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
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(flex: 1, child: infoCard),
                  const SizedBox(width: 12),
                  Expanded(flex: 2, child: canvasCard),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Read-only CI/CD release pipeline viewer rendering [StaticStagePipelineView]
/// for an [ElderFlowDetail].
class StaticFlowScreen extends StatelessWidget {
  /// Creates a [StaticFlowScreen] for [flowId].
  const StaticFlowScreen({required this.flowId, super.key});

  /// Numeric identifier of the release flow to inspect.
  final int flowId;

  @override
  Widget build(BuildContext context) {
    return LookupDetailScaffold(
      fallbackTitle: 'Flow #$flowId',
      bodyBuilder: (void Function(VoidCallback) registerRefresh) =>
          StaticFlowBody(flowId: flowId, onRefreshReady: registerRefresh),
    );
  }
}

/// Reusable read-only CI/CD flow detail body used by [StaticFlowScreen] and
/// tablet master-detail panes.
class StaticFlowBody extends ConsumerStatefulWidget {
  /// Creates a [StaticFlowBody] for [flowId].
  const StaticFlowBody({required this.flowId, this.onRefreshReady, super.key});

  /// Numeric identifier of the flow to fetch.
  final int flowId;

  /// Optional callback receiving this widget's refresh trigger.
  final void Function(VoidCallback refresh)? onRefreshReady;

  @override
  ConsumerState<StaticFlowBody> createState() => _StaticFlowBodyState();
}

class _StaticFlowBodyState extends ConsumerState<StaticFlowBody> {
  bool _isLoading = true;
  CachedSnapshot<ElderFlowDetail>? _snapshot;
  Failure? _failure;

  @override
  void initState() {
    super.initState();
    widget.onRefreshReady?.call(_load);
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant StaticFlowBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.flowId != widget.flowId) {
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
        .fetchFlowDetail(widget.flowId);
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
      return const EmptyView(message: 'Flow not found');
    }

    final flow = snapshot.data;
    final summary = flow.summary;
    final clock = ref.watch(clockProvider);

    final headerCard = LookupSectionCard(
      title: summary.name,
      trailing: snapshot.fromCache
          ? StaleDataChip(fetchedAt: snapshot.fetchedAt, clock: clock)
          : null,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            LookupBadge(label: summary.status),
            LookupBadge(label: summary.isEnabled ? 'Enabled' : 'Disabled'),
            if (summary.gitopsEnabled) const LookupBadge(label: 'GitOps'),
            LookupBadge(label: '${flow.stageCount} stages'),
          ],
        ),
        if (summary.description != null &&
            summary.description!.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          Text(summary.description!),
        ],
        const SizedBox(height: 10),
        if (summary.repositoryName.isNotEmpty)
          LookupKeyValueRow(label: 'Repository', value: summary.repositoryName),
        LookupKeyValueRow(
          label: 'Default Branch',
          value: summary.defaultBranch,
        ),
        if (summary.tags.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          LookupTagWrap(items: summary.tags),
        ],
        const SizedBox(height: 12),
        AskElderAiButton(
          question:
              'Analyze CI/CD flow "${summary.name}" (ID ${summary.id}, '
              'default branch ${summary.defaultBranch}) and its promotion stages.',
        ),
      ],
    );

    final pipelineCard = LookupSectionCard(
      title: 'Release Stage Pipeline (${flow.stages.length})',
      children: <Widget>[StaticStagePipelineView(stages: flow.stages)],
    );

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          if (_failure != null) InlineRefreshFailureBanner(failure: _failure!),
          headerCard,
          const SizedBox(height: 12),
          pipelineCard,
        ],
      ),
    );
  }
}

/// Read-only automation stream playbook viewer rendering [StaticDiagramCanvas]
/// for `canvasData`, execution statistics, and recent executions.
class StaticStreamScreen extends StatelessWidget {
  /// Creates a [StaticStreamScreen] for [streamId].
  const StaticStreamScreen({required this.streamId, super.key});

  /// Numeric identifier of the stream playbook to inspect.
  final int streamId;

  @override
  Widget build(BuildContext context) {
    return LookupDetailScaffold(
      fallbackTitle: 'Stream #$streamId',
      bodyBuilder: (void Function(VoidCallback) registerRefresh) =>
          StaticStreamBody(streamId: streamId, onRefreshReady: registerRefresh),
    );
  }
}

/// Reusable read-only automation stream body used by [StaticStreamScreen] and
/// tablet master-detail panes.
class StaticStreamBody extends ConsumerStatefulWidget {
  /// Creates a [StaticStreamBody] for [streamId].
  const StaticStreamBody({
    required this.streamId,
    this.onRefreshReady,
    super.key,
  });

  /// Numeric identifier of the stream playbook to fetch.
  final int streamId;

  /// Optional callback receiving this widget's refresh trigger.
  final void Function(VoidCallback refresh)? onRefreshReady;

  @override
  ConsumerState<StaticStreamBody> createState() => _StaticStreamBodyState();
}

class _StaticStreamBodyState extends ConsumerState<StaticStreamBody> {
  bool _isLoadingDetail = true;
  CachedSnapshot<ElderStreamDetail>? _detailSnapshot;
  Failure? _detailFailure;

  bool _isLoadingExecutions = true;
  PagedResult<StreamExecutionItem>? _executionsPage;
  Failure? _executionsFailure;

  @override
  void initState() {
    super.initState();
    widget.onRefreshReady?.call(_loadAll);
    unawaited(_loadAll());
  }

  @override
  void didUpdateWidget(covariant StaticStreamBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.streamId != widget.streamId) {
      unawaited(_loadAll());
    }
  }

  Future<void> _loadAll() async {
    await Future.wait<void>(<Future<void>>[_loadDetail(), _loadExecutions()]);
  }

  Future<void> _loadDetail() async {
    setState(() {
      _isLoadingDetail = true;
      _detailFailure = null;
    });
    final result = await ref
        .read(elderLookupRepositoryProvider)
        .fetchStreamDetail(widget.streamId);
    if (!mounted) return;
    switch (result) {
      case Ok(:final value):
        setState(() {
          _detailSnapshot = value;
          _isLoadingDetail = false;
        });
      case Err(:final failure):
        setState(() {
          _detailFailure = failure;
          _isLoadingDetail = false;
        });
    }
  }

  Future<void> _loadExecutions() async {
    setState(() {
      _isLoadingExecutions = true;
      _executionsFailure = null;
    });
    final result = await ref
        .read(elderLookupRepositoryProvider)
        .fetchStreamExecutions(streamId: widget.streamId);
    if (!mounted) return;
    switch (result) {
      case Ok(:final value):
        setState(() {
          _executionsPage = value;
          _isLoadingExecutions = false;
        });
      case Err(:final failure):
        setState(() {
          _executionsFailure = failure;
          _isLoadingExecutions = false;
        });
    }
  }

  DiagramPreview _resolveCanvas(ElderStreamDetail detail) {
    if (detail.canvasPreview != null) {
      return detail.canvasPreview!;
    }
    if (detail.canvasData != null && detail.canvasData!.containsKey('nodes')) {
      return DiagramPreview.fromReactFlowJson(
        Map<String, dynamic>.from(detail.canvasData!),
      );
    }
    return const DiagramPreview(shapes: <DiagramShape>[]);
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingDetail && _detailSnapshot == null) {
      return const LoadingView();
    }
    if (_detailFailure != null && _detailSnapshot == null) {
      return ErrorView(failure: _detailFailure!, onRetry: _loadAll);
    }
    final detailSnapshot = _detailSnapshot;
    if (detailSnapshot == null) {
      return const EmptyView(message: 'Stream playbook not found');
    }

    final detail = detailSnapshot.data;
    final summary = detail.summary;
    final clock = ref.watch(clockProvider);
    final preview = _resolveCanvas(detail);

    final headerCard = LookupSectionCard(
      title: summary.name,
      trailing: detailSnapshot.fromCache
          ? StaleDataChip(fetchedAt: detailSnapshot.fetchedAt, clock: clock)
          : null,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            LookupBadge(label: summary.status),
            if (summary.triggerType != null)
              LookupBadge(label: summary.triggerType!),
            LookupBadge(label: summary.isEnabled ? 'Enabled' : 'Disabled'),
            if (detail.version != null)
              LookupBadge(label: 'v${detail.version}'),
          ],
        ),
        if (summary.description != null &&
            summary.description!.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          Text(summary.description!),
        ],
        if (detail.editorLock != null) ...<Widget>[
          const SizedBox(height: 10),
          LookupKeyValueRow(
            label: 'Editor Lock',
            value:
                detail.editorLock!.lockedByName ??
                'Identity #${detail.editorLock!.lockedByIdentityId ?? 'unknown'}',
          ),
        ],
        if (summary.tags.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          LookupTagWrap(items: summary.tags),
        ],
        const SizedBox(height: 12),
        AskElderAiButton(
          question:
              'Explain automation stream "${summary.name}" (ID ${summary.id}) '
              'and summarize its recent execution status.',
        ),
      ],
    );

    final canvasCard = LookupSectionCard(
      title: 'Playbook Canvas (Read-Only)',
      children: <Widget>[
        SizedBox(
          height: 280,
          width: double.infinity,
          child: StaticDiagramCanvas(
            preview: preview,
            emptyMessage: 'No stream canvas nodes to display',
          ),
        ),
      ],
    );

    final statsCard = LookupSectionCard(
      title: 'Execution Stats',
      children: <Widget>[
        LookupKeyValueRow(
          label: 'Total Runs',
          value: '${summary.executionCount}',
        ),
        LookupKeyValueRow(label: 'Succeeded', value: '${summary.successCount}'),
        LookupKeyValueRow(label: 'Failed', value: '${summary.failureCount}'),
        if (formatLookupTimestamp(summary.lastExecutionAt) case final ts?)
          LookupKeyValueRow(label: 'Last Run', value: ts),
      ],
    );

    final executionsCard = LookupSectionCard(
      title: 'Recent Executions',
      trailing: IconButton(
        tooltip: 'Refresh Executions',
        onPressed: _isLoadingExecutions ? null : _loadExecutions,
        icon: const Icon(Icons.refresh, size: 20),
      ),
      children: <Widget>[
        if (_isLoadingExecutions && _executionsPage == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_executionsFailure != null && _executionsPage == null)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                ErrorView.messageForFailure(_executionsFailure!),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _loadExecutions,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry Executions'),
              ),
            ],
          )
        else if (_executionsPage == null || _executionsPage!.items.isEmpty)
          const Text('No recent executions')
        else
          for (final exec in _executionsPage!.items)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: const Icon(Icons.play_circle_outline),
              title: Text(exec.executionId),
              subtitle: Text(
                '${exec.triggerType}'
                '${exec.durationMs != null ? ' · ${exec.durationMs}ms' : ''}'
                '${exec.errorMessage != null ? ' · ${exec.errorMessage}' : ''}',
              ),
              trailing: LookupBadge(label: exec.status),
            ),
      ],
    );

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: AdaptiveLayout(
        phone: (BuildContext context) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            if (_detailFailure != null)
              InlineRefreshFailureBanner(failure: _detailFailure!),
            headerCard,
            const SizedBox(height: 12),
            canvasCard,
            const SizedBox(height: 12),
            statsCard,
            const SizedBox(height: 12),
            executionsCard,
          ],
        ),
        tablet: (BuildContext context) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_detailFailure != null)
                InlineRefreshFailureBanner(failure: _detailFailure!),
              headerCard,
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    flex: 3,
                    child: Column(
                      children: <Widget>[
                        canvasCard,
                        const SizedBox(height: 12),
                        executionsCard,
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(flex: 2, child: statsCard),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Read-only serverless CodeRun function metadata and execution history screen,
/// with an optional `Invoke` action gated by `elder.mobile-beta-actions`.
class CodeRunDetailScreen extends StatelessWidget {
  /// Creates a [CodeRunDetailScreen] for [functionId].
  const CodeRunDetailScreen({required this.functionId, super.key});

  /// Numeric identifier of the CodeRun function to inspect.
  final int functionId;

  @override
  Widget build(BuildContext context) {
    return LookupDetailScaffold(
      fallbackTitle: 'CodeRun #$functionId',
      bodyBuilder: (void Function(VoidCallback) registerRefresh) =>
          CodeRunDetailBody(
            functionId: functionId,
            onRefreshReady: registerRefresh,
          ),
    );
  }
}

/// Reusable read-only CodeRun function detail body used by
/// [CodeRunDetailScreen] and tablet master-detail panes.
class CodeRunDetailBody extends ConsumerStatefulWidget {
  /// Creates a [CodeRunDetailBody] for [functionId].
  const CodeRunDetailBody({
    required this.functionId,
    this.onRefreshReady,
    super.key,
  });

  /// Numeric identifier of the CodeRun function to load.
  final int functionId;

  /// Optional callback receiving this widget's refresh trigger.
  final void Function(VoidCallback refresh)? onRefreshReady;

  @override
  ConsumerState<CodeRunDetailBody> createState() => _CodeRunDetailBodyState();
}

class _CodeRunDetailBodyState extends ConsumerState<CodeRunDetailBody> {
  bool _isLoadingDetail = true;
  CachedSnapshot<ElderRunFunction>? _detailSnapshot;
  Failure? _detailFailure;

  bool _isLoadingExecutions = true;
  List<ElderRunExecution> _executions = const <ElderRunExecution>[];
  Failure? _executionsFailure;

  bool _isInvoking = false;
  Failure? _invokeFailure;

  @override
  void initState() {
    super.initState();
    widget.onRefreshReady?.call(_loadAll);
    unawaited(_loadAll());
  }

  @override
  void didUpdateWidget(covariant CodeRunDetailBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.functionId != widget.functionId) {
      _executions = const <ElderRunExecution>[];
      _invokeFailure = null;
      unawaited(_loadAll());
    }
  }

  Future<void> _loadAll() async {
    await Future.wait<void>(<Future<void>>[_loadDetail(), _loadExecutions()]);
  }

  Future<void> _loadDetail() async {
    setState(() {
      _isLoadingDetail = true;
      _detailFailure = null;
    });
    final result = await ref
        .read(elderLookupRepositoryProvider)
        .fetchRunDetail(widget.functionId);
    if (!mounted) return;
    switch (result) {
      case Ok(:final value):
        setState(() {
          _detailSnapshot = value;
          if (_executions.isEmpty && value.data.recentExecutions.isNotEmpty) {
            _executions = value.data.recentExecutions;
          }
          _isLoadingDetail = false;
        });
      case Err(:final failure):
        setState(() {
          _detailFailure = failure;
          _isLoadingDetail = false;
        });
    }
  }

  Future<void> _loadExecutions() async {
    setState(() {
      _isLoadingExecutions = true;
      _executionsFailure = null;
    });
    final result = await ref
        .read(elderLookupRepositoryProvider)
        .fetchRunExecutions(functionId: widget.functionId);
    if (!mounted) return;
    switch (result) {
      case Ok(:final value):
        setState(() {
          _executions = value.items;
          _isLoadingExecutions = false;
        });
      case Err(:final failure):
        setState(() {
          _executionsFailure = failure;
          _isLoadingExecutions = false;
        });
    }
  }

  Future<void> _invoke(ElderRunFunction fn) async {
    if (_isInvoking || !fn.isEnabled) return;
    setState(() {
      _isInvoking = true;
      _invokeFailure = null;
    });
    final result = await ref
        .read(elderLookupRepositoryProvider)
        .invokeRunFunction(fn.id);
    if (!mounted) return;
    switch (result) {
      case Ok(:final value):
        setState(() {
          _isInvoking = false;
          _executions = <ElderRunExecution>[value, ..._executions];
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Queued execution ${value.executionId}'),
            action: SnackBarAction(
              label: 'View Logs',
              onPressed: () => navigateToLookupRoute(
                context,
                '/lookup/run-exec/${Uri.encodeComponent(value.executionId)}',
              ),
            ),
          ),
        );
      case Err(:final failure):
        setState(() {
          _isInvoking = false;
          _invokeFailure = failure;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingDetail && _detailSnapshot == null) {
      return const LoadingView();
    }
    if (_detailFailure != null && _detailSnapshot == null) {
      return ErrorView(failure: _detailFailure!, onRetry: _loadAll);
    }
    final snapshot = _detailSnapshot;
    if (snapshot == null) {
      return const EmptyView(message: 'CodeRun function not found');
    }

    final fn = snapshot.data;
    final clock = ref.watch(clockProvider);

    final headerCard = LookupSectionCard(
      title: fn.name,
      trailing: snapshot.fromCache
          ? StaleDataChip(fetchedAt: snapshot.fetchedAt, clock: clock)
          : null,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            LookupBadge(label: fn.runtime),
            LookupBadge(label: '${fn.timeoutSeconds}s'),
            LookupBadge(label: '${fn.memoryMb} MB'),
            LookupBadge(label: fn.isEnabled ? 'Enabled' : 'Disabled'),
            if (fn.latestVersion != null)
              LookupBadge(label: 'v${fn.latestVersion}'),
          ],
        ),
        if (fn.description != null && fn.description!.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          Text(fn.description!),
        ],
        if (_invokeFailure != null) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            ErrorView.messageForFailure(_invokeFailure!),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            AskElderAiButton(
              question:
                  'Inspect CodeRun function "${fn.name}" (ID ${fn.id}, '
                  'runtime ${fn.runtime}) and summarize its configuration '
                  'and recent executions.',
            ),
            FeatureGate(
              flag: 'elder.mobile-beta-actions',
              child: FilledButton.icon(
                onPressed: (!_isInvoking && fn.isEnabled)
                    ? () => _invoke(fn)
                    : null,
                icon: _isInvoking
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.play_arrow),
                label: const Text('Invoke'),
              ),
            ),
          ],
        ),
      ],
    );

    final metadataCard = LookupSectionCard(
      title: 'Runtime Configuration',
      children: <Widget>[
        LookupKeyValueRow(label: 'Runtime', value: fn.runtime),
        LookupKeyValueRow(label: 'Timeout', value: '${fn.timeoutSeconds}s'),
        LookupKeyValueRow(label: 'Memory', value: '${fn.memoryMb} MB'),
        LookupKeyValueRow(label: 'Namespace', value: fn.executionNamespace),
        LookupKeyValueRow(label: 'Storage', value: fn.storageBackend),
        if (fn.workerCluster != null)
          LookupKeyValueRow(label: 'Cluster', value: fn.workerCluster!),
        if (fn.scheduleCron != null)
          LookupKeyValueRow(label: 'Schedule', value: fn.scheduleCron!),
        if (fn.entrypoint != null)
          LookupKeyValueRow(label: 'Entrypoint', value: fn.entrypoint!),
        if (fn.grantedScopes.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            'Granted Scopes',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: 6),
          LookupTagWrap(items: fn.grantedScopes),
        ],
        if (fn.allowedEgressDomains.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            'Allowed Egress',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: 6),
          LookupTagWrap(items: fn.allowedEgressDomains),
        ],
      ],
    );

    final codeCard = fn.code == null || fn.code!.trim().isEmpty
        ? null
        : LookupSectionCard(
            title: 'Source Preview (Read-Only)',
            children: <Widget>[
              _MonospaceLogContainer(
                text: fn.code!,
                emptyText: 'No source preview available',
              ),
            ],
          );

    final historyCard = LookupSectionCard(
      title: 'Execution History',
      trailing: IconButton(
        tooltip: 'Refresh Executions',
        onPressed: _isLoadingExecutions ? null : _loadExecutions,
        icon: const Icon(Icons.refresh, size: 20),
      ),
      children: <Widget>[
        if (_isLoadingExecutions && _executions.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_executionsFailure != null && _executions.isEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                ErrorView.messageForFailure(_executionsFailure!),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _loadExecutions,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry History'),
              ),
            ],
          )
        else if (_executions.isEmpty)
          const Text('No execution history recorded')
        else
          Column(
            children: <Widget>[
              if (_executionsFailure != null)
                InlineRefreshFailureBanner(failure: _executionsFailure!),
              for (final exec in _executions)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.terminal),
                  title: Text(exec.executionId),
                  subtitle: Text(
                    '${exec.triggerType}'
                    '${exec.exitCode != null ? ' · exit ${exec.exitCode}' : ''}'
                    '${exec.durationMs != null ? ' · ${exec.durationMs}ms' : ''}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      LookupBadge(label: exec.status),
                      const SizedBox(width: 4),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                  onTap: () => navigateToLookupRoute(
                    context,
                    '/lookup/run-exec/${Uri.encodeComponent(exec.executionId)}',
                  ),
                ),
            ],
          ),
      ],
    );

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: AdaptiveLayout(
        phone: (BuildContext context) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            if (_detailFailure != null)
              InlineRefreshFailureBanner(failure: _detailFailure!),
            headerCard,
            const SizedBox(height: 12),
            metadataCard,
            const SizedBox(height: 12),
            historyCard,
            if (codeCard != null) ...<Widget>[
              const SizedBox(height: 12),
              codeCard,
            ],
          ],
        ),
        tablet: (BuildContext context) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_detailFailure != null)
                InlineRefreshFailureBanner(failure: _detailFailure!),
              headerCard,
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      children: <Widget>[
                        metadataCard,
                        if (codeCard != null) ...<Widget>[
                          const SizedBox(height: 12),
                          codeCard,
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: historyCard),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Read-only CodeRun execution log viewer screen displaying metadata and
/// scrollable monospace `stdout_log` / `stderr_log` panes with Refresh.
class CodeRunExecutionScreen extends ConsumerStatefulWidget {
  /// Creates a [CodeRunExecutionScreen] for [executionId].
  const CodeRunExecutionScreen({required this.executionId, super.key});

  /// Execution identifier passed to `GET /api/v1/runs/executions/{id}`.
  final String executionId;

  @override
  ConsumerState<CodeRunExecutionScreen> createState() =>
      _CodeRunExecutionScreenState();
}

class _CodeRunExecutionScreenState
    extends ConsumerState<CodeRunExecutionScreen> {
  bool _isLoading = true;
  ElderRunExecution? _execution;
  Failure? _failure;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant CodeRunExecutionScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.executionId != widget.executionId) {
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
        .fetchRunExecutionDetail(widget.executionId);
    if (!mounted) return;
    switch (result) {
      case Ok(:final value):
        setState(() {
          _execution = value;
          _isLoading = false;
        });
      case Err(:final failure):
        setState(() {
          _failure = failure;
          _isLoading = false;
        });
    }
  }

  Future<void> _copyLogs(String label, String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Copied $label to clipboard')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: buildLookupLeadingBackButton(context),
        title: Text(
          _execution?.functionName ?? 'Execution ${widget.executionId}',
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Refresh',
            onPressed: _isLoading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_isLoading && _execution == null) {
      return const LoadingView();
    }
    if (_failure != null && _execution == null) {
      return ErrorView(failure: _failure!, onRetry: _load);
    }
    final exec = _execution;
    if (exec == null) {
      return const EmptyView(message: 'Execution not found');
    }

    final metadataCard = LookupSectionCard(
      title: exec.executionId,
      trailing: OutlinedButton.icon(
        onPressed: _isLoading ? null : _load,
        icon: const Icon(Icons.refresh, size: 18),
        label: const Text('Refresh'),
      ),
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            LookupBadge(label: exec.status),
            if (exec.runtime != null) LookupBadge(label: exec.runtime!),
            LookupBadge(label: exec.triggerType),
            if (exec.exitCode != null)
              LookupBadge(label: 'exit ${exec.exitCode}'),
          ],
        ),
        const SizedBox(height: 10),
        LookupKeyValueRow(
          label: 'Function',
          value: exec.functionName ?? 'Function #${exec.functionId}',
          onTap: () =>
              navigateToLookupRoute(context, '/lookup/run/${exec.functionId}'),
        ),
        if (exec.workerId != null)
          LookupKeyValueRow(label: 'Worker', value: exec.workerId!),
        if (exec.durationMs != null)
          LookupKeyValueRow(label: 'Duration', value: '${exec.durationMs} ms'),
        if (formatLookupTimestamp(exec.startedAt) case final ts?)
          LookupKeyValueRow(label: 'Started', value: ts),
        if (formatLookupTimestamp(exec.completedAt) case final ts?)
          LookupKeyValueRow(label: 'Completed', value: ts),
        if (exec.errorMessage != null && exec.errorMessage!.isNotEmpty)
          LookupKeyValueRow(label: 'Error', value: exec.errorMessage!),
        const SizedBox(height: 12),
        AskElderAiButton(
          question:
              'Analyze CodeRun execution ${exec.executionId} '
              '(status: ${exec.status}, exit code: ${exec.exitCode ?? 'none'}) '
              'and explain any errors or output.',
        ),
      ],
    );

    final stdoutText = exec.stdoutLog ?? '';
    final stdoutCard = LookupSectionCard(
      title: 'stdout_log',
      trailing: stdoutText.isNotEmpty
          ? IconButton(
              tooltip: 'Copy stdout',
              onPressed: () => _copyLogs('stdout', stdoutText),
              icon: const Icon(Icons.copy, size: 18),
            )
          : null,
      children: <Widget>[
        _MonospaceLogContainer(
          text: stdoutText,
          emptyText: 'No stdout output recorded',
        ),
      ],
    );

    final stderrText = exec.stderrLog ?? '';
    final stderrCard = LookupSectionCard(
      title: 'stderr_log',
      trailing: stderrText.isNotEmpty
          ? IconButton(
              tooltip: 'Copy stderr',
              onPressed: () => _copyLogs('stderr', stderrText),
              icon: const Icon(Icons.copy, size: 18),
            )
          : null,
      children: <Widget>[
        _MonospaceLogContainer(
          text: stderrText,
          emptyText: 'No stderr output recorded',
        ),
      ],
    );

    final ioCard = (exec.inputData == null && exec.outputData == null)
        ? null
        : LookupSectionCard(
            title: 'Input & Output Payloads',
            children: <Widget>[
              if (exec.inputData != null) ...<Widget>[
                Text(
                  'Input Data',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(height: 6),
                _MonospaceLogContainer(
                  text: formatStructuredValue(exec.inputData),
                  emptyText: '',
                ),
              ],
              if (exec.inputData != null && exec.outputData != null)
                const SizedBox(height: 12),
              if (exec.outputData != null) ...<Widget>[
                Text(
                  'Output Data',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(height: 6),
                _MonospaceLogContainer(
                  text: formatStructuredValue(exec.outputData),
                  emptyText: '',
                ),
              ],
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
            metadataCard,
            const SizedBox(height: 12),
            stdoutCard,
            const SizedBox(height: 12),
            stderrCard,
            if (ioCard != null) ...<Widget>[const SizedBox(height: 12), ioCard],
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
              metadataCard,
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(child: stdoutCard),
                  const SizedBox(width: 12),
                  Expanded(child: stderrCard),
                ],
              ),
              if (ioCard != null) ...<Widget>[
                const SizedBox(height: 12),
                ioCard,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MonospaceLogContainer extends StatelessWidget {
  const _MonospaceLogContainer({required this.text, required this.emptyText});

  final String text;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasContent = text.isNotEmpty;
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(maxHeight: 280),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: SingleChildScrollView(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SelectableText(
            hasContent ? text : emptyText,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              fontFamily: 'monospace',
              color: hasContent ? scheme.onSurface : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
