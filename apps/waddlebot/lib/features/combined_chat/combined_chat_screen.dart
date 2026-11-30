import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';

import '../../core/models/models.dart';
import '../../core/waddlebot_providers.dart';
import '../../core/widgets/platform_badge.dart';
import '../../core/widgets/user_reputation_sheet.dart';

/// Combined multi-stream chat and per-channel history screen.
///
/// Supports toggling between a chronological combined feed across all
/// platforms and a single-channel view, filtering by [ChatPlatform], cursor
/// pagination via `before` timestamps, and tapping any message/sender to
/// inspect reputation and moderation controls.
class CombinedChatScreen extends ConsumerStatefulWidget {
  /// Creates a [CombinedChatScreen].
  const CombinedChatScreen({super.key});

  @override
  ConsumerState<CombinedChatScreen> createState() => _CombinedChatScreenState();
}

class _CombinedChatScreenState extends ConsumerState<CombinedChatScreen> {
  static const List<ChatPlatform> _filterPlatforms = [
    ChatPlatform.twitch,
    ChatPlatform.youtube,
    ChatPlatform.discord,
    ChatPlatform.kick,
    ChatPlatform.waddles,
    ChatPlatform.slack,
  ];

  bool _loadingMore = false;
  bool? _hasMoreOverride;

  @override
  Widget build(BuildContext context) {
    final community = ref.watch(activeCommunityProvider);
    if (community == null) {
      return _NoCommunityPrompt(
        onPickCommunity: () => GoRouter.maybeOf(context)?.go('/live'),
      );
    }

    final combined = ref.watch(combinedChatModeProvider);
    final selectedChannel = ref.watch(selectedChatChannelProvider);
    final enabledPlatforms = ref.watch(enabledChatPlatformsProvider);
    final channelsAsync = ref.watch(chatChannelsProvider);
    final historyAsync = ref.watch(chatHistoryProvider);
    final extraMessages = ref.watch(extraChatMessagesProvider);
    final inspectedSubject = ref.watch(inspectedSubjectProvider);

    return AdaptiveLayout(
      phone: (context) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: _ModeToggleBar(
              combined: combined,
              onChanged: (nextCombined) =>
                  _switchMode(nextCombined, channelsAsync.value ?? const []),
            ),
          ),
          if (combined)
            _PlatformFilterBar(
              platforms: _filterPlatforms,
              enabledPlatforms: enabledPlatforms,
              onClear: () =>
                  ref.read(enabledChatPlatformsProvider.notifier).clear(),
              onToggle: (platform) => ref
                  .read(enabledChatPlatformsProvider.notifier)
                  .toggle(platform),
            )
          else
            _PhoneChannelSelector(
              channelsAsync: channelsAsync,
              selectedChannel: selectedChannel,
              onSelectChannel: _selectChannel,
            ),
          const Divider(height: 1),
          Expanded(
            child: _buildChatBody(
              context,
              communityId: community.id,
              combined: combined,
              selectedChannel: selectedChannel,
              enabledPlatforms: enabledPlatforms,
              historyAsync: historyAsync,
              extraMessages: extraMessages,
              isPhone: true,
            ),
          ),
        ],
      ),
      tablet: (context) => Row(
        children: [
          SizedBox(
            width: 210,
            child: _TabletSidebar(
              combined: combined,
              selectedChannel: selectedChannel,
              enabledPlatforms: enabledPlatforms,
              platforms: _filterPlatforms,
              channelsAsync: channelsAsync,
              onModeChanged: (nextCombined) =>
                  _switchMode(nextCombined, channelsAsync.value ?? const []),
              onClearPlatforms: () =>
                  ref.read(enabledChatPlatformsProvider.notifier).clear(),
              onTogglePlatform: (platform) => ref
                  .read(enabledChatPlatformsProvider.notifier)
                  .toggle(platform),
              onSelectChannel: _selectChannel,
            ),
          ),
          const VerticalDivider(width: 1),
          Expanded(
            flex: 3,
            child: _buildChatBody(
              context,
              communityId: community.id,
              combined: combined,
              selectedChannel: selectedChannel,
              enabledPlatforms: enabledPlatforms,
              historyAsync: historyAsync,
              extraMessages: extraMessages,
              isPhone: false,
            ),
          ),
          const VerticalDivider(width: 1),
          Expanded(
            flex: 4,
            child: inspectedSubject == null
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Tap any message or sender to inspect reputation and '
                        'moderation controls.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : UserReputationSheet(
                    communityId: community.id,
                    subject: inspectedSubject,
                    onClose: () => ref
                        .read(inspectedSubjectProvider.notifier)
                        .select(null),
                  ),
          ),
        ],
      ),
    );
  }

  void _switchMode(bool nextCombined, List<ChatChannel> channels) {
    ref.read(combinedChatModeProvider.notifier).setMode(nextCombined);
    ref.read(extraChatMessagesProvider.notifier).clear();
    setState(() {
      _hasMoreOverride = null;
    });
    if (!nextCombined &&
        ref.read(selectedChatChannelProvider) == null &&
        channels.isNotEmpty) {
      ref
          .read(selectedChatChannelProvider.notifier)
          .select(channels.first.name);
    }
  }

  void _selectChannel(String channelName) {
    ref.read(combinedChatModeProvider.notifier).setMode(false);
    ref.read(selectedChatChannelProvider.notifier).select(channelName);
    ref.read(extraChatMessagesProvider.notifier).clear();
    setState(() {
      _hasMoreOverride = null;
    });
  }

  Widget _buildChatBody(
    BuildContext context, {
    required String communityId,
    required bool combined,
    required String? selectedChannel,
    required Set<ChatPlatform> enabledPlatforms,
    required AsyncValue<ChatHistoryPage> historyAsync,
    required List<MultiStreamMessage> extraMessages,
    required bool isPhone,
  }) {
    return historyAsync.when(
      loading: () => const LoadingView(),
      error: (error, stackTrace) {
        final failure = error is Failure
            ? error
            : UnknownFailure(error, stackTrace);
        return ErrorView(
          failure: failure,
          onRetry: () {
            setState(() {
              _hasMoreOverride = null;
            });
            ref.read(extraChatMessagesProvider.notifier).clear();
            ref.invalidate(chatHistoryProvider);
          },
        );
      },
      data: (page) {
        final merged = _mergeAndSort(page.messages, extraMessages);
        final visible = combined && enabledPlatforms.isNotEmpty
            ? merged
                  .where((m) => enabledPlatforms.contains(m.platform))
                  .toList()
            : merged;

        if (visible.isEmpty) {
          return EmptyView(
            message: combined
                ? 'No chat messages match the selected platforms.'
                : 'No messages in this channel yet.',
          );
        }

        final hasMore = _hasMoreOverride ?? page.hasMore;
        final itemCount = visible.length + (hasMore ? 1 : 0);

        return ListView.separated(
          padding: const EdgeInsets.all(12),
          itemCount: itemCount,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            if (hasMore && index == 0) {
              return Center(
                child: Semantics(
                  button: true,
                  label: 'Load older messages',
                  child: Tooltip(
                    message: 'Fetch older messages before the earliest shown',
                    child: OutlinedButton.icon(
                      onPressed: _loadingMore
                          ? null
                          : () => _loadOlderMessages(
                              communityId: communityId,
                              combined: combined,
                              selectedChannel: selectedChannel,
                              allLoaded: merged,
                            ),
                      icon: _loadingMore
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.history),
                      label: const Text('Load older messages'),
                    ),
                  ),
                ),
              );
            }
            final message = visible[hasMore ? index - 1 : index];
            return _ChatMessageCard(
              message: message,
              showChannelName: combined,
              onTap: () => unawaited(
                _inspectSender(
                  communityId: communityId,
                  message: message,
                  isPhone: isPhone,
                ),
              ),
            );
          },
        );
      },
    );
  }

  List<MultiStreamMessage> _mergeAndSort(
    List<MultiStreamMessage> base,
    List<MultiStreamMessage> extra,
  ) {
    final seenIds = <int>{};
    final seenFallback = <String>{};
    final combined = <MultiStreamMessage>[];

    for (final msg in [...extra, ...base]) {
      if (msg.id > 0) {
        if (!seenIds.add(msg.id)) {
          continue;
        }
      } else {
        final key =
            '${msg.createdAt?.toIso8601String() ?? ''}_${msg.senderUsername ?? ''}_${msg.content}';
        if (!seenFallback.add(key)) {
          continue;
        }
      }
      combined.add(msg);
    }

    combined.sort((a, b) {
      final aTime = a.createdAt;
      final bTime = b.createdAt;
      if (aTime != null && bTime != null) {
        final cmp = aTime.compareTo(bTime);
        if (cmp != 0) {
          return cmp;
        }
      } else if (aTime == null && bTime != null) {
        return -1;
      } else if (aTime != null && bTime == null) {
        return 1;
      }
      return a.id.compareTo(b.id);
    });

    return combined;
  }

  Future<void> _loadOlderMessages({
    required String communityId,
    required bool combined,
    required String? selectedChannel,
    required List<MultiStreamMessage> allLoaded,
  }) async {
    if (_loadingMore || allLoaded.isEmpty) {
      return;
    }

    DateTime? oldest;
    for (final msg in allLoaded) {
      final ts = msg.createdAt;
      if (ts != null && (oldest == null || ts.isBefore(oldest))) {
        oldest = ts;
      }
    }

    setState(() {
      _loadingMore = true;
    });

    final repo = ref.read(waddlebotRepositoryProvider);
    final result = await repo.fetchChatHistory(
      communityId,
      channelName: combined ? null : selectedChannel,
      before: oldest?.toUtc().toIso8601String(),
    );

    if (!mounted) {
      return;
    }

    setState(() {
      _loadingMore = false;
    });

    switch (result) {
      case Ok(:final value):
        final existingIds = allLoaded
            .where((m) => m.id > 0)
            .map((m) => m.id)
            .toSet();
        final fresh = value.messages
            .where((m) => m.id <= 0 || !existingIds.contains(m.id))
            .toList();
        if (fresh.isNotEmpty) {
          ref.read(extraChatMessagesProvider.notifier).append(fresh);
        }
        setState(() {
          _hasMoreOverride = value.hasMore;
        });
      case Err(:final failure):
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ErrorView.messageForFailure(failure))),
        );
    }
  }

  Future<void> _inspectSender({
    required String communityId,
    required MultiStreamMessage message,
    required bool isPhone,
  }) async {
    final member = await resolveCommunityMember(
      ref,
      communityId: communityId,
      userId: message.senderId,
      username: message.senderUsername,
    );
    if (!mounted) {
      return;
    }

    final subject = member != null
        ? ReputationSubject.fromMember(
            member,
          ).copyWith(platform: message.platform)
        : ReputationSubject(
            userId: message.senderId,
            displayName: message.senderUsername ?? 'Unknown',
            platform: message.platform,
          );

    if (isPhone) {
      unawaited(
        showUserReputationSheet(
          context,
          ref,
          communityId: communityId,
          subject: subject,
        ),
      );
    } else {
      ref.read(inspectedSubjectProvider.notifier).select(subject);
    }
  }
}

class _NoCommunityPrompt extends StatelessWidget {
  const _NoCommunityPrompt({required this.onPickCommunity});

  final VoidCallback onPickCommunity;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.chat_bubble_outline,
              size: 56,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              'No community selected. Pick a community on the Live tab to '
              'view multi-stream chat.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 16),
            Semantics(
              button: true,
              label: 'Pick community in Live tab',
              child: Tooltip(
                message: 'Open Live tab to select a community',
                child: FilledButton.icon(
                  onPressed: onPickCommunity,
                  icon: const Icon(Icons.live_tv_outlined),
                  label: const Text('Pick Community'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeToggleBar extends StatelessWidget {
  const _ModeToggleBar({required this.combined, required this.onChanged});

  final bool combined;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Chat view mode',
      child: Tooltip(
        message: 'Switch between Combined multi-stream chat and Channels view',
        child: SegmentedButton<bool>(
          segments: const [
            ButtonSegment<bool>(
              value: true,
              label: Text('Combined'),
              icon: Icon(Icons.forum_outlined),
            ),
            ButtonSegment<bool>(
              value: false,
              label: Text('Channels'),
              icon: Icon(Icons.tag),
            ),
          ],
          selected: {combined},
          onSelectionChanged: (selection) {
            if (selection.isNotEmpty) {
              onChanged(selection.first);
            }
          },
        ),
      ),
    );
  }
}

class _PlatformFilterBar extends StatelessWidget {
  const _PlatformFilterBar({
    required this.platforms,
    required this.enabledPlatforms,
    required this.onClear,
    required this.onToggle,
  });

  final List<ChatPlatform> platforms;
  final Set<ChatPlatform> enabledPlatforms;
  final VoidCallback onClear;
  final ValueChanged<ChatPlatform> onToggle;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Row(
        children: [
          Semantics(
            button: true,
            label: 'Show all platforms',
            child: FilterChip(
              label: const Text('All'),
              tooltip: 'Show messages from all platforms',
              selected: enabledPlatforms.isEmpty,
              onSelected: (_) => onClear(),
            ),
          ),
          const SizedBox(width: 8),
          for (final platform in platforms) ...[
            Semantics(
              button: true,
              label: 'Filter by ${platform.label}',
              child: FilterChip(
                label: Text(platform.label),
                tooltip: 'Toggle ${platform.label} messages',
                selected: enabledPlatforms.contains(platform),
                onSelected: (_) => onToggle(platform),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

class _PhoneChannelSelector extends StatelessWidget {
  const _PhoneChannelSelector({
    required this.channelsAsync,
    required this.selectedChannel,
    required this.onSelectChannel,
  });

  final AsyncValue<List<ChatChannel>> channelsAsync;
  final String? selectedChannel;
  final ValueChanged<String> onSelectChannel;

  @override
  Widget build(BuildContext context) {
    return channelsAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: LinearProgressIndicator(),
      ),
      error: (_, _) => const SizedBox.shrink(),
      data: (channels) {
        if (channels.isEmpty) {
          return const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('No channels available'),
          );
        }
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: Row(
            children: [
              for (final channel in channels) ...[
                Semantics(
                  button: true,
                  label: 'Select channel ${channel.name}',
                  child: ChoiceChip(
                    label: Text('#${channel.name}'),
                    tooltip: '${channel.messageCount} messages',
                    selected: selectedChannel == channel.name,
                    onSelected: (_) => onSelectChannel(channel.name),
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _TabletSidebar extends StatelessWidget {
  const _TabletSidebar({
    required this.combined,
    required this.selectedChannel,
    required this.enabledPlatforms,
    required this.platforms,
    required this.channelsAsync,
    required this.onModeChanged,
    required this.onClearPlatforms,
    required this.onTogglePlatform,
    required this.onSelectChannel,
  });

  final bool combined;
  final String? selectedChannel;
  final Set<ChatPlatform> enabledPlatforms;
  final List<ChatPlatform> platforms;
  final AsyncValue<List<ChatChannel>> channelsAsync;
  final ValueChanged<bool> onModeChanged;
  final VoidCallback onClearPlatforms;
  final ValueChanged<ChatPlatform> onTogglePlatform;
  final ValueChanged<String> onSelectChannel;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        _ModeToggleBar(combined: combined, onChanged: onModeChanged),
        const SizedBox(height: 16),
        if (combined) ...[
          Text('Platforms', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Semantics(
                button: true,
                label: 'Show all platforms',
                child: FilterChip(
                  label: const Text('All'),
                  tooltip: 'Show messages from all platforms',
                  selected: enabledPlatforms.isEmpty,
                  onSelected: (_) => onClearPlatforms(),
                ),
              ),
              for (final platform in platforms)
                Semantics(
                  button: true,
                  label: 'Filter by ${platform.label}',
                  child: FilterChip(
                    label: Text(platform.label),
                    tooltip: 'Toggle ${platform.label} messages',
                    selected: enabledPlatforms.contains(platform),
                    onSelected: (_) => onTogglePlatform(platform),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        Text('Channels', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        channelsAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (_, _) => const Text('Unable to load channels'),
          data: (channels) {
            if (channels.isEmpty) {
              return const Text('No channels');
            }
            return Column(
              children: [
                for (final channel in channels)
                  Semantics(
                    button: true,
                    label: 'Open channel ${channel.name}',
                    child: ListTile(
                      dense: true,
                      selected: !combined && selectedChannel == channel.name,
                      leading: const Icon(Icons.tag, size: 18),
                      title: Text(channel.name),
                      trailing: Text('${channel.messageCount}'),
                      onTap: () => onSelectChannel(channel.name),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _ChatMessageCard extends StatelessWidget {
  const _ChatMessageCard({
    required this.message,
    required this.showChannelName,
    required this.onTap,
  });

  final MultiStreamMessage message;
  final bool showChannelName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final username = message.senderUsername ?? 'Unknown';
    final channel = message.channelName;
    final timestamp = _formatTimestamp(message.createdAt);

    return Semantics(
      button: true,
      label: 'Message from $username on ${message.platform.label}',
      child: Tooltip(
        message: 'Inspect $username reputation',
        child: Card(
          margin: EdgeInsets.zero,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      PlatformBadge(platform: message.platform, compact: true),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          username,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (showChannelName &&
                          channel != null &&
                          channel.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '#$channel',
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ),
                      ],
                      const Spacer(),
                      if (timestamp.isNotEmpty)
                        Text(
                          timestamp,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    message.content,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _formatTimestamp(DateTime? dt) {
    if (dt == null) {
      return '';
    }
    final utc = dt.toUtc();
    final hh = utc.hour.toString().padLeft(2, '0');
    final mm = utc.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }
}
