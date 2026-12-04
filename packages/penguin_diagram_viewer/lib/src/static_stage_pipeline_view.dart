import 'package:flutter/material.dart';
import 'package:penguin_ui/penguin_ui.dart';

import 'models.dart';

/// Read-only pipeline view displaying [FlowStageNode] stages in stage order.
///
/// Renders cards horizontally on wide layouts (>= 600dp) or vertically on
/// narrow layouts, connected by directional arrows, and shows [EmptyView] when
/// [stages] is empty.
class StaticStagePipelineView extends StatelessWidget {
  /// Creates a read-only pipeline stage view for [stages].
  ///
  /// Displays [EmptyView] with [emptyMessage] when [stages] is empty.
  const StaticStagePipelineView({
    required this.stages,
    this.emptyMessage = 'No pipeline stages configured',
    super.key,
  });

  /// Stage nodes to sort by [FlowStageNode.stageOrder] and render.
  final List<FlowStageNode> stages;

  /// Message rendered inside [EmptyView] when [stages] is empty.
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    if (stages.isEmpty) {
      return EmptyView(message: emptyMessage);
    }

    final sortedStages = FlowStageNode.sortStages(stages);
    final colorScheme = Theme.of(context).colorScheme;

    return Semantics(
      label: 'Release stage pipeline with ${sortedStages.length} stages',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availableWidth = constraints.hasBoundedWidth
              ? constraints.maxWidth
              : MediaQuery.sizeOf(context).width;
          final isWide = availableWidth >= 600;

          if (isWide) {
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(16),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  for (var i = 0; i < sortedStages.length; i++) ...[
                    if (i > 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Icon(
                          Icons.arrow_forward,
                          color: colorScheme.onSurfaceVariant,
                          semanticLabel: 'Promotes to',
                        ),
                      ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 180,
                        maxWidth: 240,
                      ),
                      child: _StageCard(stage: sortedStages[i]),
                    ),
                  ],
                ],
              ),
            );
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < sortedStages.length; i++) ...[
                  if (i > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Center(
                        child: Icon(
                          Icons.arrow_downward,
                          color: colorScheme.onSurfaceVariant,
                          semanticLabel: 'Promotes to',
                        ),
                      ),
                    ),
                  _StageCard(stage: sortedStages[i]),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _StageCard extends StatelessWidget {
  const _StageCard({required this.stage});

  final FlowStageNode stage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    final borderColor = !stage.isEnabled
        ? colorScheme.outlineVariant
        : stage.isProduction
        ? colorScheme.primary
        : colorScheme.outlineVariant;

    final cardColor = stage.isEnabled
        ? colorScheme.surfaceContainerHigh
        : colorScheme.surfaceContainerLow;

    final chips = <Widget>[
      if (stage.isProduction)
        _StageBadgeChip(
          label: 'Prod',
          backgroundColor: colorScheme.errorContainer,
          foregroundColor: colorScheme.onErrorContainer,
        ),
      if (stage.requireApproval)
        _StageBadgeChip(
          label: 'Approval',
          backgroundColor: colorScheme.tertiaryContainer,
          foregroundColor: colorScheme.onTertiaryContainer,
        ),
      if (stage.autoPromote)
        _StageBadgeChip(
          label: 'Auto',
          backgroundColor: colorScheme.primaryContainer,
          foregroundColor: colorScheme.onPrimaryContainer,
        ),
      if (!stage.isEnabled)
        _StageBadgeChip(
          label: 'Disabled',
          backgroundColor: colorScheme.surfaceContainerHighest,
          foregroundColor: colorScheme.onSurfaceVariant,
        ),
    ];

    final cardContent = Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            stage.displayName,
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (stage.branchName.isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.call_split,
                  size: 14,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    stage.branchName,
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
          if (chips.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: chips),
          ],
        ],
      ),
    );

    return Card(
      margin: EdgeInsets.zero,
      color: cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: borderColor,
          width: stage.isProduction && stage.isEnabled ? 1.5 : 1.0,
        ),
      ),
      child: stage.isEnabled
          ? cardContent
          : Opacity(opacity: 0.65, child: cardContent),
    );
  }
}

class _StageBadgeChip extends StatelessWidget {
  const _StageBadgeChip({
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    final textStyle = Theme.of(
      context,
    ).textTheme.labelSmall?.copyWith(color: foregroundColor);
    return Chip(
      label: Text(label, style: textStyle),
      backgroundColor: backgroundColor,
      side: BorderSide.none,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 4),
    );
  }
}
