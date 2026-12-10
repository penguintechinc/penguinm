import 'package:flutter/material.dart';
import 'package:penguin_core/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/flags.dart';
import 'package:penguin_core/offline.dart';
import 'package:penguin_core/ui.dart';

import '../../core/elder_repositories.dart';
import '../../core/models/models.dart';
import 'oncall_providers.dart';
import 'oncall_widgets.dart';

/// On-Call operational dashboard showing active incidents, current responders
/// across rotations, pending operational approvals, and read-only alerting config.
class OnCallDashboardScreen extends ConsumerStatefulWidget {
  /// Creates the [OnCallDashboardScreen].
  const OnCallDashboardScreen({super.key});

  @override
  ConsumerState<OnCallDashboardScreen> createState() =>
      _OnCallDashboardScreenState();
}

class _OnCallDashboardScreenState extends ConsumerState<OnCallDashboardScreen> {
  final Set<String> _busyKeys = <String>{};

  bool _isBusy(String key) => _busyKeys.contains(key);

  Future<void> _refreshAll() {
    return ref.read(onCallActionsProvider).refreshDashboard();
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    final scheme = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? scheme.error : null,
      ),
    );
  }

  Future<void> _runMutation(
    String busyKey,
    Future<Result<Object?>> Function() action, {
    required String successMessage,
  }) async {
    if (_isBusy(busyKey)) return;
    setState(() => _busyKeys.add(busyKey));
    try {
      final result = await action();
      if (!mounted) return;
      result.fold(
        (_) => _showMessage(successMessage),
        (failure) => _showMessage(
          '${ErrorView.messageForFailure(failure)} (${failure.message})',
          isError: true,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _busyKeys.remove(busyKey));
      }
    }
  }

  Future<void> _openPlaybookApproveDialog(StreamApprovalItem item) async {
    final comment = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _PlaybookCommentDialog(
        title: 'Approve Playbook Execution',
        playbookName: item.playbookName,
        subtitle: 'Requested by ${item.requestedBy}',
        fieldKey: const Key('playbookApproveCommentField'),
        confirmButtonKey: const Key('confirmPlaybookApproveButton'),
        fieldLabel: 'Comment (optional)',
        confirmLabel: 'Approve',
        requireNonEmpty: false,
      ),
    );
    if (comment == null || !mounted) return;
    await _runMutation(
      'stream:${item.executionId}',
      () => ref
          .read(onCallActionsProvider)
          .approveStreamExecution(item.executionId, comment: comment),
      successMessage: 'Approved ${item.playbookName}',
    );
  }

  Future<void> _openPlaybookRejectDialog(StreamApprovalItem item) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _PlaybookCommentDialog(
        title: 'Reject Playbook Execution',
        playbookName: item.playbookName,
        fieldKey: const Key('playbookRejectCommentField'),
        confirmButtonKey: const Key('confirmPlaybookRejectButton'),
        fieldLabel: 'Rejection comment (required)',
        confirmLabel: 'Reject',
        requireNonEmpty: true,
      ),
    );
    if (reason == null || !mounted) return;
    await _runMutation(
      'stream:${item.executionId}',
      () => ref
          .read(onCallActionsProvider)
          .rejectStreamExecution(item.executionId, comment: reason),
      successMessage: 'Rejected ${item.playbookName}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final incidentsAsync = ref.watch(activeIncidentsProvider);
    final rotationsAsync = ref.watch(onCallRotationsProvider);
    final streamApprovalsAsync = ref.watch(streamApprovalsProvider);
    final flowPromotionsAsync = ref.watch(flowPromotionsProvider);
    final accessReviewsEffective = ref.watch(accessReviewsEffectiveProvider);
    final accessRequestsAsync = ref.watch(groupAccessRequestsProvider);
    final webhooksEffective = ref.watch(webhooksAlertingEffectiveProvider);
    final alertConfigsAsync = ref.watch(alertConfigurationsProvider);
    final notificationRulesAsync = ref.watch(notificationRulesProvider);
    final cacheStatus = ref.watch(onCallDashboardCacheStatusProvider);
    final clock = ref.watch(clockProvider);

    final coreAsyncValues = <AsyncValue<Object?>>[
      incidentsAsync,
      rotationsAsync,
      streamApprovalsAsync,
      flowPromotionsAsync,
    ];
    final allInitialLoading = coreAsyncValues.every(
      (value) => value.isLoading && !value.hasValue,
    );
    final allErrored = coreAsyncValues.every(
      (value) => value.hasError && !value.hasValue,
    );

    Widget body;
    if (allInitialLoading) {
      body = const LoadingView();
    } else if (allErrored) {
      final firstError =
          incidentsAsync.asError ??
          rotationsAsync.asError ??
          streamApprovalsAsync.asError ??
          flowPromotionsAsync.asError!;
      body = RefreshIndicator(
        onRefresh: _refreshAll,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: <Widget>[
            SizedBox(
              height: 420,
              child: ErrorView(
                failure: toOnCallFailure(
                  firstError.error,
                  firstError.stackTrace,
                ),
                onRetry: _refreshAll,
              ),
            ),
          ],
        ),
      );
    } else {
      body = RefreshIndicator(
        onRefresh: _refreshAll,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isTablet = constraints.maxWidth >= 600;
            final incidentsSection = _buildActiveIncidentsCard(
              context,
              incidentsAsync,
              clock,
            );
            final rotationsSection = _buildRotationsCard(
              context,
              rotationsAsync,
            );
            final approvalsSection = _buildApprovalsCard(
              context,
              streamApprovalsAsync: streamApprovalsAsync,
              flowPromotionsAsync: flowPromotionsAsync,
              accessReviewsEffective: accessReviewsEffective,
              accessRequestsAsync: accessRequestsAsync,
            );
            final alertingSection = _buildAlertingCard(
              context,
              webhooksEffective: webhooksEffective,
              alertConfigsAsync: alertConfigsAsync,
              notificationRulesAsync: notificationRulesAsync,
            );

            return SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _buildStatusStrip(
                    context,
                    cacheStatus: cacheStatus,
                    clock: clock,
                    incidentsAsync: incidentsAsync,
                    rotationsAsync: rotationsAsync,
                    streamApprovalsAsync: streamApprovalsAsync,
                    flowPromotionsAsync: flowPromotionsAsync,
                    accessReviewsEffective: accessReviewsEffective,
                    accessRequestsAsync: accessRequestsAsync,
                  ),
                  const SizedBox(height: 16),
                  incidentsSection,
                  const SizedBox(height: 16),
                  if (isTablet)
                    Row(
                      key: const Key('oncallTabletColumns'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              rotationsSection,
                              const SizedBox(height: 16),
                              alertingSection,
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(child: approvalsSection),
                      ],
                    )
                  else
                    Column(
                      key: const Key('oncallPhoneColumn'),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        rotationsSection,
                        const SizedBox(height: 16),
                        approvalsSection,
                        const SizedBox(height: 16),
                        alertingSection,
                      ],
                    ),
                ],
              ),
            );
          },
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('On-Call'),
        actions: <Widget>[
          IconButton(
            key: const Key('oncallRefreshButton'),
            tooltip: 'Refresh On-Call',
            onPressed: _refreshAll,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: body,
    );
  }

  Widget _buildStatusStrip(
    BuildContext context, {
    required OnCallCacheStatus cacheStatus,
    required Clock clock,
    required AsyncValue<CachedSnapshot<List<ElderIssue>>> incidentsAsync,
    required AsyncValue<CachedSnapshot<List<OnCallRotationStatus>>>
    rotationsAsync,
    required AsyncValue<List<StreamApprovalItem>> streamApprovalsAsync,
    required AsyncValue<List<FlowPromotionItem>> flowPromotionsAsync,
    required bool accessReviewsEffective,
    required AsyncValue<List<GroupAccessRequestItem>> accessRequestsAsync,
  }) {
    final incidentCount = incidentsAsync.asData?.value.data.length ?? 0;
    final rotationCount = rotationsAsync.asData?.value.data.length ?? 0;
    final approvalCount =
        (streamApprovalsAsync.asData?.value.length ?? 0) +
        (flowPromotionsAsync.asData?.value.length ?? 0) +
        (accessReviewsEffective
            ? (accessRequestsAsync.asData?.value.length ?? 0)
            : 0);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            OnCallStatusBadge(
              label: '$incidentCount Active Incidents',
              icon: Icons.warning_amber_rounded,
            ),
            OnCallStatusBadge(
              label: '$rotationCount Rotations',
              icon: Icons.people_alt_outlined,
            ),
            OnCallStatusBadge(
              label: '$approvalCount Pending Approvals',
              icon: Icons.fact_check_outlined,
            ),
            if (cacheStatus.fromCache && cacheStatus.fetchedAt != null)
              StaleDataChip(fetchedAt: cacheStatus.fetchedAt!, clock: clock),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveIncidentsCard(
    BuildContext context,
    AsyncValue<CachedSnapshot<List<ElderIssue>>> incidentsAsync,
    Clock clock,
  ) {
    return OnCallSectionCard(
      title: 'Active Incidents',
      icon: Icons.local_fire_department_outlined,
      child: incidentsAsync.when(
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: LoadingView(),
        ),
        error: (error, stackTrace) => OnCallInlineError(
          failure: toOnCallFailure(error, stackTrace),
          onRetry: () => ref.invalidate(activeIncidentsProvider),
        ),
        data: (snapshot) {
          final incidents = snapshot.data;
          if (incidents.isEmpty) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: EmptyView(message: 'No active incidents'),
            );
          }
          final now = clock.now();
          final colorScheme = Theme.of(context).colorScheme;
          return Column(
            children: <Widget>[
              for (var i = 0; i < incidents.length; i++) ...<Widget>[
                if (i > 0) const Divider(height: 16),
                _IncidentTile(
                  issue: incidents[i],
                  now: now,
                  colorScheme: colorScheme,
                  onTap: () => context.push('/tickets/${incidents[i].id}'),
                  onAskAi: () => context.go(
                    Uri(
                      path: '/ai',
                      queryParameters: <String, String>{
                        'q':
                            'Triage incident #${incidents[i].id}: ${incidents[i].title}',
                      },
                    ).toString(),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildRotationsCard(
    BuildContext context,
    AsyncValue<CachedSnapshot<List<OnCallRotationStatus>>> rotationsAsync,
  ) {
    return OnCallSectionCard(
      title: "Who's On-Call Now",
      icon: Icons.support_agent_outlined,
      child: rotationsAsync.when(
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: LoadingView(),
        ),
        error: (error, stackTrace) => OnCallInlineError(
          failure: toOnCallFailure(error, stackTrace),
          onRetry: () => ref.invalidate(onCallRotationsProvider),
        ),
        data: (snapshot) {
          final rotations = snapshot.data;
          if (rotations.isEmpty) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: EmptyView(message: 'No active rotations'),
            );
          }
          return Column(
            children: <Widget>[
              for (var i = 0; i < rotations.length; i++) ...<Widget>[
                if (i > 0) const Divider(height: 16),
                _RotationRow(
                  rotation: rotations[i],
                  onTap: () =>
                      context.push('/oncall/rotations/${rotations[i].id}'),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildApprovalsCard(
    BuildContext context, {
    required AsyncValue<List<StreamApprovalItem>> streamApprovalsAsync,
    required AsyncValue<List<FlowPromotionItem>> flowPromotionsAsync,
    required bool accessReviewsEffective,
    required AsyncValue<List<GroupAccessRequestItem>> accessRequestsAsync,
  }) {
    final theme = Theme.of(context);
    return OnCallSectionCard(
      title: 'Pending Approvals',
      icon: Icons.approval_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Playbook Approvals',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          streamApprovalsAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: LoadingView(),
            ),
            error: (error, stackTrace) => OnCallInlineError(
              failure: toOnCallFailure(error, stackTrace),
              onRetry: () => ref.invalidate(streamApprovalsProvider),
            ),
            data: (items) {
              if (items.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('No pending playbook approvals.'),
                );
              }
              return Column(
                children: <Widget>[
                  for (var i = 0; i < items.length; i++) ...<Widget>[
                    if (i > 0) const Divider(height: 16),
                    _StreamApprovalRow(
                      item: items[i],
                      isBusy: _isBusy('stream:${items[i].executionId}'),
                      onApprove: () => _openPlaybookApproveDialog(items[i]),
                      onReject: () => _openPlaybookRejectDialog(items[i]),
                    ),
                  ],
                ],
              );
            },
          ),
          const Divider(height: 24),
          Text(
            'Flow Promotions',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          flowPromotionsAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: LoadingView(),
            ),
            error: (error, stackTrace) => OnCallInlineError(
              failure: toOnCallFailure(error, stackTrace),
              onRetry: () => ref.invalidate(flowPromotionsProvider),
            ),
            data: (items) {
              if (items.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('No pending flow promotions.'),
                );
              }
              return Column(
                children: <Widget>[
                  for (var i = 0; i < items.length; i++) ...<Widget>[
                    if (i > 0) const Divider(height: 16),
                    _FlowPromotionRow(
                      item: items[i],
                      isBusy: _isBusy('flow:${items[i].id}'),
                      onApprove: () => _runMutation(
                        'flow:${items[i].id}',
                        () => ref
                            .read(onCallActionsProvider)
                            .approveFlowPromotion(items[i].id),
                        successMessage: 'Approved ${items[i].promotionId}',
                      ),
                      onReject: () => _runMutation(
                        'flow:${items[i].id}',
                        () => ref
                            .read(onCallActionsProvider)
                            .rejectFlowPromotion(items[i].id),
                        successMessage: 'Rejected ${items[i].promotionId}',
                      ),
                      onExecute: () => _runMutation(
                        'flow:${items[i].id}',
                        () => ref
                            .read(onCallActionsProvider)
                            .executeFlowPromotion(items[i].id),
                        successMessage:
                            'Queued execution for '
                            '${items[i].promotionId}',
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
          if (accessReviewsEffective) ...<Widget>[
            const Divider(height: 24),
            Text(
              'Group Access Requests',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            accessRequestsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: LoadingView(),
              ),
              error: (error, stackTrace) => OnCallInlineError(
                failure: toOnCallFailure(error, stackTrace),
                onRetry: () => ref.invalidate(groupAccessRequestsProvider),
              ),
              data: (items) {
                if (items.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('No pending group access requests.'),
                  );
                }
                return Column(
                  children: <Widget>[
                    for (var i = 0; i < items.length; i++) ...<Widget>[
                      if (i > 0) const Divider(height: 16),
                      _AccessRequestRow(
                        item: items[i],
                        isBusy: _isBusy('access:${items[i].id}'),
                        onApprove: () => _runMutation(
                          'access:${items[i].id}',
                          () => ref
                              .read(onCallActionsProvider)
                              .approveAccessRequest(items[i].id),
                          successMessage:
                              'Approved access request '
                              '#${items[i].id}',
                        ),
                        onDeny: () => _runMutation(
                          'access:${items[i].id}',
                          () => ref
                              .read(onCallActionsProvider)
                              .denyAccessRequest(items[i].id),
                          successMessage:
                              'Denied access request '
                              '#${items[i].id}',
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAlertingCard(
    BuildContext context, {
    required bool webhooksEffective,
    required AsyncValue<List<AlertConfiguration>> alertConfigsAsync,
    required AsyncValue<List<NotificationRule>> notificationRulesAsync,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return OnCallSectionCard(
      title: 'Alert Destinations & Notification Rules',
      icon: Icons.notifications_none_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            key: const Key('killKrillNoticeBanner'),
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.secondaryContainer.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  Icons.info_outline,
                  size: 18,
                  color: scheme.onSecondaryContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Live alert firing, ack, and silences live in KillKrill. '
                    'Elder shows configured destinations and routing rules only.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (!webhooksEffective) ...<Widget>[
            const SizedBox(height: 12),
            Text(
              'Webhook alerting module is not enabled for this tenant.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ] else ...<Widget>[
            const SizedBox(height: 16),
            Text(
              'Alert Destinations',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            alertConfigsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: LoadingView(),
              ),
              error: (error, stackTrace) => OnCallInlineError(
                failure: toOnCallFailure(error, stackTrace),
                onRetry: () => ref.invalidate(alertConfigurationsProvider),
              ),
              data: (configs) {
                if (configs.isEmpty) {
                  return const Text('No alert destinations configured.');
                }
                return Column(
                  children: <Widget>[
                    for (var i = 0; i < configs.length; i++) ...<Widget>[
                      if (i > 0) const Divider(height: 12),
                      _AlertConfigRow(config: configs[i]),
                    ],
                  ],
                );
              },
            ),
            const Divider(height: 24),
            Text(
              'Notification Rules',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            notificationRulesAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: LoadingView(),
              ),
              error: (error, stackTrace) => OnCallInlineError(
                failure: toOnCallFailure(error, stackTrace),
                onRetry: () => ref.invalidate(notificationRulesProvider),
              ),
              data: (rules) {
                if (rules.isEmpty) {
                  return const Text('No notification rules configured.');
                }
                return Column(
                  children: <Widget>[
                    for (var i = 0; i < rules.length; i++) ...<Widget>[
                      if (i > 0) const Divider(height: 12),
                      _NotificationRuleRow(rule: rules[i]),
                    ],
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _IncidentTile extends StatelessWidget {
  const _IncidentTile({
    required this.issue,
    required this.now,
    required this.colorScheme,
    required this.onTap,
    required this.onAskAi,
  });

  final ElderIssue issue;
  final DateTime now;
  final ColorScheme colorScheme;
  final VoidCallback onTap;
  final VoidCallback onAskAi;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final priorityStyle = OnCallFormatting.priorityColors(
      issue.priority,
      colorScheme,
    );
    final slaBreachAt = issue.slaBreachAt;
    final slaBreached = slaBreachAt != null && !slaBreachAt.isAfter(now);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: InkWell(
            key: Key('incidentTile_${issue.id}'),
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: <Widget>[
                      OnCallStatusBadge(
                        label: issue.priority.toUpperCase(),
                        background: priorityStyle.background,
                        foreground: priorityStyle.foreground,
                      ),
                      OnCallStatusBadge(
                        label: OnCallFormatting.humanizeSlug(issue.status),
                      ),
                      if (slaBreachAt != null)
                        OnCallStatusBadge(
                          label: OnCallFormatting.formatSlaLabel(
                            slaBreachAt,
                            now,
                          ),
                          icon: Icons.timer_outlined,
                          background: slaBreached
                              ? ElderColors.red600.withValues(alpha: 0.22)
                              : ElderColors.amber600.withValues(alpha: 0.22),
                          foreground: slaBreached
                              ? ElderColors.red400
                              : ElderColors.amber300,
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '#${issue.id} ${issue.title}',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        IconButton(
          key: Key('askAiIncident_${issue.id}'),
          tooltip: 'Ask AI',
          onPressed: onAskAi,
          icon: const Icon(Icons.auto_awesome),
        ),
      ],
    );
  }
}

class _RotationRow extends StatelessWidget {
  const _RotationRow({required this.rotation, required this.onTap});

  final OnCallRotationStatus rotation;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final current = rotation.currentOncall;
    return InkWell(
      key: Key('rotationRow_${rotation.id}'),
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          rotation.name,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (current != null && current.isOverride) ...<Widget>[
                        const SizedBox(width: 8),
                        const Chip(
                          label: Text('Override'),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  if (current != null) ...<Widget>[
                    Text(
                      current.identityEmail != null &&
                              current.identityEmail!.trim().isNotEmpty
                          ? '${current.identityName} (${current.identityEmail})'
                          : current.identityName,
                      style: theme.textTheme.bodyMedium,
                    ),
                    if (current.shiftEnd != null) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        'Shift ends '
                        '${OnCallFormatting.formatUtcDateTime(current.shiftEnd!)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ] else
                    Text(
                      'No active responder scheduled',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}

class _StreamApprovalRow extends StatelessWidget {
  const _StreamApprovalRow({
    required this.item,
    required this.isBusy,
    required this.onApprove,
    required this.onReject,
  });

  final StreamApprovalItem item;
  final bool isBusy;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          item.playbookName,
          style: theme.textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Requested by ${item.requestedBy}'
          '${item.pausedAt != null ? ' • Paused ${OnCallFormatting.formatUtcDateTime(item.pausedAt!)}' : ''}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: <Widget>[
            FilledButton(
              key: Key('approveStream_${item.executionId}'),
              onPressed: isBusy ? null : onApprove,
              child: const Text('Approve'),
            ),
            OutlinedButton(
              key: Key('rejectStream_${item.executionId}'),
              onPressed: isBusy ? null : onReject,
              child: const Text('Reject'),
            ),
          ],
        ),
      ],
    );
  }
}

class _FlowPromotionRow extends StatelessWidget {
  const _FlowPromotionRow({
    required this.item,
    required this.isBusy,
    required this.onApprove,
    required this.onReject,
    required this.onExecute,
  });

  final FlowPromotionItem item;
  final bool isBusy;
  final VoidCallback onApprove;
  final VoidCallback onReject;
  final VoidCallback onExecute;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final commit = item.sourceCommit;
    final shortSha = commit == null || commit.length <= 8
        ? commit
        : commit.substring(0, 8);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Text(
              '${item.promotionId} (#${item.id})',
              style: theme.textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            OnCallStatusBadge(
              label: OnCallFormatting.humanizeSlug(item.status),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          'Flow #${item.flowId}: Stage ${item.sourceStageId} -> '
          'Stage ${item.targetStageId}'
          '${shortSha != null ? ' • $shortSha' : ''}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: <Widget>[
            if (item.status == 'pending') ...<Widget>[
              FilledButton(
                key: Key('approveFlow_${item.id}'),
                onPressed: isBusy ? null : onApprove,
                child: const Text('Approve'),
              ),
              OutlinedButton(
                key: Key('rejectFlow_${item.id}'),
                onPressed: isBusy ? null : onReject,
                child: const Text('Reject'),
              ),
            ],
            if (item.status == 'approved')
              FeatureGate(
                flag: 'elder.mobile-beta-actions',
                child: FilledButton.tonal(
                  key: Key('executeFlow_${item.id}'),
                  onPressed: isBusy ? null : onExecute,
                  child: const Text('Execute'),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _AccessRequestRow extends StatelessWidget {
  const _AccessRequestRow({
    required this.item,
    required this.isBusy,
    required this.onApprove,
    required this.onDeny,
  });

  final GroupAccessRequestItem item;
  final bool isBusy;
  final VoidCallback onApprove;
  final VoidCallback onDeny;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final requester =
        item.requesterName ??
        item.requesterEmail ??
        'User #${item.requesterId}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          item.groupName ?? 'Group #${item.groupId}',
          style: theme.textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          item.requesterEmail != null && item.requesterName != null
              ? '$requester (${item.requesterEmail})'
              : requester,
          style: theme.textTheme.bodySmall,
        ),
        if (item.reason != null && item.reason!.trim().isNotEmpty) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            item.reason!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: <Widget>[
            FilledButton(
              key: Key('approveAccess_${item.id}'),
              onPressed: isBusy ? null : onApprove,
              child: const Text('Approve'),
            ),
            OutlinedButton(
              key: Key('denyAccess_${item.id}'),
              onPressed: isBusy ? null : onDeny,
              child: const Text('Deny'),
            ),
          ],
        ),
      ],
    );
  }
}

class _AlertConfigRow extends StatelessWidget {
  const _AlertConfigRow({required this.config});

  final AlertConfiguration config;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                config.name,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: <Widget>[
                  OnCallStatusBadge(
                    label: config.destinationType.toUpperCase(),
                  ),
                  OnCallStatusBadge(
                    label: config.enabled ? 'Enabled' : 'Disabled',
                    foreground: config.enabled
                        ? ElderColors.green400
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _NotificationRuleRow extends StatelessWidget {
  const _NotificationRuleRow({required this.rule});

  final NotificationRule rule;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          rule.name,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: <Widget>[
            if (rule.channel != null && rule.channel!.isNotEmpty)
              OnCallStatusBadge(label: rule.channel!.toUpperCase()),
            OnCallStatusBadge(
              label: rule.enabled ? 'Enabled' : 'Disabled',
              foreground: rule.enabled
                  ? ElderColors.green400
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
        if (rule.events.isNotEmpty) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            'Events: ${rule.events.join(', ')}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

class _PlaybookCommentDialog extends StatefulWidget {
  const _PlaybookCommentDialog({
    required this.title,
    required this.playbookName,
    required this.fieldKey,
    required this.confirmButtonKey,
    required this.fieldLabel,
    required this.confirmLabel,
    required this.requireNonEmpty,
    this.subtitle,
  });

  final String title;
  final String playbookName;
  final String? subtitle;
  final Key fieldKey;
  final Key confirmButtonKey;
  final String fieldLabel;
  final String confirmLabel;
  final bool requireNonEmpty;

  @override
  State<_PlaybookCommentDialog> createState() => _PlaybookCommentDialogState();
}

class _PlaybookCommentDialogState extends State<_PlaybookCommentDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  widget.playbookName,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                if (widget.subtitle != null) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    widget.subtitle!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: 12),
                TextFormField(
                  key: widget.fieldKey,
                  controller: _controller,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: widget.fieldLabel,
                    border: const OutlineInputBorder(),
                  ),
                  validator: widget.requireNonEmpty
                      ? (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Rejection comment is required';
                          }
                          return null;
                        }
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: widget.confirmButtonKey,
          onPressed: () {
            if (!_formKey.currentState!.validate()) {
              return;
            }
            Navigator.of(context).pop(_controller.text.trim());
          },
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
