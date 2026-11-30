import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_offline/penguin_offline.dart';
import 'package:penguin_ui/penguin_ui.dart';

import '../../core/models/models.dart';
import '../../core/waddlebot_providers.dart';
import '../../core/widgets/platform_badge.dart';
import '../../core/widgets/user_reputation_sheet.dart';

/// Sibling app descriptor for Gazer (live streaming companion).
const SiblingApp gazerSiblingApp = SiblingApp(
  id: 'gazer',
  displayName: 'Gazer',
  applicationId: 'io.penguintech.gazer',
  scheme: 'io.penguintech.gazer',
);

/// Sibling app descriptor for Waddles (community hub).
const SiblingApp waddlesSiblingApp = SiblingApp(
  id: 'waddles',
  displayName: 'Waddles',
  applicationId: 'io.penguintech.waddles',
  scheme: 'io.penguintech.waddles',
);

/// Injectable provider for [SiblingAppLauncher] so widget tests can mock
/// `UrlLauncher` without touching platform channels.
final siblingAppLauncherProvider = Provider<SiblingAppLauncher>((ref) {
  return SiblingAppLauncher(
    metrics: ref.watch(metricsSinkProvider),
    traces: ref.watch(traceSinkProvider),
    log: ref.watch(loggerProvider),
  );
});

/// Live Ops command deck for active streamers, moderators, and admins.
class LiveOpsScreen extends ConsumerStatefulWidget {
  /// Creates a [LiveOpsScreen].
  const LiveOpsScreen({super.key});

  @override
  ConsumerState<LiveOpsScreen> createState() => _LiveOpsScreenState();
}

class _LiveOpsScreenState extends ConsumerState<LiveOpsScreen> {
  ChatPlatform? _selectedActivityPlatform;
  final Set<String> _cuttingDestinationIds = <String>{};
  bool _togglingAiChatter = false;

  Future<void> _refreshAll() async {
    ref.invalidate(communitiesProvider);
    ref.invalidate(connectedPlatformsProvider);
    ref.invalidate(streamStatusProvider);
    ref.invalidate(streamDestinationsProvider);
    ref.invalidate(liveBotEventsProvider);
    ref.invalidate(atRiskMembersProvider);
    ref.invalidate(softBansProvider);
    ref.invalidate(aiChatterConfigProvider);
  }

  void _showSnackBar(String message, {bool isError = false}) {
    if (!mounted) {
      return;
    }
    final colors = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? colors.error : null,
      ),
    );
  }

  Future<void> _confirmAndToggleForceCut(
    CommunitySummary community,
    StreamDestination destination,
    bool nextForceCut,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final actionLabel = nextForceCut ? 'Engage Force Cut' : 'Release Cut';
        return AlertDialog(
          title: Text('$actionLabel?'),
          content: Text(
            nextForceCut
                ? 'This will immediately cut the ${destination.platform} '
                      'restream (${destination.rtmpUrl}).'
                : 'This will restore the ${destination.platform} restream '
                      'destination.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(actionLabel),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) {
      return;
    }

    final connectivity = ref.read(connectivityProvider).value;
    if (connectivity == ConnectivityStatus.offline) {
      _showSnackBar(
        'Offline: cannot change Force Cut while disconnected.',
        isError: true,
      );
      return;
    }

    setState(() {
      _cuttingDestinationIds.add(destination.id);
    });

    try {
      final repo = ref.read(waddlebotRepositoryProvider);
      final result = await repo.forceCutDestination(
        community.id,
        destination.id,
        forceCut: nextForceCut,
      );
      switch (result) {
        case Ok():
          ref.invalidate(streamDestinationsProvider);
          ref.invalidate(streamStatusProvider);
          _showSnackBar(
            nextForceCut
                ? 'Force Cut engaged for ${destination.platform}.'
                : 'Force Cut released for ${destination.platform}.',
          );
        case Err(:final failure):
          _showSnackBar(ErrorView.messageForFailure(failure), isError: true);
      }
    } finally {
      if (mounted) {
        setState(() {
          _cuttingDestinationIds.remove(destination.id);
        });
      }
    }
  }

  Future<void> _toggleAiChatter(
    CommunitySummary community,
    AiChatterConfig current,
  ) async {
    final connectivity = ref.read(connectivityProvider).value;
    if (connectivity == ConnectivityStatus.offline) {
      _showSnackBar(
        'Offline: cannot update AI Chatter while disconnected.',
        isError: true,
      );
      return;
    }

    setState(() {
      _togglingAiChatter = true;
    });

    try {
      final repo = ref.read(waddlebotRepositoryProvider);
      final result = await repo.updateAiChatterConfig(
        community.id,
        enabled: !current.enabled,
      );
      switch (result) {
        case Ok(:final value):
          ref.invalidate(aiChatterConfigProvider);
          _showSnackBar(
            value.enabled ? 'AI Chatter enabled.' : 'AI Chatter paused.',
          );
        case Err(:final failure):
          _showSnackBar(ErrorView.messageForFailure(failure), isError: true);
      }
    } finally {
      if (mounted) {
        setState(() {
          _togglingAiChatter = false;
        });
      }
    }
  }

  Future<void> _openSiblingApp(SiblingApp app) async {
    final launcher = ref.read(siblingAppLauncherProvider);
    final outcome = await launcher.open(app);
    if (!mounted) {
      return;
    }
    if (outcome == LaunchOutcome.failed) {
      _showSnackBar(
        'Could not open ${app.displayName} or its store listing.',
        isError: true,
      );
    }
  }

  Future<void> _openBroadcastAnnouncementSheet(
    CommunitySummary community,
  ) async {
    final payload =
        await showModalBottomSheet<
          ({String title, String content, String type})
        >(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          builder: (_) => const _BroadcastAnnouncementSheet(),
        );

    if (payload == null || !mounted) {
      return;
    }

    if (payload.title.isEmpty || payload.content.isEmpty) {
      _showSnackBar(
        'Title and message are required to broadcast.',
        isError: true,
      );
      return;
    }

    final repo = ref.read(waddlebotRepositoryProvider);
    final created = await repo.createAnnouncement(
      community.id,
      title: payload.title,
      content: payload.content,
      announcementType: payload.type,
    );
    switch (created) {
      case Err(:final failure):
        _showSnackBar(ErrorView.messageForFailure(failure), isError: true);
        return;
      case Ok(:final value):
        final published = await repo.publishAnnouncement(
          community.id,
          value.id,
        );
        if (published case Err(:final failure)) {
          _showSnackBar(ErrorView.messageForFailure(failure), isError: true);
          return;
        }
        final broadcast = await repo.broadcastAnnouncement(
          community.id,
          value.id,
        );
        switch (broadcast) {
          case Ok():
            ref.invalidate(announcementsProvider);
            _showSnackBar('Announcement broadcast to connected platforms.');
          case Err(:final failure):
            _showSnackBar(ErrorView.messageForFailure(failure), isError: true);
        }
    }
  }

  Future<void> _openShoutoutCreatorModal(CommunitySummary community) async {
    final payload = await showDialog<({String platform, String username})>(
      context: context,
      builder: (_) => const _ShoutoutCreatorDialog(),
    );

    if (payload == null || !mounted) {
      return;
    }

    if (payload.username.isEmpty) {
      _showSnackBar('Creator username is required.', isError: true);
      return;
    }

    final repo = ref.read(waddlebotRepositoryProvider);
    final result = await repo.addShoutoutCreator(
      community.id,
      platform: payload.platform,
      username: payload.username,
    );
    switch (result) {
      case Ok(:final value):
        ref.invalidate(shoutoutCreatorsProvider);
        _showSnackBar(
          'Added ${value.platformUsername} (${value.platform}) to shoutouts.',
        );
      case Err(:final failure):
        _showSnackBar(ErrorView.messageForFailure(failure), isError: true);
    }
  }

  Future<void> _inspectActor(
    CommunitySummary community,
    LiveBotEvent event,
  ) async {
    final actor = event.actor?.trim();
    if (actor == null || actor.isEmpty) {
      return;
    }

    final member = await resolveCommunityMember(
      ref,
      communityId: community.id,
      username: actor,
    );
    if (!mounted) {
      return;
    }

    final platform = ChatPlatform.parse(event.platform);
    final subject = member != null
        ? ReputationSubject.fromMember(member).copyWith(platform: platform)
        : ReputationSubject(displayName: actor, platform: platform);

    await showUserReputationSheet(
      context,
      ref,
      communityId: community.id,
      subject: subject,
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(connectivityProvider);
    final communitiesAsync = ref.watch(communitiesProvider);
    final activeCommunity = ref.watch(activeCommunityProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Live Ops'),
        actions: [
          Semantics(
            label: 'Refresh Live Ops data',
            button: true,
            child: Tooltip(
              message: 'Refresh',
              child: IconButton(
                icon: const Icon(Icons.refresh),
                onPressed: _refreshAll,
              ),
            ),
          ),
        ],
      ),
      body: communitiesAsync.when(
        loading: () => const LoadingView(),
        error: (error, stackTrace) => ErrorView(
          failure: error is Failure
              ? error
              : UnknownFailure(error.toString(), stackTrace),
          onRetry: () => ref.invalidate(communitiesProvider),
        ),
        data: (communities) {
          if (communities.isEmpty || activeCommunity == null) {
            return const EmptyView(
              message: 'No communities connected to WaddleBot yet.',
            );
          }

          return AdaptiveLayout(
            phone: (context) =>
                _buildPhoneDeck(context, communities, activeCommunity),
            tablet: (context) =>
                _buildTabletDeck(context, communities, activeCommunity),
          );
        },
      ),
    );
  }

  Widget _buildPhoneDeck(
    BuildContext context,
    List<CommunitySummary> communities,
    CommunitySummary activeCommunity,
  ) {
    return RefreshIndicator(
      onRefresh: _refreshAll,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildCommunitySwitcher(context, communities, activeCommunity),
            const SizedBox(height: 12),
            _buildMisbehaviorBanner(context),
            const SizedBox(height: 12),
            _buildStreamStatusCard(context, activeCommunity),
            const SizedBox(height: 12),
            _buildConnectedPlatformsCard(context),
            const SizedBox(height: 12),
            _buildQuickActionsCard(context, activeCommunity),
            const SizedBox(height: 12),
            _buildLiveActivityCard(context, activeCommunity),
          ],
        ),
      ),
    );
  }

  Widget _buildTabletDeck(
    BuildContext context,
    List<CommunitySummary> communities,
    CommunitySummary activeCommunity,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 5,
          child: RefreshIndicator(
            onRefresh: _refreshAll,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildCommunitySwitcher(
                    context,
                    communities,
                    activeCommunity,
                  ),
                  const SizedBox(height: 12),
                  _buildStreamStatusCard(context, activeCommunity),
                  const SizedBox(height: 12),
                  _buildConnectedPlatformsCard(context),
                  const SizedBox(height: 12),
                  _buildQuickActionsCard(context, activeCommunity),
                ],
              ),
            ),
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(
          flex: 5,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildMisbehaviorBanner(context),
                const SizedBox(height: 12),
                _buildLiveActivityCard(context, activeCommunity),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCommunitySwitcher(
    BuildContext context,
    List<CommunitySummary> communities,
    CommunitySummary activeCommunity,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isStreamer = activeCommunity.isStreamerFocused;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                label: 'Select active community',
                child: DropdownButtonFormField<String>(
                  key: const Key('community_switcher_dropdown'),
                  initialValue: activeCommunity.id,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Community',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    for (final community in communities)
                      DropdownMenuItem<String>(
                        value: community.id,
                        child: Text(
                          community.displayName,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (selectedId) {
                    if (selectedId != null) {
                      ref
                          .read(selectedCommunityIdProvider.notifier)
                          .select(selectedId);
                    }
                  },
                ),
              ),
            ),
            const SizedBox(width: 12),
            Semantics(
              label: isStreamer
                  ? 'Streamer-focused community'
                  : 'General community',
              child: Tooltip(
                message: isStreamer
                    ? 'Streamer-focused community'
                    : 'General or corporate community',
                child: Chip(
                  avatar: Icon(
                    isStreamer ? Icons.live_tv_outlined : Icons.groups_outlined,
                    size: 16,
                    color: isStreamer
                        ? colors.onPrimaryContainer
                        : colors.onSecondaryContainer,
                  ),
                  label: Text(isStreamer ? 'Streamer' : 'Community'),
                  backgroundColor: isStreamer
                      ? colors.primaryContainer
                      : colors.secondaryContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMisbehaviorBanner(BuildContext context) {
    final atRiskAsync = ref.watch(atRiskMembersProvider);
    final softBansAsync = ref.watch(softBansProvider);

    final atRiskCount = atRiskAsync.value?.length ?? 0;
    final softBanCount = softBansAsync.value?.length ?? 0;
    final hasAlerts = atRiskCount > 0 || softBanCount > 0;
    final colors = Theme.of(context).colorScheme;

    return Semantics(
      label:
          'Misbehavior alerts: $atRiskCount at-risk users, '
          '$softBanCount active soft-bans. Tap to open Moderation.',
      button: true,
      child: Tooltip(
        message: 'Open Moderation & Reputation',
        child: Card(
          key: const Key('misbehavior_alert_banner'),
          color: hasAlerts
              ? colors.errorContainer
              : colors.surfaceContainerHighest,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => context.go('/moderation'),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(
                    hasAlerts
                        ? Icons.warning_amber_rounded
                        : Icons.verified_user_outlined,
                    color: hasAlerts
                        ? colors.onErrorContainer
                        : colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          hasAlerts
                              ? 'Moderation Attention Needed'
                              : 'Moderation Queue Clear',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(
                                color: hasAlerts
                                    ? colors.onErrorContainer
                                    : colors.onSurface,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$atRiskCount at-risk · $softBanCount soft-banned',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: hasAlerts
                                    ? colors.onErrorContainer
                                    : colors.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    color: hasAlerts
                        ? colors.onErrorContainer
                        : colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStreamStatusCard(
    BuildContext context,
    CommunitySummary community,
  ) {
    final statusAsync = ref.watch(streamStatusProvider);
    final destinationsAsync = ref.watch(streamDestinationsProvider);
    final colors = Theme.of(context).colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Live Stream & Restream',
                    style: Theme.of(context).textTheme.titleMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                statusAsync.when(
                  loading: () => const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  error: (_, _) => const Chip(label: Text('Status Error')),
                  data: (status) {
                    final isLive = status?.isStreaming ?? false;
                    return Semantics(
                      label: isLive ? 'Stream is LIVE' : 'Stream is OFFLINE',
                      child: Tooltip(
                        message: isLive
                            ? 'Live restream session active'
                            : 'No active stream session',
                        child: Container(
                          key: const Key('stream_status_pill'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: isLive
                                ? colors.error
                                : colors.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            isLive ? 'LIVE' : 'OFFLINE',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: isLive
                                      ? colors.onError
                                      : colors.onSurfaceVariant,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
            if (statusAsync.value case final status?) ...[
              const SizedBox(height: 6),
              Text(
                '${status.destinationsEnabled} enabled · '
                '${status.transcodeApplied ? 'Transcoding active' : 'Passthrough'}',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
            const SizedBox(height: 12),
            destinationsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (error, stackTrace) => ErrorView(
                failure: error is Failure
                    ? error
                    : UnknownFailure(error.toString(), stackTrace),
                onRetry: () => ref.invalidate(streamDestinationsProvider),
              ),
              data: (destinations) {
                if (destinations.isEmpty) {
                  return const Text('No restream destinations configured.');
                }
                return Column(
                  children: [
                    for (final dest in destinations)
                      _buildDestinationRow(context, community, dest),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDestinationRow(
    BuildContext context,
    CommunitySummary community,
    StreamDestination dest,
  ) {
    final busy = _cuttingDestinationIds.contains(dest.id);
    final platform = ChatPlatform.parse(dest.platform);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          PlatformBadge(platform: platform, compact: true),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dest.rtmpUrl,
                  style: Theme.of(context).textTheme.bodyMedium,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '${dest.maxResolution} · ${dest.videoCodec.toUpperCase()}'
                  '${dest.forceCut ? ' · CUT' : ''}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: dest.forceCut
                        ? Theme.of(context).colorScheme.error
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Semantics(
            label: 'Force Cut ${dest.platform} destination',
            toggled: dest.forceCut,
            child: Tooltip(
              message: dest.forceCut ? 'Release Force Cut' : 'Engage Force Cut',
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Force Cut',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                  const SizedBox(width: 4),
                  Switch(
                    key: Key('force_cut_switch_${dest.id}'),
                    value: dest.forceCut,
                    onChanged: busy
                        ? null
                        : (nextValue) => _confirmAndToggleForceCut(
                            community,
                            dest,
                            nextValue,
                          ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectedPlatformsCard(BuildContext context) {
    final platformsAsync = ref.watch(connectedPlatformsProvider);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Connected Platforms',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            platformsAsync.when(
              loading: () => const LinearProgressIndicator(),
              error: (error, _) => Text(
                error is Failure
                    ? ErrorView.messageForFailure(error)
                    : 'Unable to load connected platforms.',
              ),
              data: (platforms) {
                if (platforms.isEmpty) {
                  return const Text('No platforms connected.');
                }
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final item in platforms)
                      Chip(
                        avatar: PlatformBadge(
                          platform: ChatPlatform.parse(item.platform),
                          compact: true,
                        ),
                        label: Text(
                          '${ChatPlatform.parse(item.platform).label} '
                          '(${item.serverCount})'
                          '${item.isActive ? '' : ' · Off'}',
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickActionsCard(
    BuildContext context,
    CommunitySummary community,
  ) {
    final aiChatterAsync = ref.watch(aiChatterConfigProvider);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Quick Actions',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Semantics(
                  label: 'Broadcast announcement to connected platforms',
                  button: true,
                  child: Tooltip(
                    message: 'Create, publish, and broadcast an announcement',
                    child: FilledButton.tonalIcon(
                      key: const Key('quick_broadcast_button'),
                      onPressed: () =>
                          _openBroadcastAnnouncementSheet(community),
                      icon: const Icon(Icons.campaign_outlined),
                      label: const Text('Broadcast'),
                    ),
                  ),
                ),
                Semantics(
                  label: 'Add shoutout creator',
                  button: true,
                  child: Tooltip(
                    message: 'Add a creator to the auto-shoutout list',
                    child: FilledButton.tonalIcon(
                      key: const Key('quick_shoutout_button'),
                      onPressed: () => _openShoutoutCreatorModal(community),
                      icon: const Icon(Icons.star_outline),
                      label: const Text('Shoutout Creator'),
                    ),
                  ),
                ),
                Semantics(
                  label: 'Open Gazer streaming app',
                  button: true,
                  child: Tooltip(
                    message: 'Hand off to Gazer for streaming controls',
                    child: OutlinedButton.icon(
                      key: const Key('handoff_gazer_button'),
                      onPressed: () => _openSiblingApp(gazerSiblingApp),
                      icon: const Icon(Icons.videocam_outlined),
                      label: const Text('Gazer'),
                    ),
                  ),
                ),
                Semantics(
                  label: 'Open Waddles community app',
                  button: true,
                  child: Tooltip(
                    message: 'Hand off to Waddles for community hub',
                    child: OutlinedButton.icon(
                      key: const Key('handoff_waddles_button'),
                      onPressed: () => _openSiblingApp(waddlesSiblingApp),
                      icon: const Icon(Icons.groups_outlined),
                      label: const Text('Waddles'),
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 24),
            aiChatterAsync.when(
              loading: () => const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                title: Text('AI Chatter'),
                subtitle: Text('Loading configuration...'),
              ),
              error: (_, _) => const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.smart_toy_outlined),
                title: Text('AI Chatter'),
                subtitle: Text('AI Chatter unavailable for this community.'),
              ),
              data: (config) {
                if (config == null) {
                  return const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.smart_toy_outlined),
                    title: Text('AI Chatter'),
                    subtitle: Text(
                      'AI Chatter unavailable for this community.',
                    ),
                  );
                }
                return Semantics(
                  label: 'Toggle AI Chatter',
                  toggled: config.enabled,
                  child: Tooltip(
                    message: 'Enable or pause AI Chatter responses',
                    child: SwitchListTile(
                      key: const Key('ai_chatter_switch'),
                      contentPadding: EdgeInsets.zero,
                      secondary: const Icon(Icons.smart_toy_outlined),
                      title: const Text('AI Chatter'),
                      subtitle: Text(
                        config.enabled
                            ? 'Active (${config.maxResponsesPerWindow} max / '
                                  '${config.windowSeconds}s)'
                            : 'Paused',
                      ),
                      value: config.enabled,
                      onChanged: _togglingAiChatter
                          ? null
                          : (_) => _toggleAiChatter(community, config),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveActivityCard(
    BuildContext context,
    CommunitySummary community,
  ) {
    final eventsAsync = ref.watch(liveBotEventsProvider);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Live Bot Activity',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            eventsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (error, stackTrace) => ErrorView(
                failure: error is Failure
                    ? error
                    : UnknownFailure(error.toString(), stackTrace),
                onRetry: () => ref.invalidate(liveBotEventsProvider),
              ),
              data: (events) {
                final platforms = <ChatPlatform>{
                  for (final e in events) ChatPlatform.parse(e.platform),
                };
                final filtered = _selectedActivityPlatform == null
                    ? events
                    : events
                          .where(
                            (e) =>
                                ChatPlatform.parse(e.platform) ==
                                _selectedActivityPlatform,
                          )
                          .toList();

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          FilterChip(
                            label: const Text('All'),
                            selected: _selectedActivityPlatform == null,
                            onSelected: (_) {
                              setState(() {
                                _selectedActivityPlatform = null;
                              });
                            },
                          ),
                          for (final platform in platforms) ...[
                            const SizedBox(width: 8),
                            FilterChip(
                              label: Text(platform.label),
                              selected: _selectedActivityPlatform == platform,
                              onSelected: (selected) {
                                setState(() {
                                  _selectedActivityPlatform = selected
                                      ? platform
                                      : null;
                                });
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (filtered.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Text('No recent bot activity.'),
                      )
                    else
                      for (final event in filtered)
                        _buildActivityItem(context, community, event),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActivityItem(
    BuildContext context,
    CommunitySummary community,
    LiveBotEvent event,
  ) {
    final platform = ChatPlatform.parse(event.platform);
    final actor = event.actor?.trim();
    final hasActor = actor != null && actor.isNotEmpty;

    return Semantics(
      label: hasActor
          ? 'Inspect reputation for $actor'
          : 'Bot interaction on ${platform.label}',
      button: hasActor,
      child: Tooltip(
        message: hasActor ? 'Inspect $actor reputation' : platform.label,
        child: ListTile(
          key: Key('live_event_${event.id}'),
          contentPadding: EdgeInsets.zero,
          leading: PlatformBadge(platform: platform, compact: true),
          title: Text(
            hasActor ? actor : platform.label,
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (event.messageIn case final msgIn?) Text('In: $msgIn'),
              if (event.replyOut case final replyOut?)
                Text(
                  'Bot: $replyOut',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          trailing: hasActor ? const Icon(Icons.person_search_outlined) : null,
          onTap: hasActor ? () => _inspectActor(community, event) : null,
        ),
      ),
    );
  }
}

class _BroadcastAnnouncementSheet extends StatefulWidget {
  const _BroadcastAnnouncementSheet();

  @override
  State<_BroadcastAnnouncementSheet> createState() =>
      _BroadcastAnnouncementSheetState();
}

class _BroadcastAnnouncementSheetState
    extends State<_BroadcastAnnouncementSheet> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _contentController = TextEditingController();
  String _selectedType = 'general';

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Broadcast Announcement',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('announcement_title_field'),
            controller: _titleController,
            decoration: const InputDecoration(
              labelText: 'Title',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('announcement_content_field'),
            controller: _contentController,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Message',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _selectedType,
            decoration: const InputDecoration(
              labelText: 'Type',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: 'general', child: Text('General')),
              DropdownMenuItem(value: 'important', child: Text('Important')),
              DropdownMenuItem(value: 'event', child: Text('Event')),
              DropdownMenuItem(value: 'update', child: Text('Update')),
            ],
            onChanged: (value) {
              if (value != null) {
                setState(() {
                  _selectedType = value;
                });
              }
            },
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                key: const Key('announcement_submit_button'),
                onPressed: () => Navigator.of(context).pop((
                  title: _titleController.text.trim(),
                  content: _contentController.text.trim(),
                  type: _selectedType,
                )),
                icon: const Icon(Icons.campaign_outlined),
                label: const Text('Broadcast'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ShoutoutCreatorDialog extends StatefulWidget {
  const _ShoutoutCreatorDialog();

  @override
  State<_ShoutoutCreatorDialog> createState() => _ShoutoutCreatorDialogState();
}

class _ShoutoutCreatorDialogState extends State<_ShoutoutCreatorDialog> {
  final TextEditingController _usernameController = TextEditingController();
  String _selectedPlatform = 'twitch';

  @override
  void dispose() {
    _usernameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add Shoutout Creator'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _selectedPlatform,
            decoration: const InputDecoration(
              labelText: 'Platform',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: 'twitch', child: Text('Twitch')),
              DropdownMenuItem(value: 'youtube', child: Text('YouTube')),
              DropdownMenuItem(value: 'kick', child: Text('Kick')),
              DropdownMenuItem(value: 'discord', child: Text('Discord')),
            ],
            onChanged: (value) {
              if (value != null) {
                setState(() {
                  _selectedPlatform = value;
                });
              }
            },
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('shoutout_username_field'),
            controller: _usernameController,
            decoration: const InputDecoration(
              labelText: 'Creator Username',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('shoutout_submit_button'),
          onPressed: () => Navigator.of(context).pop((
            platform: _selectedPlatform,
            username: _usernameController.text.trim(),
          )),
          child: const Text('Add Creator'),
        ),
      ],
    );
  }
}
