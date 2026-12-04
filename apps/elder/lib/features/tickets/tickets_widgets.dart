import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';

/// SnackBar message shown when an offline mutation is persisted to `SyncQueue`.
const String queuedOfflineSnackMessage =
    'Queued offline — will sync when connected';

/// Formats a snake_case enum value (`in_progress`) into a readable label
/// (`In Progress`) for chips and badges.
String formatTicketEnumLabel(String value) {
  final parts = value
      .trim()
      .split('_')
      .where((part) => part.isNotEmpty)
      .map(
        (part) => part.length == 1
            ? part.toUpperCase()
            : '${part[0].toUpperCase()}${part.substring(1).toLowerCase()}',
      );
  final joined = parts.join(' ');
  return joined.isEmpty ? value : joined;
}

/// Formats an optional [DateTime] into a compact UTC timestamp label.
String formatTicketTimestamp(DateTime? timestamp) {
  if (timestamp == null) {
    return 'Unknown time';
  }
  return DateFormat('MMM d, HH:mm').format(timestamp.toUtc());
}

/// Formats a relative duration into a compact `Nd Nh` / `Nh Nm` / `Nm` string.
String formatCompactDuration(Duration duration) {
  final abs = duration.abs();
  if (abs.inDays >= 1) {
    final hours = abs.inHours % 24;
    return hours > 0 ? '${abs.inDays}d ${hours}h' : '${abs.inDays}d';
  }
  if (abs.inHours >= 1) {
    final minutes = abs.inMinutes % 60;
    return minutes > 0 ? '${abs.inHours}h ${minutes}m' : '${abs.inHours}h';
  }
  final minutes = abs.inMinutes < 1 ? 1 : abs.inMinutes;
  return '${minutes}m';
}

/// Builds a [Uri] targeting `/ai` with a prefilled `q` query parameter.
String buildAskAiRoute(String prompt) {
  return Uri(
    path: '/ai',
    queryParameters: <String, String>{'q': prompt},
  ).toString();
}

/// Shows a user-safe feedback SnackBar for a failed ticket operation.
void showTicketFailureSnackBar(BuildContext context, Failure failure) {
  final message = failure is ValidationFailure
      ? failure.message
      : ErrorView.messageForFailure(failure);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Shows an informational SnackBar on the active [ScaffoldMessenger].
void showTicketInfoSnackBar(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Compact Material 3 pill badge displaying a ticket status.
class TicketStatusBadge extends StatelessWidget {
  /// Creates a [TicketStatusBadge] for [status].
  const TicketStatusBadge({required this.status, super.key});

  /// Normalized lowercase status string (e.g. `open`, `in_progress`, `resolved`).
  final String status;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (bg, fg) = switch (status) {
      'open' || 'new' => (colors.primaryContainer, colors.onPrimaryContainer),
      'in_progress' ||
      'pending' ||
      'on_hold' => (colors.secondaryContainer, colors.onSecondaryContainer),
      'resolved' => (colors.tertiaryContainer, colors.onTertiaryContainer),
      'closed' => (colors.surfaceContainerHighest, colors.onSurfaceVariant),
      _ => (colors.surfaceContainerHigh, colors.onSurface),
    };
    return _PillBadge(
      label: formatTicketEnumLabel(status),
      backgroundColor: bg,
      foregroundColor: fg,
    );
  }
}

/// Compact Material 3 pill badge displaying a ticket priority.
class TicketPriorityBadge extends StatelessWidget {
  /// Creates a [TicketPriorityBadge] for [priority].
  const TicketPriorityBadge({required this.priority, super.key});

  /// Normalized lowercase priority string (`critical`, `urgent`, `high`, `medium`, `low`).
  final String priority;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (bg, fg) = switch (priority) {
      'critical' ||
      'urgent' => (colors.errorContainer, colors.onErrorContainer),
      'high' => (colors.secondaryContainer, colors.onSecondaryContainer),
      'medium' => (colors.primaryContainer, colors.onPrimaryContainer),
      _ => (colors.surfaceContainerHighest, colors.onSurfaceVariant),
    };
    return _PillBadge(
      label: formatTicketEnumLabel(priority),
      backgroundColor: bg,
      foregroundColor: fg,
    );
  }
}

/// Compact Material 3 pill badge showing SLA countdown or breach state.
class TicketSlaChip extends StatelessWidget {
  /// Creates a [TicketSlaChip] comparing [slaBreachAt] against [clock].
  const TicketSlaChip({
    required this.slaBreachAt,
    required this.status,
    this.clock = const SystemClock(),
    super.key,
  });

  /// Target SLA breach timestamp.
  final DateTime slaBreachAt;

  /// Current ticket status (`resolved` / `closed` stops breach countdown).
  final String status;

  /// Injectable clock used to compute deterministic SLA countdowns.
  final Clock clock;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final now = clock.now().toUtc();
    final target = slaBreachAt.toUtc();
    final isClosed = status == 'resolved' || status == 'closed';
    final diff = target.difference(now);

    final String label;
    final Color bg;
    final Color fg;
    final IconData icon;

    if (isClosed) {
      label = 'SLA Closed';
      bg = colors.surfaceContainerHighest;
      fg = colors.onSurfaceVariant;
      icon = Icons.check_circle_outline;
    } else if (diff.isNegative) {
      label = 'SLA Breached (${formatCompactDuration(diff)} ago)';
      bg = colors.errorContainer;
      fg = colors.onErrorContainer;
      icon = Icons.warning_amber_rounded;
    } else {
      label = 'SLA in ${formatCompactDuration(diff)}';
      bg = colors.tertiaryContainer;
      fg = colors.onTertiaryContainer;
      icon = Icons.timer_outlined;
    }

    return Chip(
      avatar: Icon(icon, size: 16, color: fg),
      backgroundColor: bg,
      label: Text(label, style: TextStyle(color: fg)),
      visualDensity: VisualDensity.compact,
      side: BorderSide.none,
    );
  }
}

/// One-tap prompt descriptor rendered inside [AskElderAiBar].
@immutable
class AskElderAiAction {
  /// Creates an [AskElderAiAction] with chip [label], [prompt], and [icon].
  const AskElderAiAction({
    required this.label,
    required this.prompt,
    this.icon = Icons.auto_awesome,
  });

  /// Concise chip label shown in the UI.
  final String label;

  /// Full prefilled prompt passed as `?q=` to `/ai`.
  final String prompt;

  /// Leading icon displayed on the action chip.
  final IconData icon;
}

/// Prominent action bar offering one-tap "Ask Elder AI" queries that open `/ai`
/// with a prefilled `?q=` parameter.
class AskElderAiBar extends StatelessWidget {
  /// Creates an [AskElderAiBar] displaying [actions].
  const AskElderAiBar({required this.actions, super.key});

  /// Prompt actions rendered as one-tap chips.
  final List<AskElderAiAction> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      color: colors.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.primary.withValues(alpha: 0.4)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome, size: 18, color: colors.primary),
                const SizedBox(width: 8),
                Text(
                  'Ask Elder AI',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final action in actions)
                  ActionChip(
                    avatar: Icon(action.icon, size: 16),
                    label: Text(action.label),
                    onPressed: () => context.go(buildAskAiRoute(action.prompt)),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PillBadge extends StatelessWidget {
  const _PillBadge({
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: foregroundColor,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
