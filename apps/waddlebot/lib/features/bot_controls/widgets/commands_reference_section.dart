import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';

import '../../../core/models/models.dart';
import '../../../core/waddlebot_providers.dart';
import '../../../core/widgets/platform_badge.dart';

/// Sub-section 3: Searchable bot commands reference list.
class CommandsReferenceSection extends ConsumerStatefulWidget {
  /// Creates a [CommandsReferenceSection].
  const CommandsReferenceSection({super.key});

  @override
  ConsumerState<CommandsReferenceSection> createState() =>
      _CommandsReferenceSectionState();
}

class _CommandsReferenceSectionState
    extends ConsumerState<CommandsReferenceSection> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: ref.read(commandsSearchProvider),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _matches(BotCommand cmd, String query) {
    if (query.isEmpty) {
      return true;
    }
    final q = query.toLowerCase();
    return cmd.command.toLowerCase().contains(q) ||
        (cmd.moduleName?.toLowerCase().contains(q) ?? false) ||
        (cmd.category?.toLowerCase().contains(q) ?? false) ||
        (cmd.description?.toLowerCase().contains(q) ?? false);
  }

  @override
  Widget build(BuildContext context) {
    final commandsAsync = ref.watch(botCommandsProvider);
    final query = ref.watch(commandsSearchProvider).trim();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Semantics(
            label: 'Search bot commands',
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search commands by name, module, or category',
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
                suffixIcon: query.isEmpty
                    ? null
                    : Semantics(
                        button: true,
                        label: 'Clear command search',
                        child: Tooltip(
                          message: 'Clear search',
                          child: IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _searchController.clear();
                              ref
                                  .read(commandsSearchProvider.notifier)
                                  .setQuery('');
                            },
                          ),
                        ),
                      ),
              ),
              onChanged: (value) {
                ref.read(commandsSearchProvider.notifier).setQuery(value);
              },
            ),
          ),
        ),
        Expanded(
          child: commandsAsync.when(
            loading: () => const LoadingView(),
            error: (err, st) => ErrorView(
              failure: err is Failure ? err : UnknownFailure(err, st),
              onRetry: () => ref.invalidate(botCommandsProvider),
            ),
            data: (commands) {
              final filtered = commands
                  .where((cmd) => _matches(cmd, query))
                  .toList();
              if (filtered.isEmpty) {
                return EmptyView(
                  message: query.isEmpty
                      ? 'No bot commands available.'
                      : 'No commands match "$query".',
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                itemCount: filtered.length,
                itemBuilder: (context, index) =>
                    _CommandCard(command: filtered[index]),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _CommandCard extends StatelessWidget {
  const _CommandCard({required this.command});

  final BotCommand command;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    command.command,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Semantics(
                  label: command.isEnabled
                      ? 'Command enabled'
                      : 'Command disabled',
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: command.isEnabled
                          ? colorScheme.primaryContainer
                          : colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      command.isEnabled ? 'Enabled' : 'Disabled',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: command.isEnabled
                            ? colorScheme.onPrimaryContainer
                            : colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (command.description != null &&
                command.description!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(command.description!, style: theme.textTheme.bodyMedium),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (command.moduleName != null &&
                    command.moduleName!.isNotEmpty)
                  Chip(
                    label: Text(command.moduleName!),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                  ),
                if (command.permissionLevel != null &&
                    command.permissionLevel!.isNotEmpty)
                  Chip(
                    avatar: const Icon(Icons.shield_outlined, size: 16),
                    label: Text(command.permissionLevel!),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                  ),
                for (final platform in command.platforms)
                  PlatformBadge(
                    platform: ChatPlatform.parse(platform),
                    compact: true,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
