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
import '../auth/elder_modules_repository.dart';
import 'tickets_providers.dart';
import 'tickets_widgets.dart';

/// Full-screen detail view for an Elder internal helpdesk ticket reached via
/// `/tickets/helpdesk/:id`.
class HelpdeskDetailScreen extends ConsumerWidget {
  /// Creates a [HelpdeskDetailScreen] for numeric [ticketId].
  const HelpdeskDetailScreen({required this.ticketId, super.key});

  /// Numeric identifier of the helpdesk ticket to display.
  final int ticketId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(
        leading: context.canPop()
            ? null
            : BackButton(onPressed: () => context.go('/tickets')),
        title: Text('Helpdesk #$ticketId'),
        actions: [
          IconButton(
            tooltip: 'Refresh helpdesk ticket',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              ref.invalidate(helpdeskStatsProvider);
              unawaited(
                ref
                    .read(helpdeskTicketDetailProvider(ticketId).notifier)
                    .refresh(),
              );
              unawaited(
                ref.read(helpdeskMessagesProvider(ticketId).notifier).refresh(),
              );
            },
          ),
        ],
      ),
      body: HelpdeskDetailBody(ticketId: ticketId),
    );
  }
}

/// Embeddable detail body for an Elder helpdesk ticket, used both inside
/// [HelpdeskDetailScreen] and the tablet master-detail right pane.
class HelpdeskDetailBody extends ConsumerStatefulWidget {
  /// Creates a [HelpdeskDetailBody] for numeric [ticketId].
  const HelpdeskDetailBody({required this.ticketId, super.key});

  /// Numeric identifier of the helpdesk ticket to render.
  final int ticketId;

  @override
  ConsumerState<HelpdeskDetailBody> createState() => _HelpdeskDetailBodyState();
}

class _HelpdeskDetailBodyState extends ConsumerState<HelpdeskDetailBody> {
  final TextEditingController _messageController = TextEditingController();
  bool _isInternalNote = false;

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant HelpdeskDetailBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ticketId != widget.ticketId) {
      _messageController.clear();
      _isInternalNote = false;
    }
  }

  Future<void> _updateStatus(HelpdeskTicket ticket, String status) async {
    if (ticket.status == status) {
      return;
    }
    final result = await ref
        .read(ticketsMutationProvider.notifier)
        .updateHelpdeskTicket(ticket.id, status: status);
    if (!mounted) {
      return;
    }
    result.fold(
      (_) => showTicketInfoSnackBar(context, 'Updated ticket #${ticket.id}'),
      (failure) => showTicketFailureSnackBar(context, failure),
    );
  }

  Future<void> _updatePriority(HelpdeskTicket ticket, String priority) async {
    if (ticket.priority == priority) {
      return;
    }
    final result = await ref
        .read(ticketsMutationProvider.notifier)
        .updateHelpdeskTicket(ticket.id, priority: priority);
    if (!mounted) {
      return;
    }
    result.fold(
      (_) => showTicketInfoSnackBar(context, 'Updated ticket #${ticket.id}'),
      (failure) => showTicketFailureSnackBar(context, failure),
    );
  }

  Future<void> _assignTo(int ticketId, int assigneeId) async {
    final result = await ref
        .read(ticketsMutationProvider.notifier)
        .assignHelpdeskTicket(ticketId, assigneeId: assigneeId);
    if (!mounted) {
      return;
    }
    result.fold(
      (_) => showTicketInfoSnackBar(
        context,
        'Assigned ticket #$ticketId to #$assigneeId',
      ),
      (failure) => showTicketFailureSnackBar(context, failure),
    );
  }

  Future<void> _promptAssign(
    BuildContext context,
    HelpdeskTicket ticket,
  ) async {
    final selectedId = await showDialog<int>(
      context: context,
      builder: (_) => _AssignTicketDialog(
        ticketId: ticket.id,
        initialAssigneeId: ticket.assigneeId,
      ),
    );
    if (selectedId == null || !mounted) {
      return;
    }
    await _assignTo(ticket.id, selectedId);
  }

  Future<void> _submitMessage(int ticketId, int? senderId) async {
    if (senderId == null) {
      showTicketFailureSnackBar(
        context,
        const ValidationFailure(
          'sender_id',
          'Numeric user profile ID is required to send messages',
        ),
      );
      return;
    }
    final result = await ref
        .read(ticketsMutationProvider.notifier)
        .addHelpdeskMessage(
          ticketId,
          senderId: senderId,
          bodyText: _messageController.text,
          isInternal: _isInternalNote,
        );
    if (!mounted) {
      return;
    }
    result.fold((_) {
      _messageController.clear();
      showTicketInfoSnackBar(
        context,
        _isInternalNote ? 'Internal note added' : 'Reply sent',
      );
    }, (failure) => showTicketFailureSnackBar(context, failure));
  }

  @override
  Widget build(BuildContext context) {
    final detailAsync = ref.watch(
      helpdeskTicketDetailProvider(widget.ticketId),
    );
    return switch (detailAsync) {
      AsyncData(:final value) => _buildContent(context, value),
      AsyncError(:final error, :final stackTrace) => ErrorView(
        failure: error is Failure ? error : UnknownFailure(error, stackTrace),
        onRetry: () => unawaited(
          ref
              .read(helpdeskTicketDetailProvider(widget.ticketId).notifier)
              .refresh(),
        ),
      ),
      _ => const LoadingView(),
    };
  }

  Widget _buildContent(
    BuildContext context,
    CachedSnapshot<HelpdeskTicket> snapshot,
  ) {
    final ticket = snapshot.data;
    final clock = ref.watch(clockProvider);
    final isMutating = ref.watch(ticketsMutationProvider);
    final profile = ref.watch(elderUserProfileProvider);
    final currentUserId = parseProfileIntId(profile?.id);
    final statsAsync = ref.watch(helpdeskStatsProvider);
    final messagesAsync = ref.watch(helpdeskMessagesProvider(widget.ticketId));

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _HelpdeskStatsBanner(
            statsAsync: statsAsync,
            clock: clock,
            onRetry: () => ref.invalidate(helpdeskStatsProvider),
          ),
          const SizedBox(height: 12),
          _HelpdeskHeaderCard(ticket: ticket, snapshot: snapshot, clock: clock),
          const SizedBox(height: 12),
          AskElderAiBar(
            actions: <AskElderAiAction>[
              AskElderAiAction(
                label: 'Ask Elder AI',
                prompt:
                    'Summarize helpdesk ticket #${ticket.id}: ${ticket.subject} '
                    'and suggest next response',
                icon: Icons.auto_awesome,
              ),
              AskElderAiAction(
                label: 'SLA & escalation check',
                prompt:
                    'Check SLA risk and recommended team escalation for '
                    'helpdesk ticket #${ticket.id}: ${ticket.subject}',
                icon: Icons.timer_outlined,
              ),
            ],
          ),
          const SizedBox(height: 12),
          _HelpdeskControlsCard(
            ticket: ticket,
            currentUserId: currentUserId,
            isMutating: isMutating,
            onSelectStatus: (status) =>
                unawaited(_updateStatus(ticket, status)),
            onSelectPriority: (priority) =>
                unawaited(_updatePriority(ticket, priority)),
            onAssignToMe: currentUserId == null
                ? null
                : () => unawaited(_assignTo(ticket.id, currentUserId)),
            onPromptAssign: () => unawaited(_promptAssign(context, ticket)),
          ),
          const SizedBox(height: 12),
          _HelpdeskThreadSection(
            ticketId: ticket.id,
            senderId: currentUserId,
            messagesAsync: messagesAsync,
            messageController: _messageController,
            isInternalNote: _isInternalNote,
            isMutating: isMutating,
            onModeChanged: (isNote) => setState(() => _isInternalNote = isNote),
            onSubmit: () => unawaited(_submitMessage(ticket.id, currentUserId)),
            onRetry: () => unawaited(
              ref.read(helpdeskMessagesProvider(ticket.id).notifier).refresh(),
            ),
          ),
        ],
      ),
    );
  }
}

class _HelpdeskStatsBanner extends StatelessWidget {
  const _HelpdeskStatsBanner({
    required this.statsAsync,
    required this.clock,
    required this.onRetry,
  });

  final AsyncValue<CachedSnapshot<HelpdeskDashboardStats>> statsAsync;
  final Clock clock;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      color: colors.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: switch (statsAsync) {
          AsyncData(:final value) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Helpdesk SLA Stats', style: theme.textTheme.titleSmall),
                  if (value.fromCache)
                    StaleDataChip(fetchedAt: value.fetchedAt, clock: clock),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 16,
                runSpacing: 8,
                children: [
                  _StatMetric(
                    label: 'Open tickets',
                    value: '${value.data.openTickets}',
                  ),
                  _StatMetric(
                    label: 'SLA compliance',
                    value:
                        '${value.data.slaCompliancePercent.toStringAsFixed(1)}%',
                  ),
                  _StatMetric(
                    label: 'Avg resolution',
                    value: value.data.avgResolutionHours != null
                        ? '${value.data.avgResolutionHours!.toStringAsFixed(1)}h'
                        : 'N/A',
                  ),
                ],
              ),
            ],
          ),
          AsyncError(:final error, :final stackTrace) => Row(
            children: [
              Icon(Icons.error_outline, size: 18, color: colors.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  ErrorView.messageForFailure(
                    error is Failure
                        ? error
                        : UnknownFailure(error, stackTrace),
                  ),
                  style: theme.textTheme.bodySmall,
                ),
              ),
              TextButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ),
          _ => const LinearProgressIndicator(),
        },
      ),
    );
  }
}

class _StatMetric extends StatelessWidget {
  const _StatMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _HelpdeskHeaderCard extends StatelessWidget {
  const _HelpdeskHeaderCard({
    required this.ticket,
    required this.snapshot,
    required this.clock,
  });

  final HelpdeskTicket ticket;
  final CachedSnapshot<HelpdeskTicket> snapshot;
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
              children: [
                TicketStatusBadge(status: ticket.status),
                TicketPriorityBadge(priority: ticket.priority),
                Chip(
                  avatar: const Icon(Icons.forum_outlined, size: 16),
                  label: Text(formatTicketEnumLabel(ticket.channel)),
                  visualDensity: VisualDensity.compact,
                ),
                if (ticket.villageId != null && ticket.villageId!.isNotEmpty)
                  Chip(
                    avatar: const Icon(Icons.tag, size: 16),
                    label: Text(ticket.villageId!),
                    visualDensity: VisualDensity.compact,
                  ),
                if (ticket.slaBreachAt != null)
                  TicketSlaChip(
                    slaBreachAt: ticket.slaBreachAt!,
                    status: ticket.status,
                    clock: clock,
                  ),
                if (snapshot.fromCache)
                  StaleDataChip(fetchedAt: snapshot.fetchedAt, clock: clock),
              ],
            ),
            const SizedBox(height: 12),
            Text(ticket.subject, style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              '${ticket.assigneeId != null ? 'Assigned to #${ticket.assigneeId}' : 'Unassigned'}'
              '${ticket.requesterId != null ? ' • Requester #${ticket.requesterId}' : ''}'
              '${ticket.category != null ? ' • Category: ${ticket.category}' : ''}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (ticket.tags.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final tag in ticket.tags)
                    Chip(
                      label: Text(tag),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HelpdeskControlsCard extends StatelessWidget {
  const _HelpdeskControlsCard({
    required this.ticket,
    required this.currentUserId,
    required this.isMutating,
    required this.onSelectStatus,
    required this.onSelectPriority,
    required this.onAssignToMe,
    required this.onPromptAssign,
  });

  final HelpdeskTicket ticket;
  final int? currentUserId;
  final bool isMutating;
  final ValueChanged<String> onSelectStatus;
  final ValueChanged<String> onSelectPriority;
  final VoidCallback? onAssignToMe;
  final VoidCallback onPromptAssign;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Ticket Controls', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            Text('Status', style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final status in helpdeskStatusValues)
                  ChoiceChip(
                    key: ValueKey<String>('helpdesk-status-chip-$status'),
                    label: Text(formatTicketEnumLabel(status)),
                    selected: ticket.status == status,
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
                    key: ValueKey<String>('helpdesk-priority-chip-$priority'),
                    label: Text(formatTicketEnumLabel(priority)),
                    selected: ticket.priority == priority,
                    onSelected: isMutating
                        ? null
                        : (_) => onSelectPriority(priority),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text('Assignment', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (onAssignToMe != null)
                  OutlinedButton.icon(
                    key: const ValueKey<String>('helpdesk-assign-me'),
                    onPressed: isMutating ? null : onAssignToMe,
                    icon: const Icon(Icons.person_outline),
                    label: Text('Assign to me (#$currentUserId)'),
                  ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('helpdesk-assign-other'),
                  onPressed: isMutating ? null : onPromptAssign,
                  icon: const Icon(Icons.manage_accounts_outlined),
                  label: const Text('Assign...'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HelpdeskThreadSection extends StatelessWidget {
  const _HelpdeskThreadSection({
    required this.ticketId,
    required this.senderId,
    required this.messagesAsync,
    required this.messageController,
    required this.isInternalNote,
    required this.isMutating,
    required this.onModeChanged,
    required this.onSubmit,
    required this.onRetry,
  });

  final int ticketId;
  final int? senderId;
  final AsyncValue<List<HelpdeskMessage>> messagesAsync;
  final TextEditingController messageController;
  final bool isInternalNote;
  final bool isMutating;
  final ValueChanged<bool> onModeChanged;
  final VoidCallback onSubmit;
  final VoidCallback onRetry;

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
            Text('Message Thread', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            switch (messagesAsync) {
              AsyncData(:final value) =>
                value.isEmpty
                    ? Text('No messages yet', style: theme.textTheme.bodySmall)
                    : Column(
                        children: [
                          for (final message in value)
                            Container(
                              width: double.infinity,
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: message.isInternal
                                    ? colors.secondaryContainer
                                    : colors.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        message.senderId != null
                                            ? 'Sender #${message.senderId}'
                                            : 'System',
                                        style: theme.textTheme.labelMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                      Chip(
                                        label: Text(
                                          message.isInternal
                                              ? 'Internal Note'
                                              : formatTicketEnumLabel(
                                                  message.messageType,
                                                ),
                                        ),
                                        visualDensity: VisualDensity.compact,
                                      ),
                                      Text(
                                        formatTicketTimestamp(
                                          message.createdAt,
                                        ),
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: colors.onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(message.bodyText ?? '(No text content)'),
                                ],
                              ),
                            ),
                        ],
                      ),
              AsyncError(:final error, :final stackTrace) => Row(
                children: [
                  Icon(Icons.error_outline, size: 18, color: colors.error),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      ErrorView.messageForFailure(
                        error is Failure
                            ? error
                            : UnknownFailure(error, stackTrace),
                      ),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  TextButton(onPressed: onRetry, child: const Text('Retry')),
                ],
              ),
              _ => const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(),
              ),
            },
            const Divider(height: 24),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  key: const ValueKey<String>('helpdesk-mode-reply'),
                  label: const Text('Public Reply'),
                  selected: !isInternalNote,
                  onSelected: isMutating ? null : (_) => onModeChanged(false),
                ),
                ChoiceChip(
                  key: const ValueKey<String>('helpdesk-mode-note'),
                  label: const Text('Internal Note'),
                  selected: isInternalNote,
                  onSelected: isMutating ? null : (_) => onModeChanged(true),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (senderId == null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Numeric user profile ID required to post replies or notes.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.error,
                  ),
                ),
              ),
            TextField(
              key: const ValueKey<String>('helpdesk-message-input'),
              controller: messageController,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: isInternalNote ? 'Internal note' : 'Reply message',
                hintText: isInternalNote
                    ? 'Add a staff-only internal note...'
                    : 'Write a reply to the requester...',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                key: const ValueKey<String>('helpdesk-message-submit'),
                onPressed: isMutating ? null : onSubmit,
                icon: Icon(isInternalNote ? Icons.lock_outline : Icons.send),
                label: Text(isInternalNote ? 'Add Note' : 'Send Reply'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AssignTicketDialog extends StatefulWidget {
  const _AssignTicketDialog({required this.ticketId, this.initialAssigneeId});

  final int ticketId;
  final int? initialAssigneeId;

  @override
  State<_AssignTicketDialog> createState() => _AssignTicketDialogState();
}

class _AssignTicketDialogState extends State<_AssignTicketDialog> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.initialAssigneeId?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Assign Ticket #${widget.ticketId}'),
      content: TextField(
        key: const ValueKey<String>('helpdesk-assign-id-input'),
        controller: _controller,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: 'Assignee ID',
          hintText: 'Enter numeric user ID',
          errorText: _errorText,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('helpdesk-assign-confirm'),
          onPressed: () {
            final parsed = parseProfileIntId(_controller.text);
            if (parsed == null) {
              setState(() => _errorText = 'Enter a positive numeric ID');
              return;
            }
            Navigator.of(context).pop(parsed);
          },
          child: const Text('Assign'),
        ),
      ],
    );
  }
}
