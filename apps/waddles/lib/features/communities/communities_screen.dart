import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';
import '../../core/models/models.dart';
import '../../core/waddles_providers.dart';

/// Displays Waddles communities with search, selection, and join support.
class CommunitiesScreen extends ConsumerWidget {
  /// Creates a [CommunitiesScreen].
  const CommunitiesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final communitiesAsync = ref.watch(communitiesProvider);
    final selectedId = ref.watch(selectedCommunityIdProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Communities'),
        actions: [
          IconButton(
            tooltip: 'Refresh communities',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(communitiesProvider),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              key: const Key('communities_search_field'),
              decoration: const InputDecoration(
                hintText: 'Search communities...',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (value) =>
                  ref.read(communitySearchProvider.notifier).setQuery(value),
            ),
          ),
          Expanded(
            child: communitiesAsync.when(
              loading: () => const LoadingView(),
              error: (error, stackTrace) => ErrorView(
                failure: error is Failure
                    ? error
                    : UnknownFailure(error, stackTrace),
                onRetry: () => ref.invalidate(communitiesProvider),
              ),
              data: (communities) {
                if (communities.isEmpty) {
                  return const EmptyView(message: 'No communities found');
                }

                final selected = communities.cast<Community?>().firstWhere(
                  (c) => c?.publicId == selectedId,
                  orElse: () => communities.first,
                );

                return AdaptiveLayout(
                  phone: (_) => _CommunityList(
                    communities: communities,
                    selectedId: selectedId,
                    onSelect: (community) => _selectCommunity(
                      context,
                      ref,
                      community,
                      openChat: true,
                    ),
                  ),
                  tablet: (_) => Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: _CommunityList(
                          communities: communities,
                          selectedId: selected?.publicId,
                          onSelect: (community) => _selectCommunity(
                            context,
                            ref,
                            community,
                            openChat: false,
                          ),
                        ),
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(
                        flex: 3,
                        child: selected == null
                            ? const SizedBox.shrink()
                            : _CommunityDetailPane(community: selected),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  void _selectCommunity(
    BuildContext context,
    WidgetRef ref,
    Community community, {
    required bool openChat,
  }) {
    ref.read(selectedCommunityIdProvider.notifier).select(community.publicId);
    ref.read(selectedChannelProvider.notifier).select(null);
    if (openChat) {
      context.go('/chat');
    }
  }
}

class _CommunityList extends StatelessWidget {
  const _CommunityList({
    required this.communities,
    required this.selectedId,
    required this.onSelect,
  });

  final List<Community> communities;
  final String? selectedId;
  final ValueChanged<Community> onSelect;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: communities.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final community = communities[index];
        final isSelected = community.publicId == selectedId;
        return Card(
          color: isSelected
              ? Theme.of(context).colorScheme.primaryContainer
              : null,
          child: ListTile(
            leading: CircleAvatar(
              child: Text(
                community.displayName.isNotEmpty
                    ? community.displayName[0].toUpperCase()
                    : 'W',
              ),
            ),
            title: Text(community.displayName),
            subtitle: Text(
              '@${community.name} · ${community.memberCount} members · ${community.communityType}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => onSelect(community),
          ),
        );
      },
    );
  }
}

class _CommunityDetailPane extends ConsumerWidget {
  const _CommunityDetailPane({required this.community});

  final Community community;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(community.displayName, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text(
            '@${community.name}',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Chip(label: Text('${community.memberCount} members')),
              Chip(label: Text(community.communityType)),
              Chip(label: Text(community.isPublic ? 'Public' : 'Private')),
            ],
          ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              FilledButton.icon(
                icon: const Icon(Icons.chat_bubble_outline),
                label: const Text('Open Chat'),
                onPressed: () {
                  ref
                      .read(selectedCommunityIdProvider.notifier)
                      .select(community.publicId);
                  context.go('/chat');
                },
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.forum_outlined),
                label: const Text('Forums'),
                onPressed: () {
                  ref
                      .read(selectedCommunityIdProvider.notifier)
                      .select(community.publicId);
                  context.go('/forums');
                },
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.spatial_audio_outlined),
                label: const Text('Voice & Stage'),
                onPressed: () {
                  ref
                      .read(selectedCommunityIdProvider.notifier)
                      .select(community.publicId);
                  context.go('/voice');
                },
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.emoji_events_outlined),
                label: const Text('Ranks'),
                onPressed: () {
                  ref
                      .read(selectedCommunityIdProvider.notifier)
                      .select(community.publicId);
                  context.go('/reputation');
                },
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.bolt_outlined),
                label: const Text('Live Activity'),
                onPressed: () {
                  ref
                      .read(selectedCommunityIdProvider.notifier)
                      .select(community.publicId);
                  context.go('/activity');
                },
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.group_add_outlined),
                label: const Text('Join'),
                onPressed: () async {
                  final result = await ref
                      .read(waddlesRepositoryProvider)
                      .joinCommunity(community.publicId);
                  if (!context.mounted) return;
                  result.fold(
                    (_) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Joined ${community.displayName}'),
                        ),
                      );
                      ref.invalidate(communitiesProvider);
                    },
                    (failure) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Join failed: $failure')),
                      );
                    },
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 24),
          _LiveStreamsSection(communityId: community.publicId),
        ],
      ),
    );
  }
}

class _LiveStreamsSection extends ConsumerWidget {
  const _LiveStreamsSection({required this.communityId});

  final String communityId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final streamsAsync = ref.watch(communityStreamsProvider(communityId));
    return streamsAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (streams) {
        if (streams.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Live Streams',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final stream in streams)
              Card(
                child: ListTile(
                  leading: Icon(stream.isLive ? Icons.live_tv : Icons.tv_off),
                  title: Text(stream.title),
                  subtitle: Text(
                    '${stream.channelName ?? stream.platform} · ${stream.game}',
                  ),
                  trailing: Text('${stream.viewerCount} viewers'),
                ),
              ),
          ],
        );
      },
    );
  }
}
