import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';
import '../../core/models/models.dart';
import '../../core/waddles_providers.dart';

/// Displays chat channels and message history for the selected community.
class ChatScreen extends ConsumerWidget {
  /// Creates a [ChatScreen].
  const ChatScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final communityId = ref.watch(selectedCommunityIdProvider);
    if (communityId == null || communityId.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Chat')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const EmptyView(message: 'No community selected'),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => context.go('/'),
                child: const Text('Browse Communities'),
              ),
            ],
          ),
        ),
      );
    }

    final channelsAsync = ref.watch(chatChannelsProvider);
    final historyAsync = ref.watch(chatHistoryProvider);
    final selectedChannel = ref.watch(selectedChannelProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(selectedChannel == null ? 'Chat' : '#$selectedChannel'),
        actions: [
          IconButton(
            tooltip: 'Refresh chat',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              ref.invalidate(chatChannelsProvider);
              ref.invalidate(chatHistoryProvider);
            },
          ),
        ],
      ),
      body: AdaptiveLayout(
        phone: (_) => Column(
          children: [
            _ChannelChipBar(
              channelsAsync: channelsAsync,
              selectedChannel: selectedChannel,
              onSelect: (name) =>
                  ref.read(selectedChannelProvider.notifier).select(name),
            ),
            const Divider(height: 1),
            Expanded(
              child: _MessageList(
                historyAsync: historyAsync,
                onRetry: () => ref.invalidate(chatHistoryProvider),
              ),
            ),
          ],
        ),
        tablet: (_) => Row(
          children: [
            SizedBox(
              width: 240,
              child: _ChannelSidebar(
                channelsAsync: channelsAsync,
                selectedChannel: selectedChannel,
                onSelect: (name) =>
                    ref.read(selectedChannelProvider.notifier).select(name),
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: _MessageList(
                historyAsync: historyAsync,
                onRetry: () => ref.invalidate(chatHistoryProvider),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChannelChipBar extends StatelessWidget {
  const _ChannelChipBar({
    required this.channelsAsync,
    required this.selectedChannel,
    required this.onSelect,
  });

  final AsyncValue<List<ChatChannel>> channelsAsync;
  final String? selectedChannel;
  final ValueChanged<String?> onSelect;

  @override
  Widget build(BuildContext context) {
    return channelsAsync.when(
      loading: () => const LinearProgressIndicator(),
      error: (_, _) => const SizedBox.shrink(),
      data: (channels) {
        if (channels.isEmpty) return const SizedBox.shrink();
        return SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: const Text('All'),
                  selected: selectedChannel == null,
                  onSelected: (_) => onSelect(null),
                ),
              ),
              for (final channel in channels)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text('#${channel.name} (${channel.messageCount})'),
                    selected: selectedChannel == channel.name,
                    onSelected: (_) => onSelect(channel.name),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ChannelSidebar extends StatelessWidget {
  const _ChannelSidebar({
    required this.channelsAsync,
    required this.selectedChannel,
    required this.onSelect,
  });

  final AsyncValue<List<ChatChannel>> channelsAsync;
  final String? selectedChannel;
  final ValueChanged<String?> onSelect;

  @override
  Widget build(BuildContext context) {
    return channelsAsync.when(
      loading: () => const LoadingView(),
      error: (err, stackTrace) => ErrorView(
        failure: err is Failure ? err : UnknownFailure(err, stackTrace),
      ),
      data: (channels) {
        return ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            ListTile(
              leading: const Icon(Icons.forum_outlined),
              title: const Text('All channels'),
              selected: selectedChannel == null,
              onTap: () => onSelect(null),
            ),
            for (final channel in channels)
              ListTile(
                leading: const Icon(Icons.tag),
                title: Text(channel.name),
                trailing: Text('${channel.messageCount}'),
                selected: selectedChannel == channel.name,
                onTap: () => onSelect(channel.name),
              ),
          ],
        );
      },
    );
  }
}

class _MessageList extends StatelessWidget {
  const _MessageList({required this.historyAsync, required this.onRetry});

  final AsyncValue<ChatHistoryPage> historyAsync;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return historyAsync.when(
      loading: () => const LoadingView(),
      error: (error, stackTrace) => ErrorView(
        failure: error is Failure ? error : UnknownFailure(error, stackTrace),
        onRetry: onRetry,
      ),
      data: (page) {
        if (page.messages.isEmpty) {
          return const EmptyView(message: 'No messages yet');
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: page.messages.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final msg = page.messages[index];
            final author = msg.senderUsername ?? 'Unknown';
            final platform = msg.senderPlatform;
            final channel = msg.channelName;
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          author,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        if (platform != null && platform.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Chip(
                            label: Text(platform),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                        if (channel != null && channel.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Text(
                            '#$channel',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(msg.content),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
