import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_offline/penguin_offline.dart';
import 'package:penguin_ui/penguin_ui.dart';

import '../../core/models/models.dart';
import '../../core/waddlebot_providers.dart';
import '../../core/widgets/platform_badge.dart';
import '../../core/widgets/user_reputation_sheet.dart';

const List<String> _memberDenyScopes = <String>[
  'channels:view',
  'channels:send_chat',
  'channels:speak',
];

/// Private Admin and Moderator backstage communication screen.
///
/// Supports staff-restricted forum threads (with offline write queueing via
/// [SyncQueue]) and read-only staff chat logs with an honest notice about
/// realtime Socket.io sending.
class StaffChatScreen extends ConsumerStatefulWidget {
  /// Creates a [StaffChatScreen].
  const StaffChatScreen({super.key});

  @override
  ConsumerState<StaffChatScreen> createState() => _StaffChatScreenState();
}

class _StaffChatScreenState extends ConsumerState<StaffChatScreen> {
  bool _showAllChannels = false;
  bool _isLockingChannel = false;

  bool _isOffline() {
    final streamStatus = ref.read(connectivityProvider).value;
    final currentStatus = ref.read(connectivityMonitorProvider).current;
    return streamStatus == ConnectivityStatus.offline ||
        currentStatus == ConnectivityStatus.offline;
  }

  void _showFeedback(String message, {bool isError = false}) {
    if (!mounted) return;
    final theme = Theme.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? theme.colorScheme.error : null,
      ),
    );
  }

  Future<void> _lockDownChannelToStaff(
    CommunitySummary community,
    HubChannel channel,
  ) async {
    if (_isOffline()) {
      _showFeedback(
        'Cannot lock down "${channel.name}" while offline.',
        isError: true,
      );
      return;
    }
    setState(() => _isLockingChannel = true);
    try {
      final roles = await ref.read(communityRolesProvider.future);
      CommunityRole? memberRole;
      for (final role in roles) {
        if (role.name.toLowerCase() == 'member') {
          memberRole = role;
          break;
        }
      }
      if (memberRole == null) {
        _showFeedback(
          'Member role not found. Manual permission lockdown is required for "${channel.name}".',
          isError: true,
        );
        return;
      }

      final repo = ref.read(waddlebotRepositoryProvider);
      final result = await repo.updateChannelOverrides(
        community.id,
        channel.id,
        [
          {
            'community_role_id': memberRole.id,
            'grant_scopes': <String>[],
            'deny_scopes': _memberDenyScopes,
            'scope': 'permanent',
          },
        ],
      );
      switch (result) {
        case Ok():
          ref.invalidate(staffChannelsProvider);
          _showFeedback('Locked "${channel.name}" to staff only.');
        case Err(:final failure):
          _showFeedback(
            'Permission lockdown failed (${ErrorView.messageForFailure(failure)}). Manual permission lockdown is required.',
            isError: true,
          );
      }
    } catch (error) {
      _showFeedback(
        'Failed to load roles for lockdown: $error. Manual permission lockdown is required.',
        isError: true,
      );
    } finally {
      if (mounted) {
        setState(() => _isLockingChannel = false);
      }
    }
  }

  Future<void> _openCreateRoomDialog(
    CommunitySummary community, {
    String initialType = 'forum',
  }) async {
    if (_isOffline()) {
      _showFeedback(
        'Cannot create a private staff room while offline.',
        isError: true,
      );
      return;
    }

    final created = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => _NewStaffRoomDialog(
        communityId: community.id,
        initialType: initialType,
        onFeedback: _showFeedback,
      ),
    );
    if (created == true && mounted) {
      ref.invalidate(staffChannelsProvider);
    }
  }

  Future<void> _openComposeThreadDialog(
    CommunitySummary community,
    HubChannel channel,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _ComposeThreadDialog(
        communityId: community.id,
        channel: channel,
        isOffline: _isOffline,
        onFeedback: _showFeedback,
      ),
    );
  }

  Future<void> _inspectAuthor(
    CommunitySummary community, {
    required int? userId,
    required String? username,
    required String? platform,
  }) async {
    await showUserReputationSheet(
      context,
      ref,
      communityId: community.id,
      subject: ReputationSubject(
        userId: userId,
        displayName: username ?? 'Staff Member',
        platform: platform != null ? ChatPlatform.parse(platform) : null,
      ),
    );
  }

  void _ensureValidChannelSelection(List<StaffChannelEntry> visibleChannels) {
    if (visibleChannels.isEmpty) return;
    final selectedId = ref.read(selectedStaffChannelIdProvider);
    final matchesVisible = visibleChannels.any(
      (entry) => entry.channel.id == selectedId,
    );
    if (!matchesVisible) {
      final firstId = visibleChannels.first.channel.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final current = ref.read(selectedStaffChannelIdProvider);
        if (current != firstId &&
            !visibleChannels.any((e) => e.channel.id == current)) {
          ref.read(selectedStaffChannelIdProvider.notifier).select(firstId);
          ref.read(selectedStaffPostIdProvider.notifier).select(null);
        }
      });
    }
  }

  Future<void> _switchToOrCreateForumRoom(
    CommunitySummary community,
    List<StaffChannelEntry> allChannels,
  ) async {
    StaffChannelEntry? existingForum;
    for (final entry in allChannels) {
      if (entry.channel.channelType == 'forum' && entry.isPrivateToStaff) {
        existingForum = entry;
        break;
      }
    }
    if (existingForum == null) {
      for (final entry in allChannels) {
        if (entry.channel.channelType == 'forum') {
          existingForum = entry;
          if (!_showAllChannels) {
            setState(() => _showAllChannels = true);
          }
          break;
        }
      }
    }
    if (existingForum != null) {
      ref
          .read(selectedStaffChannelIdProvider.notifier)
          .select(existingForum.channel.id);
      ref.read(selectedStaffPostIdProvider.notifier).select(null);
      return;
    }
    await _openCreateRoomDialog(community, initialType: 'forum');
  }

  @override
  Widget build(BuildContext context) {
    final community = ref.watch(activeCommunityProvider);
    if (community == null) {
      return const Scaffold(
        body: EmptyView(
          message: 'Select a community to access private Staff Chat.',
        ),
      );
    }

    final channelsAsync = ref.watch(staffChannelsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.lock_outline, size: 20),
            SizedBox(width: 8),
            Flexible(
              child: Text('Staff Chat', overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          const ConnectivityBanner(),
          _PrivacyHeaderBar(
            showAllChannels: _showAllChannels,
            onToggleShowAll: (value) =>
                setState(() => _showAllChannels = value),
            onCreateRoom: () => _openCreateRoomDialog(community),
          ),
          Expanded(
            child: channelsAsync.when(
              loading: () => const LoadingView(),
              error: (error, stackTrace) => ErrorView(
                failure: error is Failure
                    ? error
                    : UnknownFailure(error, stackTrace),
                onRetry: () => ref.invalidate(staffChannelsProvider),
              ),
              data: (allChannels) {
                final privateChannels = allChannels
                    .where((e) => e.isPrivateToStaff)
                    .toList();
                final visibleChannels = _showAllChannels
                    ? allChannels
                    : privateChannels;

                if (visibleChannels.isEmpty) {
                  return _NoPrivateChannelsView(
                    hasAnyChannels: allChannels.isNotEmpty,
                    onShowAll: () => setState(() => _showAllChannels = true),
                    onCreateRoom: () => _openCreateRoomDialog(community),
                  );
                }

                _ensureValidChannelSelection(visibleChannels);
                final selectedId = ref.watch(selectedStaffChannelIdProvider);
                final activeEntry = visibleChannels.firstWhere(
                  (e) => e.channel.id == selectedId,
                  orElse: () => visibleChannels.first,
                );

                return AdaptiveLayout(
                  phone: (context) => _PhoneStaffLayout(
                    community: community,
                    allChannels: allChannels,
                    visibleChannels: visibleChannels,
                    activeEntry: activeEntry,
                    isLockingChannel: _isLockingChannel,
                    onSelectChannel: (id) {
                      ref
                          .read(selectedStaffChannelIdProvider.notifier)
                          .select(id);
                      ref
                          .read(selectedStaffPostIdProvider.notifier)
                          .select(null);
                    },
                    onLockDownChannel: (channel) =>
                        _lockDownChannelToStaff(community, channel),
                    onComposeThread: () => _openComposeThreadDialog(
                      community,
                      activeEntry.channel,
                    ),
                    onInspectAuthor:
                        ({
                          required int? userId,
                          required String? username,
                          required String? platform,
                        }) => _inspectAuthor(
                          community,
                          userId: userId,
                          username: username,
                          platform: platform,
                        ),
                    onSwitchToForum: () =>
                        _switchToOrCreateForumRoom(community, allChannels),
                    isOffline: _isOffline,
                    onFeedback: _showFeedback,
                  ),
                  tablet: (context) => _TabletStaffLayout(
                    community: community,
                    allChannels: allChannels,
                    visibleChannels: visibleChannels,
                    activeEntry: activeEntry,
                    isLockingChannel: _isLockingChannel,
                    onSelectChannel: (id) {
                      ref
                          .read(selectedStaffChannelIdProvider.notifier)
                          .select(id);
                      ref
                          .read(selectedStaffPostIdProvider.notifier)
                          .select(null);
                    },
                    onLockDownChannel: (channel) =>
                        _lockDownChannelToStaff(community, channel),
                    onComposeThread: () => _openComposeThreadDialog(
                      community,
                      activeEntry.channel,
                    ),
                    onInspectAuthor:
                        ({
                          required int? userId,
                          required String? username,
                          required String? platform,
                        }) => _inspectAuthor(
                          community,
                          userId: userId,
                          username: username,
                          platform: platform,
                        ),
                    onSwitchToForum: () =>
                        _switchToOrCreateForumRoom(community, allChannels),
                    isOffline: _isOffline,
                    onFeedback: _showFeedback,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _PrivacyHeaderBar extends StatelessWidget {
  const _PrivacyHeaderBar({
    required this.showAllChannels,
    required this.onToggleShowAll,
    required this.onCreateRoom,
  });

  final bool showAllChannels;
  final ValueChanged<bool> onToggleShowAll;
  final VoidCallback onCreateRoom;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surfaceContainerHighest.withValues(alpha: 0.6),
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                label: 'Private: Admins & Moderators Only',
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.lock,
                        size: 16,
                        color: colors.onPrimaryContainer,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Private: Admins & Moderators Only',
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onPrimaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Semantics(
                    toggled: showAllChannels,
                    label: 'Show all channels',
                    child: Tooltip(
                      message: 'Include channels not yet locked down to staff',
                      child: FilterChip(
                        selected: showAllChannels,
                        label: const Text('Show all channels'),
                        onSelected: onToggleShowAll,
                      ),
                    ),
                  ),
                  Semantics(
                    button: true,
                    label: 'New Private Staff Room',
                    child: Tooltip(
                      message: 'New Private Staff Room',
                      child: FilledButton.icon(
                        onPressed: onCreateRoom,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('New Private Staff Room'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NoPrivateChannelsView extends StatelessWidget {
  const _NoPrivateChannelsView({
    required this.hasAnyChannels,
    required this.onShowAll,
    required this.onCreateRoom,
  });

  final bool hasAnyChannels;
  final VoidCallback onShowAll;
  final VoidCallback onCreateRoom;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.lock_outline, size: 48),
            const SizedBox(height: 12),
            Text(
              'No private staff channels are locked down yet.',
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              hasAnyChannels
                  ? 'Create a new private staff room or show all channels to lock down an existing room.'
                  : 'Create a new private staff room to start backstage coordination.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                Tooltip(
                  message: 'Create a new private staff room',
                  child: FilledButton.icon(
                    onPressed: onCreateRoom,
                    icon: const Icon(Icons.add),
                    label: const Text('New Private Staff Room'),
                  ),
                ),
                if (hasAnyChannels)
                  Tooltip(
                    message: 'Show all channels to lock down an existing room',
                    child: OutlinedButton(
                      onPressed: onShowAll,
                      child: const Text('Show all channels'),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PhoneStaffLayout extends ConsumerWidget {
  const _PhoneStaffLayout({
    required this.community,
    required this.allChannels,
    required this.visibleChannels,
    required this.activeEntry,
    required this.isLockingChannel,
    required this.onSelectChannel,
    required this.onLockDownChannel,
    required this.onComposeThread,
    required this.onInspectAuthor,
    required this.onSwitchToForum,
    required this.isOffline,
    required this.onFeedback,
  });

  final CommunitySummary community;
  final List<StaffChannelEntry> allChannels;
  final List<StaffChannelEntry> visibleChannels;
  final StaffChannelEntry activeEntry;
  final bool isLockingChannel;
  final ValueChanged<int> onSelectChannel;
  final ValueChanged<HubChannel> onLockDownChannel;
  final VoidCallback onComposeThread;
  final Future<void> Function({
    required int? userId,
    required String? username,
    required String? platform,
  })
  onInspectAuthor;
  final VoidCallback onSwitchToForum;
  final bool Function() isOffline;
  final void Function(String message, {bool isError}) onFeedback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      children: [
        SizedBox(
          height: 56,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            itemCount: visibleChannels.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final entry = visibleChannels[index];
              final selected = entry.channel.id == activeEntry.channel.id;
              return Semantics(
                selected: selected,
                button: true,
                label: 'Staff channel ${entry.channel.name}',
                child: Tooltip(
                  message: entry.isPrivateToStaff
                      ? 'Private staff channel'
                      : 'Public channel (not locked to staff)',
                  child: ChoiceChip(
                    selected: selected,
                    avatar: Icon(
                      entry.isPrivateToStaff
                          ? Icons.lock
                          : Icons.lock_open_outlined,
                      size: 16,
                    ),
                    label: Text('#${entry.channel.name}'),
                    onSelected: (_) => onSelectChannel(entry.channel.id),
                  ),
                ),
              );
            },
          ),
        ),
        if (!activeEntry.isPrivateToStaff)
          _UnlockWarningBanner(
            channel: activeEntry.channel,
            isLocking: isLockingChannel,
            onLockDown: () => onLockDownChannel(activeEntry.channel),
          ),
        Expanded(
          child: activeEntry.channel.channelType == 'chat'
              ? _StaffChatLogView(
                  community: community,
                  channel: activeEntry.channel,
                  onInspectAuthor: onInspectAuthor,
                  onSwitchToForum: onSwitchToForum,
                )
              : _StaffForumFeedView(
                  community: community,
                  channel: activeEntry.channel,
                  onComposeThread: onComposeThread,
                  onInspectAuthor: onInspectAuthor,
                  onTapPost: (post) {
                    ref
                        .read(selectedStaffPostIdProvider.notifier)
                        .select(post.id);
                    unawaited(
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => _PhoneThreadDetailPage(
                            community: community,
                            postId: post.id,
                            isOffline: isOffline,
                            onFeedback: onFeedback,
                            onInspectAuthor: onInspectAuthor,
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _TabletStaffLayout extends ConsumerWidget {
  const _TabletStaffLayout({
    required this.community,
    required this.allChannels,
    required this.visibleChannels,
    required this.activeEntry,
    required this.isLockingChannel,
    required this.onSelectChannel,
    required this.onLockDownChannel,
    required this.onComposeThread,
    required this.onInspectAuthor,
    required this.onSwitchToForum,
    required this.isOffline,
    required this.onFeedback,
  });

  final CommunitySummary community;
  final List<StaffChannelEntry> allChannels;
  final List<StaffChannelEntry> visibleChannels;
  final StaffChannelEntry activeEntry;
  final bool isLockingChannel;
  final ValueChanged<int> onSelectChannel;
  final ValueChanged<HubChannel> onLockDownChannel;
  final VoidCallback onComposeThread;
  final Future<void> Function({
    required int? userId,
    required String? username,
    required String? platform,
  })
  onInspectAuthor;
  final VoidCallback onSwitchToForum;
  final bool Function() isOffline;
  final void Function(String message, {bool isError}) onFeedback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedPostId = ref.watch(selectedStaffPostIdProvider);
    final isChat = activeEntry.channel.channelType == 'chat';

    return Row(
      children: [
        SizedBox(
          width: 240,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                right: BorderSide(color: Theme.of(context).dividerColor),
              ),
            ),
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: visibleChannels.length,
              itemBuilder: (context, index) {
                final entry = visibleChannels[index];
                final selected = entry.channel.id == activeEntry.channel.id;
                return Semantics(
                  selected: selected,
                  button: true,
                  label: 'Staff channel ${entry.channel.name}',
                  child: ListTile(
                    selected: selected,
                    leading: Icon(
                      entry.isPrivateToStaff
                          ? Icons.lock
                          : Icons.lock_open_outlined,
                      size: 18,
                    ),
                    title: Text(
                      '#${entry.channel.name}',
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      entry.channel.channelType == 'chat'
                          ? 'Chat Log'
                          : 'Staff Threads',
                    ),
                    trailing: entry.isPrivateToStaff
                        ? null
                        : Tooltip(
                            message: 'Lock down to Staff',
                            child: IconButton(
                              icon: const Icon(Icons.shield_outlined, size: 18),
                              onPressed: isLockingChannel
                                  ? null
                                  : () => onLockDownChannel(entry.channel),
                            ),
                          ),
                    onTap: () => onSelectChannel(entry.channel.id),
                  ),
                );
              },
            ),
          ),
        ),
        Expanded(
          flex: 3,
          child: Column(
            children: [
              if (!activeEntry.isPrivateToStaff)
                _UnlockWarningBanner(
                  channel: activeEntry.channel,
                  isLocking: isLockingChannel,
                  onLockDown: () => onLockDownChannel(activeEntry.channel),
                ),
              Expanded(
                child: isChat
                    ? _StaffChatLogView(
                        community: community,
                        channel: activeEntry.channel,
                        onInspectAuthor: onInspectAuthor,
                        onSwitchToForum: onSwitchToForum,
                      )
                    : _StaffForumFeedView(
                        community: community,
                        channel: activeEntry.channel,
                        onComposeThread: onComposeThread,
                        onInspectAuthor: onInspectAuthor,
                        onTapPost: (post) => ref
                            .read(selectedStaffPostIdProvider.notifier)
                            .select(post.id),
                      ),
              ),
            ],
          ),
        ),
        if (!isChat)
          Expanded(
            flex: 4,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: Theme.of(context).dividerColor),
                ),
              ),
              child: selectedPostId == null
                  ? const EmptyView(
                      message: 'Select a staff thread to view replies.',
                    )
                  : _ThreadDetailPane(
                      community: community,
                      isOffline: isOffline,
                      onFeedback: onFeedback,
                      onInspectAuthor: onInspectAuthor,
                    ),
            ),
          ),
      ],
    );
  }
}

class _UnlockWarningBanner extends StatelessWidget {
  const _UnlockWarningBanner({
    required this.channel,
    required this.isLocking,
    required this.onLockDown,
  });

  final HubChannel channel;
  final bool isLocking;
  final VoidCallback onLockDown;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.errorContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: colors.onErrorContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '#${channel.name} is not locked down to staff yet.',
                style: TextStyle(color: colors.onErrorContainer),
              ),
            ),
            Tooltip(
              message: 'Deny member role view and chat permissions',
              child: FilledButton(
                onPressed: isLocking ? null : onLockDown,
                child: const Text('Lock down to Staff'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StaffForumFeedView extends ConsumerWidget {
  const _StaffForumFeedView({
    required this.community,
    required this.channel,
    required this.onComposeThread,
    required this.onInspectAuthor,
    required this.onTapPost,
  });

  final CommunitySummary community;
  final HubChannel channel;
  final VoidCallback onComposeThread;
  final Future<void> Function({
    required int? userId,
    required String? username,
    required String? platform,
  })
  onInspectAuthor;
  final ValueChanged<StaffThreadPost> onTapPost;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final postsAsync = ref.watch(staffForumPostsProvider);
    final selectedPostId = ref.watch(selectedStaffPostIdProvider);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '#${channel.name} — Staff Threads',
                  style: Theme.of(context).textTheme.titleMedium,
                  overflow: TextOverflow.ellipsis,
                ),
                Semantics(
                  button: true,
                  label: 'New Thread',
                  child: Tooltip(
                    message: 'Compose a new staff thread',
                    child: FilledButton.icon(
                      onPressed: onComposeThread,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('New Thread'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: postsAsync.when(
            loading: () => const LoadingView(),
            error: (error, stackTrace) => SingleChildScrollView(
              child: ErrorView(
                failure: error is Failure
                    ? error
                    : UnknownFailure(error, stackTrace),
                onRetry: () => ref.invalidate(staffForumPostsProvider),
              ),
            ),
            data: (posts) {
              if (posts.isEmpty) {
                return const EmptyView(
                  message: 'No staff threads yet. Start a shift handoff!',
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.all(12),
                itemCount: posts.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final post = posts[index];
                  final isSelected = post.id == selectedPostId;
                  return Card(
                    elevation: isSelected ? 2 : 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: isSelected
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).dividerColor,
                      ),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => onTapPost(post),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                if (post.isPinned) ...[
                                  const Icon(Icons.push_pin, size: 16),
                                  const SizedBox(width: 4),
                                ],
                                if (post.isLocked) ...[
                                  const Icon(Icons.lock, size: 16),
                                  const SizedBox(width: 4),
                                ],
                                Expanded(
                                  child: Text(
                                    post.title,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleSmall,
                                  ),
                                ),
                                Flexible(
                                  child: Text(
                                    '${post.replyCount} replies',
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.labelSmall,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              post.body,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                _AuthorChip(
                                  username: post.authorUsername,
                                  platform: post.authorPlatform,
                                  onTap: () => onInspectAuthor(
                                    userId: post.authorHubUserId,
                                    username: post.authorUsername,
                                    platform: post.authorPlatform,
                                  ),
                                ),
                                if (post.tags.isNotEmpty)
                                  Text(
                                    post.tags.map((t) => '#$t').join(' '),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.labelSmall,
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _PhoneThreadDetailPage extends StatelessWidget {
  const _PhoneThreadDetailPage({
    required this.community,
    required this.postId,
    required this.isOffline,
    required this.onFeedback,
    required this.onInspectAuthor,
  });

  final CommunitySummary community;
  final int postId;
  final bool Function() isOffline;
  final void Function(String message, {bool isError}) onFeedback;
  final Future<void> Function({
    required int? userId,
    required String? username,
    required String? platform,
  })
  onInspectAuthor;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Staff Thread')),
      body: _ThreadDetailPane(
        community: community,
        isOffline: isOffline,
        onFeedback: onFeedback,
        onInspectAuthor: onInspectAuthor,
      ),
    );
  }
}

class _ThreadDetailPane extends ConsumerStatefulWidget {
  const _ThreadDetailPane({
    required this.community,
    required this.isOffline,
    required this.onFeedback,
    required this.onInspectAuthor,
  });

  final CommunitySummary community;
  final bool Function() isOffline;
  final void Function(String message, {bool isError}) onFeedback;
  final Future<void> Function({
    required int? userId,
    required String? username,
    required String? platform,
  })
  onInspectAuthor;

  @override
  ConsumerState<_ThreadDetailPane> createState() => _ThreadDetailPaneState();
}

class _ThreadDetailPaneState extends ConsumerState<_ThreadDetailPane> {
  final TextEditingController _replyController = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _replyController.dispose();
    super.dispose();
  }

  Future<void> _submitReply(StaffThreadPost post) async {
    final body = _replyController.text.trim();
    if (body.isEmpty) {
      widget.onFeedback('Reply cannot be empty.', isError: true);
      return;
    }

    if (widget.isOffline()) {
      final clock = ref.read(clockProvider);
      final now = clock.now();
      await ref
          .read(syncQueueProvider)
          .enqueue(
            PendingWrite(
              id: 'staff-reply-${now.microsecondsSinceEpoch}',
              method: 'POST',
              path:
                  '/api/v1/community/${widget.community.id}/interact/forum/posts/${post.id}/replies',
              body: {'body': body},
              createdAt: now,
            ),
          );
      _replyController.clear();
      widget.onFeedback('Queued for sync when online.');
      return;
    }

    setState(() => _submitting = true);
    try {
      final repo = ref.read(waddlebotRepositoryProvider);
      final result = await repo.createForumReply(
        widget.community.id,
        post.id,
        body: body,
      );
      switch (result) {
        case Ok():
          _replyController.clear();
          ref.invalidate(staffForumPostDetailProvider);
          ref.invalidate(staffForumPostsProvider);
        case Err(:final failure):
          widget.onFeedback(
            ErrorView.messageForFailure(failure),
            isError: true,
          );
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final detailAsync = ref.watch(staffForumPostDetailProvider);

    return detailAsync.when(
      loading: () => const LoadingView(),
      error: (error, stackTrace) => ErrorView(
        failure: error is Failure ? error : UnknownFailure(error, stackTrace),
        onRetry: () => ref.invalidate(staffForumPostDetailProvider),
      ),
      data: (post) {
        if (post == null) {
          return const EmptyView(message: 'Thread not found.');
        }
        return Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    post.title,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  _AuthorChip(
                    username: post.authorUsername,
                    platform: post.authorPlatform,
                    onTap: () => widget.onInspectAuthor(
                      userId: post.authorHubUserId,
                      username: post.authorUsername,
                      platform: post.authorPlatform,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(post.body, style: Theme.of(context).textTheme.bodyLarge),
                  const Divider(height: 32),
                  Text(
                    'Replies (${post.replies.length})',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  if (post.replies.isEmpty)
                    const Text('No replies yet.')
                  else
                    for (final reply in post.replies)
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _AuthorChip(
                                username: reply.authorUsername,
                                platform: reply.authorPlatform,
                                onTap: () => widget.onInspectAuthor(
                                  userId: reply.authorHubUserId,
                                  username: reply.authorUsername,
                                  platform: reply.authorPlatform,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(reply.content),
                            ],
                          ),
                        ),
                      ),
                ],
              ),
            ),
            if (!post.isLocked)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        textField: true,
                        label: 'Reply to staff thread',
                        child: TextField(
                          controller: _replyController,
                          decoration: const InputDecoration(
                            hintText: 'Write a staff reply...',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Semantics(
                      button: true,
                      label: 'Send reply',
                      child: Tooltip(
                        message: 'Post reply',
                        child: IconButton.filled(
                          onPressed: _submitting
                              ? null
                              : () => _submitReply(post),
                          icon: const Icon(Icons.send),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _StaffChatLogView extends ConsumerWidget {
  const _StaffChatLogView({
    required this.community,
    required this.channel,
    required this.onInspectAuthor,
    required this.onSwitchToForum,
  });

  final CommunitySummary community;
  final HubChannel channel;
  final Future<void> Function({
    required int? userId,
    required String? username,
    required String? platform,
  })
  onInspectAuthor;
  final VoidCallback onSwitchToForum;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(staffChatHistoryProvider);
    final colors = Theme.of(context).colorScheme;

    return Column(
      children: [
        Material(
          color: colors.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(Icons.info_outline, color: colors.onSecondaryContainer),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Realtime Socket.io chat sending is not yet mounted on hub_api. Use a Staff Threads room for persisted staff messages today.',
                    style: TextStyle(color: colors.onSecondaryContainer),
                  ),
                ),
                const SizedBox(width: 8),
                Semantics(
                  button: true,
                  label: 'Use Staff Threads',
                  child: Tooltip(
                    message: 'Switch to or create a Staff Threads room',
                    child: FilledButton.tonal(
                      onPressed: onSwitchToForum,
                      child: const Text('Use Staff Threads'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: historyAsync.when(
            loading: () => const LoadingView(),
            error: (error, stackTrace) => ErrorView(
              failure: error is Failure
                  ? error
                  : UnknownFailure(error, stackTrace),
              onRetry: () => ref.invalidate(staffChatHistoryProvider),
            ),
            data: (messages) {
              if (messages.isEmpty) {
                return EmptyView(
                  message: 'No chat history recorded in #${channel.name}.',
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.all(12),
                itemCount: messages.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final msg = messages[index];
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _AuthorChip(
                            username: msg.senderUsername,
                            platform: msg.senderPlatform,
                            onTap: () => onInspectAuthor(
                              userId: msg.senderId,
                              username: msg.senderUsername,
                              platform: msg.senderPlatform,
                            ),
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
          ),
        ),
      ],
    );
  }
}

class _AuthorChip extends StatelessWidget {
  const _AuthorChip({
    required this.username,
    required this.platform,
    required this.onTap,
  });

  final String? username;
  final String? platform;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = username ?? 'Staff Member';
    return Semantics(
      button: true,
      label: 'Inspect reputation for $label',
      child: Tooltip(
        message: 'Inspect $label reputation',
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (platform != null) ...[
                  PlatformBadge(
                    platform: ChatPlatform.parse(platform),
                    compact: true,
                  ),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NewStaffRoomDialog extends ConsumerStatefulWidget {
  const _NewStaffRoomDialog({
    required this.communityId,
    required this.initialType,
    required this.onFeedback,
  });

  final String communityId;
  final String initialType;
  final void Function(String message, {bool isError}) onFeedback;

  @override
  ConsumerState<_NewStaffRoomDialog> createState() =>
      _NewStaffRoomDialogState();
}

class _NewStaffRoomDialogState extends ConsumerState<_NewStaffRoomDialog> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _descController = TextEditingController();
  late String _channelType = widget.initialType;
  bool _submitting = false;
  String? _errorText;

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _errorText = 'Room name is required.');
      return;
    }

    setState(() {
      _submitting = true;
      _errorText = null;
    });

    try {
      final repo = ref.read(waddlebotRepositoryProvider);
      final channelResult = await repo.createInteractionChannel(
        widget.communityId,
        name: name,
        description: _descController.text.trim(),
        channelType: _channelType,
      );

      final HubChannel createdChannel;
      switch (channelResult) {
        case Ok(:final value):
          createdChannel = value;
        case Err(:final failure):
          setState(() {
            _submitting = false;
            _errorText = ErrorView.messageForFailure(failure);
          });
          return;
      }

      final roles = await ref.read(communityRolesProvider.future);
      CommunityRole? memberRole;
      for (final role in roles) {
        if (role.name.toLowerCase() == 'member') {
          memberRole = role;
          break;
        }
      }

      if (memberRole == null) {
        widget.onFeedback(
          'Room "#${createdChannel.name}" created, but member role was not found. Manual permission lockdown is required.',
          isError: true,
        );
        if (mounted) Navigator.of(context).pop(true);
        return;
      }

      final overrideResult = await repo.updateChannelOverrides(
        widget.communityId,
        createdChannel.id,
        [
          {
            'community_role_id': memberRole.id,
            'grant_scopes': <String>[],
            'deny_scopes': _memberDenyScopes,
            'scope': 'permanent',
          },
        ],
      );

      switch (overrideResult) {
        case Ok():
          ref
              .read(selectedStaffChannelIdProvider.notifier)
              .select(createdChannel.id);
          ref.read(selectedStaffPostIdProvider.notifier).select(null);
          widget.onFeedback(
            'Created private staff room "#${createdChannel.name}".',
          );
          if (mounted) Navigator.of(context).pop(true);
        case Err(:final failure):
          widget.onFeedback(
            'Room "#${createdChannel.name}" created, but permission lockdown failed (${ErrorView.messageForFailure(failure)}). Manual permission lockdown is required.',
            isError: true,
          );
          if (mounted) Navigator.of(context).pop(true);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _errorText =
              'Failed to lock down room ($error). Manual permission lockdown is required.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New Private Staff Room'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _nameController,
              decoration: InputDecoration(
                labelText: 'Room name',
                hintText: 'e.g. mod-handoffs',
                errorText: _errorText,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _descController,
              decoration: const InputDecoration(
                labelText: 'Description (optional)',
              ),
            ),
            const SizedBox(height: 16),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: 'forum',
                  label: Text('Staff Threads (Live Send)'),
                ),
                ButtonSegment(value: 'chat', label: Text('Staff Chat Room')),
              ],
              selected: {_channelType},
              onSelectionChanged: (selection) =>
                  setState(() => _channelType = selection.first),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting
              ? null
              : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _create,
          child: const Text('Create Private Room'),
        ),
      ],
    );
  }
}

class _ComposeThreadDialog extends ConsumerStatefulWidget {
  const _ComposeThreadDialog({
    required this.communityId,
    required this.channel,
    required this.isOffline,
    required this.onFeedback,
  });

  final String communityId;
  final HubChannel channel;
  final bool Function() isOffline;
  final void Function(String message, {bool isError}) onFeedback;

  @override
  ConsumerState<_ComposeThreadDialog> createState() =>
      _ComposeThreadDialogState();
}

class _ComposeThreadDialogState extends ConsumerState<_ComposeThreadDialog> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _bodyController = TextEditingController();
  bool _submitting = false;
  String? _errorText;

  @override
  void dispose() {
    _titleController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _titleController.text.trim();
    final body = _bodyController.text.trim();
    if (title.isEmpty || body.isEmpty) {
      setState(() => _errorText = 'Title and message body are required.');
      return;
    }

    if (widget.isOffline()) {
      final clock = ref.read(clockProvider);
      final now = clock.now();
      await ref
          .read(syncQueueProvider)
          .enqueue(
            PendingWrite(
              id: 'staff-post-${now.microsecondsSinceEpoch}',
              method: 'POST',
              path:
                  '/api/v1/community/${widget.communityId}/interact/forum/${widget.channel.id}/posts',
              body: {'title': title, 'body': body},
              createdAt: now,
            ),
          );
      widget.onFeedback('Queued for sync when online.');
      if (mounted) Navigator.of(context).pop();
      return;
    }

    setState(() {
      _submitting = true;
      _errorText = null;
    });

    try {
      final repo = ref.read(waddlebotRepositoryProvider);
      final result = await repo.createForumPost(
        widget.communityId,
        widget.channel.id,
        title: title,
        body: body,
      );
      switch (result) {
        case Ok(:final value):
          ref.invalidate(staffForumPostsProvider);
          ref.read(selectedStaffPostIdProvider.notifier).select(value.id);
          widget.onFeedback('Staff thread posted.');
          if (mounted) Navigator.of(context).pop();
        case Err(:final failure):
          setState(() {
            _submitting = false;
            _errorText = ErrorView.messageForFailure(failure);
          });
      }
    } finally {
      if (mounted && _submitting) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('New Thread in #${widget.channel.name}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _titleController,
              decoration: InputDecoration(
                labelText: 'Thread title',
                errorText: _errorText,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _bodyController,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Message'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: const Text('Post Thread'),
        ),
      ],
    );
  }
}
