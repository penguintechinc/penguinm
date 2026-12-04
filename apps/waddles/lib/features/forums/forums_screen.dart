import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';
import '../../core/models/models.dart';
import '../../core/waddles_providers.dart';

/// Threaded forum channels, posts, and replies for the selected community.
class ForumsScreen extends ConsumerWidget {
  /// Creates a [ForumsScreen].
  const ForumsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final communityId = ref.watch(selectedCommunityIdProvider);
    if (communityId == null || communityId.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Forums')),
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

    final channelsAsync = ref.watch(interactChannelsProvider);
    final selectedChannelId = ref.watch(selectedForumChannelProvider);
    final postsAsync = ref.watch(forumPostsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Forums'),
        actions: [
          IconButton(
            tooltip: 'Refresh forums',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              ref.invalidate(interactChannelsProvider);
              ref.invalidate(forumPostsProvider);
            },
          ),
        ],
      ),
      floatingActionButton: selectedChannelId == null
          ? null
          : FloatingActionButton.extended(
              icon: const Icon(Icons.post_add),
              label: const Text('New Post'),
              onPressed: () => _openCreatePostDialog(
                context,
                ref,
                communityId,
                selectedChannelId,
              ),
            ),
      body: AdaptiveLayout(
        phone: (_) => Column(
          children: [
            _ForumChannelChips(
              channelsAsync: channelsAsync,
              selectedChannelId: selectedChannelId,
              onSelect: (id) =>
                  ref.read(selectedForumChannelProvider.notifier).select(id),
            ),
            const Divider(height: 1),
            Expanded(
              child: _ForumPostsList(
                communityId: communityId,
                selectedChannelId: selectedChannelId,
                postsAsync: postsAsync,
              ),
            ),
          ],
        ),
        tablet: (_) => Row(
          children: [
            SizedBox(
              width: 240,
              child: _ForumChannelSidebar(
                channelsAsync: channelsAsync,
                selectedChannelId: selectedChannelId,
                onSelect: (id) =>
                    ref.read(selectedForumChannelProvider.notifier).select(id),
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: _ForumPostsList(
                communityId: communityId,
                selectedChannelId: selectedChannelId,
                postsAsync: postsAsync,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openCreatePostDialog(
    BuildContext context,
    WidgetRef ref,
    String communityId,
    int channelId,
  ) async {
    final titleController = TextEditingController();
    final bodyController = TextEditingController();

    final submit = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('New Forum Post'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('forum_post_title_field'),
              controller: titleController,
              decoration: const InputDecoration(labelText: 'Title'),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('forum_post_body_field'),
              controller: bodyController,
              decoration: const InputDecoration(labelText: 'Body'),
              maxLines: 4,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Publish'),
          ),
        ],
      ),
    );

    if (submit == true &&
        titleController.text.trim().isNotEmpty &&
        bodyController.text.trim().isNotEmpty) {
      final result = await ref
          .read(waddlesRepositoryProvider)
          .createForumPost(
            communityId,
            channelId,
            title: titleController.text.trim(),
            body: bodyController.text.trim(),
          );
      if (!context.mounted) return;
      result.fold(
        (_) {
          ref.invalidate(forumPostsProvider);
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Post published')));
        },
        (failure) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to publish: $failure')),
          );
        },
      );
    }

    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 400), () {
        titleController.dispose();
        bodyController.dispose();
      }),
    );
  }
}

class _ForumChannelChips extends StatelessWidget {
  const _ForumChannelChips({
    required this.channelsAsync,
    required this.selectedChannelId,
    required this.onSelect,
  });

  final AsyncValue<List<InteractChannel>> channelsAsync;
  final int? selectedChannelId;
  final ValueChanged<int> onSelect;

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
              for (final ch in channels)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(ch.name),
                    selected: selectedChannelId == ch.id,
                    onSelected: (_) => onSelect(ch.id),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ForumChannelSidebar extends StatelessWidget {
  const _ForumChannelSidebar({
    required this.channelsAsync,
    required this.selectedChannelId,
    required this.onSelect,
  });

  final AsyncValue<List<InteractChannel>> channelsAsync;
  final int? selectedChannelId;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return channelsAsync.when(
      loading: () => const LoadingView(),
      error: (err, st) =>
          ErrorView(failure: err is Failure ? err : UnknownFailure(err, st)),
      data: (channels) {
        if (channels.isEmpty) {
          return const EmptyView(message: 'No forum channels');
        }
        return ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            for (final ch in channels)
              ListTile(
                leading: const Icon(Icons.forum_outlined),
                title: Text(ch.name),
                subtitle: ch.description == null ? null : Text(ch.description!),
                trailing: Text('${ch.postCount}'),
                selected: selectedChannelId == ch.id,
                onTap: () => onSelect(ch.id),
              ),
          ],
        );
      },
    );
  }
}

class _ForumPostsList extends ConsumerWidget {
  const _ForumPostsList({
    required this.communityId,
    required this.selectedChannelId,
    required this.postsAsync,
  });

  final String communityId;
  final int? selectedChannelId;
  final AsyncValue<List<ForumPost>> postsAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (selectedChannelId == null) {
      return const EmptyView(message: 'Select a forum channel');
    }

    return postsAsync.when(
      loading: () => const LoadingView(),
      error: (error, st) => ErrorView(
        failure: error is Failure ? error : UnknownFailure(error, st),
        onRetry: () => ref.invalidate(forumPostsProvider),
      ),
      data: (posts) {
        if (posts.isEmpty) {
          return const EmptyView(message: 'No posts in this forum yet');
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: posts.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final post = posts[index];
            return Card(
              child: ListTile(
                title: Row(
                  children: [
                    if (post.isPinned)
                      const Padding(
                        padding: EdgeInsets.only(right: 6),
                        child: Icon(Icons.push_pin, size: 16),
                      ),
                    if (post.isLocked)
                      const Padding(
                        padding: EdgeInsets.only(right: 6),
                        child: Icon(Icons.lock_outline, size: 16),
                      ),
                    Expanded(child: Text(post.title)),
                  ],
                ),
                subtitle: Text(
                  post.body,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Chip(
                  label: Text('${post.replyCount}'),
                  avatar: const Icon(Icons.comment_outlined, size: 16),
                ),
                onTap: () => _openPostDetail(context, ref, post),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _openPostDetail(
    BuildContext context,
    WidgetRef ref,
    ForumPost post,
  ) async {
    final replyController = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          20 + MediaQuery.of(sheetContext).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              post.title,
              style: Theme.of(sheetContext).textTheme.titleLarge,
            ),
            if (post.authorUsername != null) ...[
              const SizedBox(height: 4),
              Text(
                '@${post.authorUsername}',
                style: Theme.of(sheetContext).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 12),
            Text(post.body),
            const SizedBox(height: 16),
            if (!post.isLocked)
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('forum_reply_field'),
                      controller: replyController,
                      decoration: const InputDecoration(
                        hintText: 'Write a reply...',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () async {
                      final text = replyController.text.trim();
                      if (text.isEmpty) return;
                      final res = await ref
                          .read(waddlesRepositoryProvider)
                          .createForumReply(communityId, post.id, body: text);
                      if (!sheetContext.mounted) return;
                      res.fold(
                        (_) {
                          Navigator.of(sheetContext).pop();
                          ref.invalidate(forumPostsProvider);
                        },
                        (failure) {
                          ScaffoldMessenger.of(sheetContext).showSnackBar(
                            SnackBar(content: Text('Reply failed: $failure')),
                          );
                        },
                      );
                    },
                    child: const Text('Reply'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
    unawaited(
      Future<void>.delayed(
        const Duration(milliseconds: 400),
        replyController.dispose,
      ),
    );
  }
}
