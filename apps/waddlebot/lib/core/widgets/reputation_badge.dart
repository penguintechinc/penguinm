import 'package:flutter/material.dart';

import '../models/reputation.dart';

/// Pill badge displaying a member's FICO-style reputation score (300–850),
/// tier label, and optional soft/hard ban floor warning indicator.
class ReputationBadge extends StatelessWidget {
  /// Creates a [ReputationBadge].
  const ReputationBadge({
    required this.score,
    this.tierLabel,
    this.belowSoftBanFloor = false,
    this.belowHardBanFloor = false,
    super.key,
  });

  /// Numeric reputation score (300–850).
  final int score;

  /// Optional explicit tier label; derived via [ReputationScore.fromScore] if
  /// omitted.
  final String? tierLabel;

  /// Whether the score is below the community's soft-ban floor.
  final bool belowSoftBanFloor;

  /// Whether the score is below the community's hard-ban floor.
  final bool belowHardBanFloor;

  /// Returns the semantic color for a FICO 300–850 [score].
  static Color colorForScore(int score) {
    if (score >= 800) {
      return const Color(0xFF10B981);
    }
    if (score >= 740) {
      return const Color(0xFF22C55E);
    }
    if (score >= 670) {
      return const Color(0xFF3B82F6);
    }
    if (score >= 580) {
      return const Color(0xFFF59E0B);
    }
    return const Color(0xFFEF4444);
  }

  @override
  Widget build(BuildContext context) {
    final effectiveLabel =
        tierLabel ?? ReputationScore.fromScore(score).shortLabel;
    final color = colorForScore(score);
    final hasFloorWarning = belowSoftBanFloor || belowHardBanFloor;
    final warningText = belowHardBanFloor
        ? 'Below hard-ban floor'
        : belowSoftBanFloor
        ? 'Below soft-ban floor'
        : null;

    return Semantics(
      label:
          'Reputation $score ($effectiveLabel)'
          '${warningText != null ? ', $warningText' : ''}',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$score',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 4),
            Text(
              effectiveLabel,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (hasFloorWarning) ...[
              const SizedBox(width: 4),
              Tooltip(
                message: warningText ?? '',
                child: Icon(
                  belowHardBanFloor
                      ? Icons.gpp_bad_rounded
                      : Icons.warning_amber_rounded,
                  size: 14,
                  color: belowHardBanFloor
                      ? const Color(0xFFEF4444)
                      : const Color(0xFFF59E0B),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
