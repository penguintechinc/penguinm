import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';

import '../../../core/models/models.dart';
import '../../../core/waddlebot_providers.dart';
import 'bot_controls_helpers.dart';

/// Sub-section 1: Installed bot modules with category tags and instant
/// enable/disable switches.
class BotModulesSection extends ConsumerStatefulWidget {
  /// Creates a [BotModulesSection] for [communityId].
  const BotModulesSection({required this.communityId, super.key});

  /// Active community UUID.
  final String communityId;

  @override
  ConsumerState<BotModulesSection> createState() => _BotModulesSectionState();
}

class _BotModulesSectionState extends ConsumerState<BotModulesSection> {
  final Set<int> _pendingInstallationIds = <int>{};

  Future<void> _toggleModule(BotModule module, bool value) async {
    if (_pendingInstallationIds.contains(module.installationId)) {
      return;
    }
    setState(() {
      _pendingInstallationIds.add(module.installationId);
    });

    final repo = ref.read(waddlebotRepositoryProvider);
    final result = await repo.updateModuleConfig(
      widget.communityId,
      module.installationId,
      isEnabled: value,
    );

    if (!mounted) {
      return;
    }
    setState(() {
      _pendingInstallationIds.remove(module.installationId);
    });

    switch (result) {
      case Ok():
        ref.invalidate(botModulesProvider);
        final title = module.displayName ?? module.name ?? module.moduleId;
        showBotControlsSnackBar(
          context,
          '$title ${value ? 'enabled' : 'disabled'}.',
        );
      case Err(:final failure):
        ref.invalidate(botModulesProvider);
        showBotControlsSnackBar(
          context,
          'Failed to update module: ${failureMessage(failure)}',
          isError: true,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final modulesAsync = ref.watch(botModulesProvider);

    return modulesAsync.when(
      loading: () => const LoadingView(),
      error: (err, st) => ErrorView(
        failure: err is Failure ? err : UnknownFailure(err, st),
        onRetry: () => ref.invalidate(botModulesProvider),
      ),
      data: (modules) {
        if (modules.isEmpty) {
          return const EmptyView(message: 'No bot modules installed.');
        }

        final grouped = <String, List<BotModule>>{};
        for (final module in modules) {
          final category = (module.category?.trim().isNotEmpty ?? false)
              ? module.category!.trim()
              : 'general';
          grouped.putIfAbsent(category, () => <BotModule>[]).add(module);
        }

        final categories = grouped.keys.toList()..sort();

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final category in categories) ...[
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 8),
                child: Text(
                  category.toUpperCase(),
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              for (final module in grouped[category]!)
                _BotModuleCard(
                  module: module,
                  isPending: _pendingInstallationIds.contains(
                    module.installationId,
                  ),
                  onToggle: (value) => _toggleModule(module, value),
                ),
            ],
          ],
        );
      },
    );
  }
}

class _BotModuleCard extends StatelessWidget {
  const _BotModuleCard({
    required this.module,
    required this.isPending,
    required this.onToggle,
  });

  final BotModule module;
  final bool isPending;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final title = module.displayName ?? module.name ?? module.moduleId;
    final category = module.category;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (category != null && category.isNotEmpty)
                        Chip(
                          label: Text(category),
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                        ),
                    ],
                  ),
                  if (module.description != null &&
                      module.description!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      module.description!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Semantics(
              label: 'Toggle $title module',
              toggled: module.isEnabled,
              child: Tooltip(
                message: module.isEnabled ? 'Disable $title' : 'Enable $title',
                child: Switch(
                  value: module.isEnabled,
                  onChanged: isPending ? null : onToggle,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
