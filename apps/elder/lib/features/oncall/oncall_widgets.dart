import 'package:flutter/material.dart';
import 'package:flutter_libs/flutter_libs.dart';
import 'package:intl/intl.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';

/// Shared date/time formatting and status badge widgets for Elder On-Call
/// dashboard and rotation detail screens.
abstract final class OnCallFormatting {
  static final DateFormat _utcFormat = DateFormat('MMM d, HH:mm');

  /// Formats [dateTime] in UTC as `MMM d, HH:mm UTC` for deterministic
  /// shift and SLA timestamps.
  static String formatUtcDateTime(DateTime dateTime) {
    return '${_utcFormat.format(dateTime.toUtc())} UTC';
  }

  /// Formats a human-readable relative SLA breach badge label for [breachAt]
  /// compared against [now].
  static String formatSlaLabel(DateTime breachAt, DateTime now) {
    final diff = breachAt.difference(now);
    if (diff.isNegative || diff == Duration.zero) {
      return 'SLA breached';
    }
    if (diff.inMinutes < 60) {
      return 'SLA in ${diff.inMinutes}m';
    }
    if (diff.inHours < 24) {
      return 'SLA in ${diff.inHours}h ${diff.inMinutes % 60}m';
    }
    return 'SLA in ${diff.inDays}d';
  }

  /// Converts a lowercase underscore status or type slug into Title Case.
  static String humanizeSlug(String slug) {
    final parts = slug
        .trim()
        .split(RegExp(r'[_-]+'))
        .where((p) => p.isNotEmpty);
    return parts
        .map(
          (word) => word.length == 1
              ? word.toUpperCase()
              : '${word[0].toUpperCase()}${word.substring(1).toLowerCase()}',
        )
        .join(' ');
  }

  /// Maps a normalized Elder issue priority to its foreground and background
  /// badge colors.
  static ({Color background, Color foreground}) priorityColors(
    String priority,
    ColorScheme colorScheme,
  ) {
    return switch (priority.trim().toLowerCase()) {
      'critical' => (
        background: ElderColors.red600.withValues(alpha: 0.22),
        foreground: ElderColors.red400,
      ),
      'urgent' => (
        background: ElderColors.red500.withValues(alpha: 0.18),
        foreground: ElderColors.red400,
      ),
      'high' => (
        background: ElderColors.amber600.withValues(alpha: 0.24),
        foreground: ElderColors.amber300,
      ),
      _ => (
        background: colorScheme.surfaceContainerHighest,
        foreground: colorScheme.onSurfaceVariant,
      ),
    };
  }
}

/// Compact pill badge used for priority, SLA breach, and channel labels.
class OnCallStatusBadge extends StatelessWidget {
  /// Creates an [OnCallStatusBadge] with [label] and optional [background] /
  /// [foreground] colors.
  const OnCallStatusBadge({
    required this.label,
    this.background,
    this.foreground,
    this.icon,
    super.key,
  });

  /// Text rendered inside the badge.
  final String label;

  /// Optional pill fill color, defaulting to `surfaceContainerHighest`.
  final Color? background;

  /// Optional label/icon foreground color, defaulting to `onSurfaceVariant`.
  final Color? foreground;

  /// Optional leading icon.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = background ?? scheme.surfaceContainerHighest;
    final fg = foreground ?? scheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: fg.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: fg,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Section container card with consistent title, optional trailing header
/// widget, and body padding.
class OnCallSectionCard extends StatelessWidget {
  /// Creates an [OnCallSectionCard] with [title], [child], and optional
  /// [trailing] header action.
  const OnCallSectionCard({
    required this.title,
    required this.child,
    this.icon,
    this.trailing,
    super.key,
  });

  /// Section heading label.
  final String title;

  /// Optional leading icon displayed next to [title].
  final IconData? icon;

  /// Optional widget placed at the trailing edge of the section header.
  final Widget? trailing;

  /// Content rendered inside the section card.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                if (icon != null) ...<Widget>[
                  Icon(icon, size: 20, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

/// Compact inline failure notice card with a retry button for partial section
/// failures so failing endpoints never fail silently or hide healthy panels.
class OnCallInlineError extends StatelessWidget {
  /// Creates an [OnCallInlineError] displaying [failure] and [onRetry].
  const OnCallInlineError({
    required this.failure,
    required this.onRetry,
    super.key,
  });

  /// Failure returned by the section provider.
  final Failure failure;

  /// Callback invoked when the user taps Retry.
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: scheme.error.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.error_outline, color: scheme.error, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              ErrorView.messageForFailure(failure),
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: scheme.onSurface),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}
