import 'package:flutter/material.dart';

import '../models/chat.dart';

/// Compact or full badge displaying a [ChatPlatform] with a distinct icon,
/// color, and accessibility semantics.
class PlatformBadge extends StatelessWidget {
  /// Creates a [PlatformBadge] for [platform].
  const PlatformBadge({
    required this.platform,
    this.compact = false,
    super.key,
  });

  /// Platform represented by this badge.
  final ChatPlatform platform;

  /// When `true`, renders only the icon with a tooltip; otherwise renders icon
  /// and platform label.
  final bool compact;

  /// Returns the brand color associated with [platform].
  static Color colorFor(ChatPlatform platform) {
    return switch (platform) {
      ChatPlatform.twitch => const Color(0xFF9146FF),
      ChatPlatform.youtube => const Color(0xFFFF0000),
      ChatPlatform.discord => const Color(0xFF5865F2),
      ChatPlatform.kick => const Color(0xFF53FC18),
      ChatPlatform.waddles => const Color(0xFF00B4D8),
      ChatPlatform.slack => const Color(0xFFE01E5A),
      ChatPlatform.other => const Color(0xFF6B7280),
    };
  }

  /// Returns the icon associated with [platform].
  static IconData iconFor(ChatPlatform platform) {
    return switch (platform) {
      ChatPlatform.twitch => Icons.live_tv_rounded,
      ChatPlatform.youtube => Icons.play_circle_fill_rounded,
      ChatPlatform.discord => Icons.forum_rounded,
      ChatPlatform.kick => Icons.bolt_rounded,
      ChatPlatform.waddles => Icons.smart_toy_rounded,
      ChatPlatform.slack => Icons.tag_rounded,
      ChatPlatform.other => Icons.public_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    final color = colorFor(platform);
    final icon = iconFor(platform);

    if (compact) {
      return Semantics(
        label: platform.label,
        child: Tooltip(
          message: platform.label,
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: color.withValues(alpha: 0.45)),
            ),
            child: Icon(icon, size: 14, color: color),
          ),
        ),
      );
    }

    return Semantics(
      label: platform.label,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
            Text(
              platform.label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
