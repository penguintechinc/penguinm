import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/offline.dart';
import 'package:penguin_core/ui.dart';

import '../../core/elder_repositories.dart';
import '../../core/models/models.dart';
import 'tickets_providers.dart';
import 'tickets_widgets.dart';

/// Full-screen detail view for an Elder issue or incident reached via
/// `/tickets/:id`.
class IssueDetailScreen extends ConsumerWidget {
  /// Creates an [IssueDetailScreen] for numeric [issueId].
  const IssueDetailScreen({required this.issueId, super.key});

  /// Numeric identifier of the issue or incident to display.
  final int issueId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final issueAsync = ref.watch(issueDetailProvider(issueId));
    final isIncident = issueAsync.value?.data.isIncident ?? false;
    final title = isIncident ? 'Incident #$issueId' : 'Issue #$issueId';

    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? null
            : BackButton(onPressed: () => context.go('/tickets')),
        title: Text(title),
        actions: [
          IconButton(
            tooltip: 'Refresh issue',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              unawaited(
                ref.read(issueDetailProvider(issueId).notifier).refresh(),
              );
              unawaited(
                ref.read(issueCommentsProvider(issueId).notifier).refresh(),
              );
              ref.invalidate(issueLinksProvider(issueId));
              ref.invalidate(issueResourcesProvider(issueId));
            },
          ),
        ],
      ),
      body: IssueDetailBody(issueId: issueId),
    );
  }
}

/// Embeddable detail body for an Elder issue or incident, used both inside
/// [IssueDetailScreen] and the tablet master-detail right pane.
class IssueDetailBody extends ConsumerStatefulWidget {
  /// Creates an [IssueDetailBody] for numeric [issueId].
  const IssueDetailBody({required this.issueId, super.key});

  /// Numeric identifier of the issue or incident to render.
  final int issueId;

  @override
  ConsumerState<IssueDetailBody> createState() => _IssueDetailBodyState();
}

class _IssueDetailBodyState extends ConsumerState<IssueDetailBody> {
  final TextEditingController _commentController = TextEditingController();

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant IssueDetailBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.issueId != widget.issueId) {
      _commentController.clear();
    }
  }

  Future<void> _updateStatus(ElderIssue issue, String status) async {
    if (issue.status == status) {
      return;
    }
    final result = await ref
        .read(ticketsMutationProvider.notifier)
        .updateIssue(issue.id, status: status);
    if (!mounted) {
      return;
    }
    _handleWriteFeedback(result, successMessage: 'Updated issue #${issue.id}');
  }

  Future<void> _updatePriority(ElderIssue issue, String priority) async {
    if (issue.priority == priority) {
      return;
    }
    final result = await ref
        .read(ticketsMutationProvider.notifier)
        .updateIssue(issue.id, priority: priority);
    if (!mounted) {
      return;
    }
    _handleWriteFeedback(result, successMessage: 'Updated issue #${issue.id}');
  }

  Future<void> _submitComment(int issueId) async {
    final result = await ref
        .read(ticketsMutationProvider.notifier)
        .addComment(issueId, _commentController.text);
    if (!mounted) {
      return;
    }
    result.fold((writeResult) {
      _commentController.clear();
      if (writeResult.isQueued) {
        showTicketInfoSnackBar(context, queuedOfflineSnackMessage);
      } else {
        showTicketInfoSnackBar(context, 'Comment posted');
      }
    }, (failure) => showTicketFailureSnackBar(context, failure));
  }

  void _handleWriteFeedback<T>(
    Result<WriteResult<T>> result, {
    required String successMessage,
  }) {
    result.fold((writeResult) {
      if (writeResult.isQueued) {
        showTicketInfoSnackBar(context, queuedOfflineSnackMessage);
      } else {
        showTicketInfoSnackBar(context, successMessage);
      }
    }, (failure) => showTicketFailureSnackBar(context, failure));
  }

  @override
  Widget build(BuildContext context) {
    final detailAsync = ref.watch(issueDetailProvider(widget.issueId));
    return switch (detailAsync) {
      AsyncData(:final value) => _buildContent(context, value),
      AsyncError(:final error, :final stackTrace) => ErrorView(
        failure: error is Failure ? error : UnknownFailure(error, stackTrace),
        onRetry: () => unawaited(
          ref.read(issueDetailProvider(widget.issueId).notifier).refresh(),
        ),
      ),
      _ => const LoadingView(),
    };
  }

  Widget _buildContent(
    BuildContext context,
    CachedSnapshot<ElderIssue> snapshot,
  ) {
    final issue = snapshot.data;
    final clock = ref.watch(clockProvider);
    final isMutating = ref.watch(ticketsMutationProvider);
    final commentsAsync = ref.watch(issueCommentsProvider(widget.issueId));
    final linksAsync = ref.watch(issueLinksProvider(widget.issueId));
    final resourcesAsync = ref.watch(issueResourcesProvider(widget.issueId));

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _IssueHeaderCard(issue: issue, snapshot: snapshot, clock: clock),
          const SizedBox(height: 12),
          AskElderAiBar(
            actions: <AskElderAiAction>[
              AskElderAiAction(
                label: 'Summarize & triage',
                prompt:
                    'Summarize and triage issue #${issue.id}: ${issue.title} '
                    '(status: ${issue.status}, priority: ${issue.priority})',
                icon: Icons.summarize_outlined,
              ),
              AskElderAiAction(
                label: 'Blast radius & on-call',
                prompt:
                    'Assess blast radius and check current on-call for issue '
                    '#${issue.id}: ${issue.title}',
                icon: Icons.radar_outlined,
              ),
              AskElderAiAction(
                label: 'Related vulns',
                prompt:
                    'Find related vulnerabilities for issue #${issue.id}: '
                    '${issue.title}',
                icon: Icons.security_outlined,
              ),
            ],
          ),
          const SizedBox(height: 12),
          _IssueQuickUpdatesCard(
            issue: issue,
            isMutating: isMutating,
            onSelectStatus: (status) => unawaited(_updateStatus(issue, status)),
            onSelectPriority: (priority) =>
                unawaited(_updatePriority(issue, priority)),
          ),
          const SizedBox(height: 12),
          _LinkedEntitiesAndResourcesSection(
            issueId: issue.id,
            linksAsync: linksAsync,
            resourcesAsync: resourcesAsync,
            onRetryLinks: () => ref.invalidate(issueLinksProvider(issue.id)),
            onRetryResources: () =>
                ref.invalidate(issueResourcesProvider(issue.id)),
          ),
          const SizedBox(height: 12),
          _CommentsSection(
            issueId: issue.id,
            commentsAsync: commentsAsync,
            clock: clock,
            commentController: _commentController,
            isMutating: isMutating,
            onSubmit: () => unawaited(_submitComment(issue.id)),
            onRetry: () => unawaited(
              ref.read(issueCommentsProvider(issue.id).notifier).refresh(),
            ),
          ),
        ],
      ),
    );
  }
}

class _IssueHeaderCard extends StatelessWidget {
  const _IssueHeaderCard({
    required this.issue,
    required this.snapshot,
    required this.clock,
  });

  final ElderIssue issue;
  final CachedSnapshot<ElderIssue> snapshot;
  final Clock clock;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Chip(
                  avatar: Icon(
                    issue.isIncident
                        ? Icons.local_fire_department
                        : Icons.bug_report_outlined,
                    size: 16,
                    color: issue.isIncident
                        ? colors.onErrorContainer
                        : colors.onSecondaryContainer,
                  ),
                  label: Text(
                    issue.isIncident ? 'Incident' : 'Issue',
                    style: TextStyle(
                      color: issue.isIncident
                          ? colors.onErrorContainer
                          : colors.onSecondaryContainer,
                    ),
                  ),
                  backgroundColor: issue.isIncident
                      ? colors.errorContainer
                      : colors.secondaryContainer,
                  visualDensity: VisualDensity.compact,
                  side: BorderSide.none,
                ),
                TicketStatusBadge(status: issue.status),
                TicketPriorityBadge(priority: issue.priority),
                if (issue.villageId != null && issue.villageId!.isNotEmpty)
                  Chip(
                    avatar: const Icon(Icons.tag, size: 16),
                    label: Text(issue.villageId!),
                    visualDensity: VisualDensity.compact,
                  ),
                if (issue.slaBreachAt != null)
                  TicketSlaChip(
                    slaBreachAt: issue.slaBreachAt!,
                    status: issue.status,
                    clock: clock,
                  ),
                if (snapshot.fromCache)
                  StaleDataChip(fetchedAt: snapshot.fetchedAt, clock: clock),
              ],
            ),
            const SizedBox(height: 12),
            Text(issue.title, style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              'Type: ${formatTicketEnumLabel(issue.issueType)}'
              '${issue.category != null ? ' • Category: ${issue.category}' : ''}'
              '${issue.assigneeId != null ? ' • Assignee #${issue.assigneeId}' : ''}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (issue.description != null &&
                issue.description!.trim().isNotEmpty) ...[
              const Divider(height: 24),
              Text(issue.description!, style: theme.textTheme.bodyMedium),
            ],
          ],
        ),
      ),
    );
  }
}

class _IssueQuickUpdatesCard extends StatelessWidget {
  const _IssueQuickUpdatesCard({
    required this.issue,
    required this.isMutating,
    required this.onSelectStatus,
    required this.onSelectPriority,
  });

  final ElderIssue issue;
  final bool isMutating;
  final ValueChanged<String> onSelectStatus;
  final ValueChanged<String> onSelectPriority;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Quick Updates', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            Text('Status', style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final status in issueStatusValues)
                  ChoiceChip(
                    key: ValueKey<String>('issue-status-chip-$status'),
                    label: Text(formatTicketEnumLabel(status)),
                    selected: issue.status == status,
                    onSelected: isMutating
                        ? null
                        : (_) => onSelectStatus(status),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text('Priority', style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final priority in ticketPriorityValues)
                  ChoiceChip(
                    key: ValueKey<String>('issue-priority-chip-$priority'),
                    label: Text(formatTicketEnumLabel(priority)),
                    selected: issue.priority == priority,
                    onSelected: isMutating
                        ? null
                        : (_) => onSelectPriority(priority),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LinkedEntitiesAndResourcesSection extends StatelessWidget {
  const _LinkedEntitiesAndResourcesSection({
    required this.issueId,
    required this.linksAsync,
    required this.resourcesAsync,
    required this.onRetryLinks,
    required this.onRetryResources,
  });

  final int issueId;
  final AsyncValue<List<ElderIssueLink>> linksAsync;
  final AsyncValue<List<ElderIssueResourceLink>> resourcesAsync;
  final VoidCallback onRetryLinks;
  final VoidCallback onRetryResources;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Linked Entities & Resources',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            Text('Entities', style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
            switch (linksAsync) {
              AsyncData(:final value) =>
                value.isEmpty
                    ? Text(
                        'No linked entities',
                        style: theme.textTheme.bodySmall,
                      )
                    : Column(
                        children: [
                          for (final link in value)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.dns_outlined),
                              title: Text(
                                link.entityName ?? 'Entity #${link.entityId}',
                              ),
                              subtitle: Text('Entity #${link.entityId}'),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () =>
                                  context.go('/lookup/entity/${link.entityId}'),
                            ),
                        ],
                      ),
              AsyncError(:final error, :final stackTrace) => _InlineRetryError(
                failure: error is Failure
                    ? error
                    : UnknownFailure(error, stackTrace),
                onRetry: onRetryLinks,
              ),
              _ => const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(),
              ),
            },
            const Divider(height: 20),
            Text('Resources', style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
            switch (resourcesAsync) {
              AsyncData(:final value) =>
                value.isEmpty
                    ? Text(
                        'No attached resources',
                        style: theme.textTheme.bodySmall,
                      )
                    : Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final resource in value)
                            ActionChip(
                              avatar: Icon(
                                _iconForResourceType(resource.resourceType),
                                size: 16,
                              ),
                              label: Text(
                                '${formatTicketEnumLabel(resource.resourceType)} '
                                '#${resource.resourceId}',
                              ),
                              onPressed: resource.resourceType == 'entity'
                                  ? () => context.go(
                                      '/lookup/entity/${resource.resourceId}',
                                    )
                                  : null,
                            ),
                        ],
                      ),
              AsyncError(:final error, :final stackTrace) => _InlineRetryError(
                failure: error is Failure
                    ? error
                    : UnknownFailure(error, stackTrace),
                onRetry: onRetryResources,
              ),
              _ => const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(),
              ),
            },
          ],
        ),
      ),
    );
  }

  IconData _iconForResourceType(String resourceType) {
    return switch (resourceType.toLowerCase()) {
      'diagram' => Icons.account_tree_outlined,
      'document' => Icons.description_outlined,
      'service' => Icons.miscellaneous_services_outlined,
      'entity' => Icons.dns_outlined,
      _ => Icons.link,
    };
  }
}

class _CommentsSection extends StatelessWidget {
  const _CommentsSection({
    required this.issueId,
    required this.commentsAsync,
    required this.clock,
    required this.commentController,
    required this.isMutating,
    required this.onSubmit,
    required this.onRetry,
  });

  final int issueId;
  final AsyncValue<CachedSnapshot<List<ElderIssueComment>>> commentsAsync;
  final Clock clock;
  final TextEditingController commentController;
  final bool isMutating;
  final VoidCallback onSubmit;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final snapshot = commentsAsync.value;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Comments', style: theme.textTheme.titleMedium),
                if (snapshot != null && snapshot.fromCache)
                  StaleDataChip(fetchedAt: snapshot.fetchedAt, clock: clock),
              ],
            ),
            const SizedBox(height: 12),
            switch (commentsAsync) {
              AsyncData(:final value) =>
                value.data.isEmpty
                    ? Text('No comments yet', style: theme.textTheme.bodySmall)
                    : Column(
                        children: [
                          for (final comment in value.data)
                            Container(
                              width: double.infinity,
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: colors.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        comment.authorId != null
                                            ? 'Author #${comment.authorId}'
                                            : 'System',
                                        style: theme.textTheme.labelMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                      const Spacer(),
                                      Text(
                                        formatTicketTimestamp(
                                          comment.createdAt,
                                        ),
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: colors.onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(comment.content),
                                ],
                              ),
                            ),
                        ],
                      ),
              AsyncError(:final error, :final stackTrace) => _InlineRetryError(
                failure: error is Failure
                    ? error
                    : UnknownFailure(error, stackTrace),
                onRetry: onRetry,
              ),
              _ => const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(),
              ),
            },
            const Divider(height: 24),
            TextField(
              key: const ValueKey<String>('issue-comment-input'),
              controller: commentController,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Add a comment',
                hintText: 'Share triage findings or status updates...',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                key: const ValueKey<String>('issue-comment-submit'),
                onPressed: isMutating ? null : onSubmit,
                icon: const Icon(Icons.send),
                label: const Text('Post Comment'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineRetryError extends StatelessWidget {
  const _InlineRetryError({required this.failure, required this.onRetry});

  final Failure failure;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(Icons.error_outline, size: 18, color: colors.error),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            ErrorView.messageForFailure(failure),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        TextButton(onPressed: onRetry, child: const Text('Retry')),
      ],
    );
  }
}
