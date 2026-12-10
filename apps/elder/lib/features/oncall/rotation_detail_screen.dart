import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_core/contracts.dart';
import 'package:penguin_core/state.dart';
import 'package:penguin_core/offline.dart';
import 'package:penguin_core/ui.dart';

import '../../core/models/models.dart';
import 'oncall_providers.dart';
import 'oncall_widgets.dart';

/// Detail view for an on-call rotation showing current responder status,
/// ordered participants, shift overrides with creation, escalation tiers,
/// and shift history metrics.
class RotationDetailScreen extends ConsumerStatefulWidget {
  /// Creates a [RotationDetailScreen] for [rotationId].
  const RotationDetailScreen({required this.rotationId, super.key});

  /// Numeric identifier of the on-call rotation to display.
  final int rotationId;

  @override
  ConsumerState<RotationDetailScreen> createState() =>
      _RotationDetailScreenState();
}

class _RotationDetailScreenState extends ConsumerState<RotationDetailScreen> {
  Future<void> _refresh() {
    return ref.read(onCallActionsProvider).refreshRotation(widget.rotationId);
  }

  Future<void> _openAddOverrideDialog(OnCallRotationDetail detail) async {
    if (detail.participants.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Add participants to this rotation before creating an override.',
          ),
        ),
      );
      return;
    }

    final clock = ref.read(clockProvider);
    final created = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => _AddOverrideDialog(
        rotationId: widget.rotationId,
        participants: detail.participants,
        currentOncall: detail.currentOncall,
        initialStart: clock.now().toUtc(),
      ),
    );
    if (created == true && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Shift override created')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final detailAsync = ref.watch(rotationDetailProvider(widget.rotationId));
    final overridesAsync = ref.watch(
      rotationOverridesProvider(widget.rotationId),
    );
    final escalationsAsync = ref.watch(
      rotationEscalationsProvider(widget.rotationId),
    );
    final historyAsync = ref.watch(rotationHistoryProvider(widget.rotationId));
    final clock = ref.watch(clockProvider);

    final title =
        detailAsync.asData?.value.data.rotation.name ??
        'Rotation #${widget.rotationId}';

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: <Widget>[
          IconButton(
            key: const Key('rotationRefreshButton'),
            tooltip: 'Refresh Rotation',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: detailAsync.when(
        loading: () => const LoadingView(),
        error: (error, stackTrace) => RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: <Widget>[
              SizedBox(
                height: 420,
                child: ErrorView(
                  failure: toOnCallFailure(error, stackTrace),
                  onRetry: _refresh,
                ),
              ),
            ],
          ),
        ),
        data: (detailSnap) {
          final detail = detailSnap.data;
          final sortedParticipants = List<OnCallParticipant>.of(
            detail.participants,
          )..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));

          return RefreshIndicator(
            onRefresh: _refresh,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isTablet = constraints.maxWidth >= 600;
                final responderBanner = _CurrentResponderBanner(
                  detail: detail,
                  fromCache: detailSnap.fromCache,
                  fetchedAt: detailSnap.fetchedAt,
                  clock: clock,
                );
                final participantsCard = _ParticipantsCard(
                  participants: sortedParticipants,
                );
                final overridesCard = _OverridesCard(
                  overridesAsync: overridesAsync,
                  canAddOverride: sortedParticipants.isNotEmpty,
                  onAddOverride: () => _openAddOverrideDialog(detail),
                  onRetry: () => ref.invalidate(
                    rotationOverridesProvider(widget.rotationId),
                  ),
                );
                final escalationsCard = _EscalationsCard(
                  escalationsAsync: escalationsAsync,
                  onRetry: () => ref.invalidate(
                    rotationEscalationsProvider(widget.rotationId),
                  ),
                );
                final historyCard = _HistoryCard(
                  historyAsync: historyAsync,
                  onRetry: () => ref.invalidate(
                    rotationHistoryProvider(widget.rotationId),
                  ),
                );

                return SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      responderBanner,
                      const SizedBox(height: 16),
                      if (isTablet)
                        Row(
                          key: const Key('rotationTabletColumns'),
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  participantsCard,
                                  const SizedBox(height: 16),
                                  escalationsCard,
                                ],
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  overridesCard,
                                  const SizedBox(height: 16),
                                  historyCard,
                                ],
                              ),
                            ),
                          ],
                        )
                      else
                        Column(
                          key: const Key('rotationPhoneColumn'),
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            participantsCard,
                            const SizedBox(height: 16),
                            overridesCard,
                            const SizedBox(height: 16),
                            escalationsCard,
                            const SizedBox(height: 16),
                            historyCard,
                          ],
                        ),
                    ],
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _CurrentResponderBanner extends StatelessWidget {
  const _CurrentResponderBanner({
    required this.detail,
    required this.fromCache,
    required this.fetchedAt,
    required this.clock,
  });

  final OnCallRotationDetail detail;
  final bool fromCache;
  final DateTime fetchedAt;
  final Clock clock;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rotation = detail.rotation;
    final current = detail.currentOncall;

    return Card(
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                OnCallStatusBadge(
                  label: OnCallFormatting.humanizeSlug(rotation.scheduleType),
                  icon: Icons.schedule,
                ),
                OnCallStatusBadge(
                  label: OnCallFormatting.humanizeSlug(rotation.scopeType),
                ),
                if (rotation.handoffTimezone != null &&
                    rotation.handoffTimezone!.isNotEmpty)
                  OnCallStatusBadge(label: rotation.handoffTimezone!),
                if (fromCache)
                  StaleDataChip(fetchedAt: fetchedAt, clock: clock),
              ],
            ),
            if (rotation.description != null &&
                rotation.description!.trim().isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                rotation.description!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            const Divider(height: 24),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  Icons.person_pin_circle_outlined,
                  color: scheme.primary,
                  size: 28,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Current On-Call Responder',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      if (current != null) ...<Widget>[
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            Text(
                              current.identityName,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (current.isOverride)
                              const Chip(
                                label: Text('Override'),
                                visualDensity: VisualDensity.compact,
                              ),
                          ],
                        ),
                        if (current.identityEmail != null &&
                            current.identityEmail!
                                .trim()
                                .isNotEmpty) ...<Widget>[
                          const SizedBox(height: 2),
                          Text(
                            current.identityEmail!,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ],
                        if (current.shiftStart != null ||
                            current.shiftEnd != null) ...<Widget>[
                          const SizedBox(height: 4),
                          Text(
                            '${current.shiftStart != null ? OnCallFormatting.formatUtcDateTime(current.shiftStart!) : 'Started'}'
                            ' -> '
                            '${current.shiftEnd != null ? OnCallFormatting.formatUtcDateTime(current.shiftEnd!) : 'Ongoing'}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                        if (current.isOverride &&
                            current.overrideReason != null &&
                            current.overrideReason!
                                .trim()
                                .isNotEmpty) ...<Widget>[
                          const SizedBox(height: 4),
                          Text(
                            'Override reason: ${current.overrideReason!}',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ] else
                        Text(
                          'No active shift responder currently scheduled.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ParticipantsCard extends StatelessWidget {
  const _ParticipantsCard({required this.participants});

  final List<OnCallParticipant> participants;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return OnCallSectionCard(
      title: 'Participants',
      icon: Icons.group_outlined,
      child: participants.isEmpty
          ? const EmptyView(message: 'No participants assigned')
          : Column(
              children: <Widget>[
                for (var i = 0; i < participants.length; i++) ...<Widget>[
                  if (i > 0) const Divider(height: 16),
                  _ParticipantTile(participant: participants[i], theme: theme),
                ],
              ],
            ),
    );
  }
}

class _ParticipantTile extends StatelessWidget {
  const _ParticipantTile({required this.participant, required this.theme});

  final OnCallParticipant participant;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final email = participant.notificationEmail ?? participant.identityEmail;
    final phone = participant.notificationPhone;
    final slack = participant.notificationSlack;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        CircleAvatar(radius: 16, child: Text('#${participant.orderIndex + 1}')),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text(
                    participant.identityName ??
                        'Identity #${participant.identityId}',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (!participant.isActive)
                    const OnCallStatusBadge(label: 'Inactive'),
                ],
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: <Widget>[
                  if (email != null && email.trim().isNotEmpty)
                    _ContactItem(icon: Icons.email_outlined, text: email),
                  if (phone != null && phone.trim().isNotEmpty)
                    _ContactItem(icon: Icons.phone_outlined, text: phone),
                  if (slack != null && slack.trim().isNotEmpty)
                    _ContactItem(icon: Icons.tag, text: slack),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ContactItem extends StatelessWidget {
  const _ContactItem({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Text(
          text,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color),
        ),
      ],
    );
  }
}

class _OverridesCard extends StatelessWidget {
  const _OverridesCard({
    required this.overridesAsync,
    required this.canAddOverride,
    required this.onAddOverride,
    required this.onRetry,
  });

  final AsyncValue<List<OnCallOverride>> overridesAsync;
  final bool canAddOverride;
  final VoidCallback onAddOverride;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return OnCallSectionCard(
      title: 'Active Overrides',
      icon: Icons.swap_horiz_rounded,
      trailing: FilledButton.tonalIcon(
        key: const Key('addOverrideButton'),
        onPressed: canAddOverride ? onAddOverride : null,
        icon: const Icon(Icons.add, size: 18),
        label: const Text('Add Override'),
      ),
      child: overridesAsync.when(
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: LoadingView(),
        ),
        error: (error, stackTrace) => OnCallInlineError(
          failure: toOnCallFailure(error, stackTrace),
          onRetry: onRetry,
        ),
        data: (overrides) {
          if (overrides.isEmpty) {
            return const Text('No active or upcoming overrides.');
          }
          return Column(
            children: <Widget>[
              for (var i = 0; i < overrides.length; i++) ...<Widget>[
                if (i > 0) const Divider(height: 16),
                _OverrideTile(overrideItem: overrides[i], theme: theme),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _OverrideTile extends StatelessWidget {
  const _OverrideTile({required this.overrideItem, required this.theme});

  final OnCallOverride overrideItem;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final originalName =
        overrideItem.originalIdentityName ??
        'Identity #${overrideItem.originalIdentityId}';
    final coverName =
        overrideItem.overrideIdentityName ??
        'Identity #${overrideItem.overrideIdentityId}';
    final startText = overrideItem.startDatetime != null
        ? OnCallFormatting.formatUtcDateTime(overrideItem.startDatetime!)
        : 'Start N/A';
    final endText = overrideItem.endDatetime != null
        ? OnCallFormatting.formatUtcDateTime(overrideItem.endDatetime!)
        : 'End N/A';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '$originalName -> $coverName',
          style: theme.textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          '$startText to $endText',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (overrideItem.reason != null &&
            overrideItem.reason!.trim().isNotEmpty) ...<Widget>[
          const SizedBox(height: 4),
          Text(overrideItem.reason!, style: theme.textTheme.bodyMedium),
        ],
      ],
    );
  }
}

class _EscalationsCard extends StatelessWidget {
  const _EscalationsCard({
    required this.escalationsAsync,
    required this.onRetry,
  });

  final AsyncValue<List<OnCallEscalation>> escalationsAsync;
  final VoidCallback onRetry;

  String _targetLabel(OnCallEscalation escalation) {
    return switch (escalation.escalationType) {
      'identity' =>
        escalation.identityName ?? 'Identity #${escalation.identityId ?? '-'}',
      'group' => escalation.groupName ?? 'Group #${escalation.groupId ?? '-'}',
      _ => OnCallFormatting.humanizeSlug(escalation.escalationType),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return OnCallSectionCard(
      title: 'Escalation Policy',
      icon: Icons.trending_up_rounded,
      child: escalationsAsync.when(
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: LoadingView(),
        ),
        error: (error, stackTrace) => OnCallInlineError(
          failure: toOnCallFailure(error, stackTrace),
          onRetry: onRetry,
        ),
        data: (tiers) {
          if (tiers.isEmpty) {
            return const Text('No escalation policy tiers configured.');
          }
          return Column(
            children: <Widget>[
              for (var i = 0; i < tiers.length; i++) ...<Widget>[
                if (i > 0) const Divider(height: 16),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        OnCallStatusBadge(label: 'Level ${tiers[i].level}'),
                        Text(
                          _targetLabel(tiers[i]),
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          'After ${tiers[i].escalationDelayMinutes} min',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    if (tiers[i].notificationChannels.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: <Widget>[
                          for (final channel in tiers[i].notificationChannels)
                            OnCallStatusBadge(label: channel.toUpperCase()),
                        ],
                      ),
                    ],
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.historyAsync, required this.onRetry});

  final AsyncValue<List<OnCallShift>> historyAsync;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return OnCallSectionCard(
      title: 'Shift History',
      icon: Icons.history_rounded,
      child: historyAsync.when(
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: LoadingView(),
        ),
        error: (error, stackTrace) => OnCallInlineError(
          failure: toOnCallFailure(error, stackTrace),
          onRetry: onRetry,
        ),
        data: (shifts) {
          if (shifts.isEmpty) {
            return const Text('No shift history recorded.');
          }
          return Column(
            children: <Widget>[
              for (var i = 0; i < shifts.length; i++) ...<Widget>[
                if (i > 0) const Divider(height: 16),
                _ShiftHistoryTile(shift: shifts[i], theme: theme),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _ShiftHistoryTile extends StatelessWidget {
  const _ShiftHistoryTile({required this.shift, required this.theme});

  final OnCallShift shift;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final start = shift.shiftStart != null
        ? OnCallFormatting.formatUtcDateTime(shift.shiftStart!)
        : 'Unknown start';
    final end = shift.shiftEnd != null
        ? OnCallFormatting.formatUtcDateTime(shift.shiftEnd!)
        : 'Ongoing';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Text(
              shift.identityName ?? 'Identity #${shift.identityId}',
              style: theme.textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            if (shift.isOverride)
              const Chip(
                label: Text('Override'),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          '$start -> $end',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: <Widget>[
            OnCallStatusBadge(
              label: '${shift.alertsReceived} alerts',
              icon: Icons.notifications_outlined,
            ),
            OnCallStatusBadge(
              label: '${shift.incidentsCreated} incidents',
              icon: Icons.warning_amber_outlined,
            ),
          ],
        ),
      ],
    );
  }
}

class _AddOverrideDialog extends ConsumerStatefulWidget {
  const _AddOverrideDialog({
    required this.rotationId,
    required this.participants,
    required this.currentOncall,
    required this.initialStart,
  });

  final int rotationId;
  final List<OnCallParticipant> participants;
  final CurrentOnCall? currentOncall;
  final DateTime initialStart;

  @override
  ConsumerState<_AddOverrideDialog> createState() => _AddOverrideDialogState();
}

class _AddOverrideDialogState extends ConsumerState<_AddOverrideDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late int _originalIdentityId;
  late int _overrideIdentityId;
  late final TextEditingController _startController;
  late final TextEditingController _endController;
  final TextEditingController _reasonController = TextEditingController();

  bool _isSubmitting = false;
  String? _submitError;

  @override
  void initState() {
    super.initState();
    final participantIds = <int>{
      for (final p in widget.participants) p.identityId,
    };
    final currentId = widget.currentOncall?.identityId;
    _originalIdentityId =
        currentId != null && participantIds.contains(currentId)
        ? currentId
        : widget.participants.first.identityId;
    _overrideIdentityId = widget.participants
        .firstWhere(
          (p) => p.identityId != _originalIdentityId,
          orElse: () => widget.participants.first,
        )
        .identityId;

    final start = DateTime.utc(
      widget.initialStart.year,
      widget.initialStart.month,
      widget.initialStart.day,
      widget.initialStart.hour,
    ).add(const Duration(hours: 1));
    final end = start.add(const Duration(hours: 24));
    _startController = TextEditingController(text: start.toIso8601String());
    _endController = TextEditingController(text: end.toIso8601String());
  }

  @override
  void dispose() {
    _startController.dispose();
    _endController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _pickDateTime(TextEditingController controller) async {
    final existing = DateTime.tryParse(controller.text.trim())?.toUtc();
    final initial = existing ?? widget.initialStart.toUtc();
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime.utc(2020),
      lastDate: DateTime.utc(2100),
    );
    if (pickedDate == null || !mounted) return;
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (pickedTime == null || !mounted) return;
    final combined = DateTime.utc(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      pickedTime.hour,
      pickedTime.minute,
    );
    controller.text = combined.toIso8601String();
  }

  String _formatFailureMessage(Failure failure) {
    if (failure is ServerFailure && failure.statusCode == 409) {
      final msg = failure.message;
      if (msg.toLowerCase().contains('overlap')) {
        return 'Schedule conflict (409): $msg';
      }
      return 'Override overlaps an existing schedule window (409): $msg';
    }
    if (failure is ValidationFailure) {
      return failure.message;
    }
    return '${ErrorView.messageForFailure(failure)} (${failure.message})';
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    setState(() => _submitError = null);
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final start = DateTime.parse(_startController.text.trim()).toUtc();
    final end = DateTime.parse(_endController.text.trim()).toUtc();
    final reason = _reasonController.text.trim();

    setState(() => _isSubmitting = true);
    try {
      final result = await ref
          .read(onCallActionsProvider)
          .createOverride(
            widget.rotationId,
            originalIdentityId: _originalIdentityId,
            overrideIdentityId: _overrideIdentityId,
            startDatetime: start,
            endDatetime: end,
            reason: reason.isEmpty ? null : reason,
          );
      if (!mounted) return;
      result.fold(
        (_) => Navigator.of(context).pop(true),
        (failure) => setState(() {
          _submitError = _formatFailureMessage(failure);
        }),
      );
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final uniqueParticipants = <int, OnCallParticipant>{
      for (final p in widget.participants) p.identityId: p,
    }.values.toList(growable: false);

    return AlertDialog(
      title: const Text('Add Shift Override'),
      content: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (_submitError != null) ...<Widget>[
                  Container(
                    key: const Key('overrideErrorBanner'),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: scheme.errorContainer.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: scheme.error),
                    ),
                    child: Text(
                      _submitError!,
                      style: TextStyle(color: scheme.onSurface),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                DropdownButtonFormField<int>(
                  key: const Key('overrideOriginalDropdown'),
                  initialValue: _originalIdentityId,
                  decoration: const InputDecoration(
                    labelText: 'Original Participant',
                    border: OutlineInputBorder(),
                  ),
                  items: <DropdownMenuItem<int>>[
                    for (final p in uniqueParticipants)
                      DropdownMenuItem<int>(
                        value: p.identityId,
                        child: Text(
                          p.identityName ?? 'Identity #${p.identityId}',
                        ),
                      ),
                  ],
                  onChanged: _isSubmitting
                      ? null
                      : (value) {
                          if (value != null) {
                            setState(() => _originalIdentityId = value);
                          }
                        },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  key: const Key('overrideReplacementDropdown'),
                  initialValue: _overrideIdentityId,
                  decoration: const InputDecoration(
                    labelText: 'Override Participant',
                    border: OutlineInputBorder(),
                  ),
                  items: <DropdownMenuItem<int>>[
                    for (final p in uniqueParticipants)
                      DropdownMenuItem<int>(
                        value: p.identityId,
                        child: Text(
                          p.identityName ?? 'Identity #${p.identityId}',
                        ),
                      ),
                  ],
                  onChanged: _isSubmitting
                      ? null
                      : (value) {
                          if (value != null) {
                            setState(() => _overrideIdentityId = value);
                          }
                        },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('overrideStartField'),
                  controller: _startController,
                  enabled: !_isSubmitting,
                  decoration: InputDecoration(
                    labelText: 'Start DateTime (ISO-8601 UTC)',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      tooltip: 'Pick start date and time',
                      onPressed: _isSubmitting
                          ? null
                          : () => _pickDateTime(_startController),
                      icon: const Icon(Icons.calendar_today_outlined),
                    ),
                  ),
                  validator: (value) {
                    if (value == null ||
                        DateTime.tryParse(value.trim()) == null) {
                      return 'Enter a valid ISO-8601 start timestamp';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('overrideEndField'),
                  controller: _endController,
                  enabled: !_isSubmitting,
                  decoration: InputDecoration(
                    labelText: 'End DateTime (ISO-8601 UTC)',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      tooltip: 'Pick end date and time',
                      onPressed: _isSubmitting
                          ? null
                          : () => _pickDateTime(_endController),
                      icon: const Icon(Icons.calendar_today_outlined),
                    ),
                  ),
                  validator: (value) {
                    final end = value == null
                        ? null
                        : DateTime.tryParse(value.trim());
                    if (end == null) {
                      return 'Enter a valid ISO-8601 end timestamp';
                    }
                    final start = DateTime.tryParse(
                      _startController.text.trim(),
                    );
                    if (start != null && !end.isAfter(start)) {
                      return 'End time must be after start time';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('overrideReasonField'),
                  controller: _reasonController,
                  enabled: !_isSubmitting,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Reason (optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _isSubmitting
              ? null
              : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('submitOverrideButton'),
          onPressed: _isSubmitting ? null : _submit,
          child: _isSubmitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Create Override'),
        ),
      ],
    );
  }
}
