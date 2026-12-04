import 'dart:async' show unawaited;
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_libs/flutter_libs.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';

final DateFormat _utcDateFormat = DateFormat("yyyy-MM-dd HH:mm 'UTC'");
const JsonEncoder _prettyJsonEncoder = JsonEncoder.withIndent('  ');

/// Navigates to [location] via the active [GoRouter], optionally passing [extra].
///
/// Fails loudly with a `GoError` when no [GoRouter] is present in [context].
void navigateToLookupRoute(
  BuildContext context,
  String location, {
  Object? extra,
}) {
  unawaited(GoRouter.of(context).push(location, extra: extra));
}

/// Returns a back-to-Lookup [IconButton] when [GoRouter] cannot pop further,
/// keeping deep-linked detail screens connected to `/lookup`.
Widget? buildLookupLeadingBackButton(BuildContext context) {
  final router = GoRouter.maybeOf(context);
  if (router == null || router.canPop()) {
    return null;
  }
  return IconButton(
    tooltip: 'Back to Lookup',
    icon: const Icon(Icons.arrow_back),
    onPressed: () => router.go('/lookup'),
  );
}

/// Builds the `/ai?q=...` route URI with [question] URL-encoded in the `q`
/// query parameter.
String buildAskAiRoute(String question) {
  return Uri(
    path: '/ai',
    queryParameters: <String, String>{'q': question},
  ).toString();
}

/// Action button launching Elder's AI Copilot (`/ai?q=...`) pre-filled with a
/// contextual question for the currently viewed resource.
class AskElderAiButton extends StatelessWidget {
  /// Creates an [AskElderAiButton] that navigates to `/ai` with [question].
  const AskElderAiButton({
    required this.question,
    this.compact = false,
    super.key,
  });

  /// Contextual prompt pre-filled in the AI Copilot composer.
  final String question;

  /// When `true`, renders a more compact button suitable for toolbars or dense cards.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return FilledButton.tonalIcon(
      onPressed: () =>
          navigateToLookupRoute(context, buildAskAiRoute(question)),
      icon: Icon(Icons.auto_awesome, size: compact ? 16 : 18),
      label: const Text('Ask Elder AI'),
    );
  }
}

/// Compact pill badge displaying a short status, runtime, or category label.
class LookupBadge extends StatelessWidget {
  /// Creates a [LookupBadge] with [label] and optional custom colors.
  const LookupBadge({
    required this.label,
    this.backgroundColor,
    this.foregroundColor,
    super.key,
  });

  /// Text shown inside the pill badge.
  final String label;

  /// Optional fill color; defaults to `colorScheme.surfaceContainerHighest`.
  final Color? backgroundColor;

  /// Optional text color; defaults to `colorScheme.onSurfaceVariant`.
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = backgroundColor ?? scheme.surfaceContainerHighest;
    final fg = foregroundColor ?? scheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: fg,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Color-coded badge rendering a normalized vulnerability or issue severity.
class SeverityBadge extends StatelessWidget {
  /// Creates a [SeverityBadge] for [severity] (`critical`, `high`, `medium`, `low`).
  const SeverityBadge({required this.severity, super.key});

  /// Normalized or raw severity label.
  final String severity;

  @override
  Widget build(BuildContext context) {
    final normalized = severity.trim().toLowerCase();
    final scheme = Theme.of(context).colorScheme;
    final (Color bg, Color fg) = switch (normalized) {
      'critical' => (scheme.error, scheme.onError),
      'high' => (ElderColors.amber600, ElderColors.white),
      'medium' => (scheme.tertiaryContainer, scheme.onTertiaryContainer),
      'low' => (scheme.secondaryContainer, scheme.onSecondaryContainer),
      _ => (scheme.surfaceContainerHighest, scheme.onSurfaceVariant),
    };
    return LookupBadge(
      label: normalized.toUpperCase(),
      backgroundColor: bg,
      foregroundColor: fg,
    );
  }
}

/// Consistent section card with a title header, optional trailing widget, and
/// padded column body.
class LookupSectionCard extends StatelessWidget {
  /// Creates a [LookupSectionCard] grouping related resource details.
  const LookupSectionCard({
    required this.title,
    required this.children,
    this.trailing,
    super.key,
  });

  /// Section header title.
  final String title;

  /// Optional widget rendered at the trailing end of the header row.
  final Widget? trailing;

  /// Vertical content widgets rendered inside the card body.
  final List<Widget> children;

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
            if (trailing == null)
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              )
            else
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    trailing!,
                  ],
                ),
              ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// Labeled metadata row displaying [label] paired with selectable [value] or a
/// tappable link callback.
class LookupKeyValueRow extends StatelessWidget {
  /// Creates a [LookupKeyValueRow] for displaying a metadata attribute.
  const LookupKeyValueRow({
    required this.label,
    required this.value,
    this.onTap,
    super.key,
  });

  /// Field name label rendered on the leading side.
  final String label;

  /// Field value string rendered on the trailing side.
  final String value;

  /// Optional tap callback making [value] interactive as a navigation link.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final valueStyle = onTap == null
        ? theme.textTheme.bodyMedium
        : theme.textTheme.bodyMedium?.copyWith(
            color: scheme.primary,
            decoration: TextDecoration.underline,
          );

    final Widget valueWidget = onTap == null
        ? SelectableText(value, style: valueStyle)
        : InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(value, style: valueStyle),
            ),
          );

    final labelWidget = Text(
      label,
      style: theme.textTheme.bodySmall?.copyWith(
        color: scheme.onSurfaceVariant,
        fontWeight: FontWeight.w600,
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 260) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                labelWidget,
                const SizedBox(height: 2),
                valueWidget,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(width: 132, child: labelWidget),
              const SizedBox(width: 8),
              Expanded(child: valueWidget),
            ],
          );
        },
      ),
    );
  }
}

/// Wrapped list of compact chips for tags, scopes, or package identifiers.
class LookupTagWrap extends StatelessWidget {
  /// Creates a [LookupTagWrap] displaying [items].
  const LookupTagWrap({required this.items, super.key});

  /// Tag or identifier strings to display as compact chips.
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        for (final item in items)
          Chip(
            label: Text(item),
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
      ],
    );
  }
}

/// Scaffold wrapper for lookup detail pages providing a back-to-Lookup
/// fallback action when deep-linked and an app-bar Refresh button bound to
/// the inner body widget.
class LookupDetailScaffold extends StatefulWidget {
  /// Creates a [LookupDetailScaffold] with [fallbackTitle] and [bodyBuilder].
  const LookupDetailScaffold({
    required this.fallbackTitle,
    required this.bodyBuilder,
    super.key,
  });

  /// Title rendered in the app bar.
  final String fallbackTitle;

  /// Builder receiving the registration callback for the body's refresh action.
  final Widget Function(void Function(VoidCallback) registerRefresh)
  bodyBuilder;

  @override
  State<LookupDetailScaffold> createState() => _LookupDetailScaffoldState();
}

class _LookupDetailScaffoldState extends State<LookupDetailScaffold> {
  VoidCallback? _refreshCallback;

  void _registerRefresh(VoidCallback callback) {
    _refreshCallback = callback;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: buildLookupLeadingBackButton(context),
        title: Text(widget.fallbackTitle),
        actions: <Widget>[
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => _refreshCallback?.call(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: widget.bodyBuilder(_registerRefresh),
    );
  }
}

/// Non-blocking inline error banner displayed when a refresh fails while cached
/// or previously loaded data remains visible.
class InlineRefreshFailureBanner extends StatelessWidget {
  /// Creates an [InlineRefreshFailureBanner] for [failure].
  const InlineRefreshFailureBanner({required this.failure, super.key});

  /// Refresh failure to display to the user.
  final Failure failure;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.error_outline, color: scheme.onErrorContainer, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              ErrorView.messageForFailure(failure),
              style: TextStyle(color: scheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}

/// Explicit failure screen rendered when a lookup route receives a malformed
/// numeric identifier rather than silently falling back to a default ID.
class InvalidRouteIdScreen extends StatelessWidget {
  /// Creates an [InvalidRouteIdScreen] reporting an invalid [rawValue] for [field].
  const InvalidRouteIdScreen({
    required this.title,
    required this.field,
    required this.rawValue,
    super.key,
  });

  /// Screen title shown in the app bar.
  final String title;

  /// Parameter name that failed validation.
  final String field;

  /// Invalid raw route parameter string.
  final String rawValue;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: buildLookupLeadingBackButton(context),
        title: Text(title),
      ),
      body: ErrorView(
        failure: ValidationFailure(field, 'Invalid $field "$rawValue"'),
      ),
    );
  }
}

/// Strips HTML tags, `<script>`/`<style>` blocks, and common entities from
/// [html] into clean multi-line readable plain text.
String stripHtmlToReadableText(String html) {
  var text = html
      .replaceAll(
        RegExp(r'<script[^>]*>[\s\S]*?</script>', caseSensitive: false),
        '',
      )
      .replaceAll(
        RegExp(r'<style[^>]*>[\s\S]*?</style>', caseSensitive: false),
        '',
      )
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(
        RegExp(
          r'</(?:p|div|h[1-6]|li|tr|blockquote|pre|section|article)>',
          caseSensitive: false,
        ),
        '\n',
      )
      .replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '• ')
      .replaceAll(RegExp(r'<[^>]+>'), ' ');

  text = text
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'");

  text = text.replaceAllMapped(RegExp(r'&#(\d+);'), (Match match) {
    final code = int.tryParse(match.group(1) ?? '');
    return code != null ? String.fromCharCode(code) : match.group(0)!;
  });

  text = text.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (Match match) {
    final code = int.tryParse(match.group(1) ?? '', radix: 16);
    return code != null ? String.fromCharCode(code) : match.group(0)!;
  });

  final lines = text
      .split('\n')
      .map((String line) => line.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
      .toList();

  final collapsed = <String>[];
  var previousEmpty = false;
  for (final line in lines) {
    if (line.isEmpty) {
      if (!previousEmpty && collapsed.isNotEmpty) {
        collapsed.add('');
      }
      previousEmpty = true;
    } else {
      collapsed.add(line);
      previousEmpty = false;
    }
  }
  while (collapsed.isNotEmpty && collapsed.last.isEmpty) {
    collapsed.removeLast();
  }
  return collapsed.join('\n');
}

/// Formats [timestamp] in deterministic UTC display format, or returns `null`
/// when [timestamp] is `null`.
String? formatLookupTimestamp(DateTime? timestamp) {
  if (timestamp == null) {
    return null;
  }
  return _utcDateFormat.format(timestamp.toUtc());
}

/// Formats arbitrary JSON-compatible metadata values into a readable string.
String formatStructuredValue(Object? value) {
  if (value == null) {
    return 'null';
  }
  if (value is Map<Object?, Object?> || value is List<Object?>) {
    return _prettyJsonEncoder.convert(value);
  }
  return value.toString();
}
