import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';

import '../../core/models/models.dart';
import '../../core/waddlebot_providers.dart';
import '../../core/widgets/reputation_badge.dart';
import '../../core/widgets/user_reputation_sheet.dart';

/// Moderation and reputation management screen.
///
/// Adapts between a tabbed phone layout (opening [showUserReputationSheet]
/// on selection) and a tablet split-pane layout with a persistent
/// [UserReputationSheet] inspector bound to [inspectedSubjectProvider].
class ModerationScreen extends ConsumerWidget {
  /// Creates a [ModerationScreen].
  const ModerationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final communitiesAsync = ref.watch(communitiesProvider);
    final activeCommunity = ref.watch(activeCommunityProvider);

    if (activeCommunity == null) {
      if (communitiesAsync.isLoading) {
        return Scaffold(
          appBar: AppBar(title: const Text('Moderation')),
          body: const LoadingView(),
        );
      }
      if (communitiesAsync.hasError) {
        final error = communitiesAsync.error ?? 'Unknown error';
        final failure = error is Failure
            ? error
            : UnknownFailure(
                error,
                communitiesAsync.stackTrace ?? StackTrace.current,
              );
        return Scaffold(
          appBar: AppBar(title: const Text('Moderation')),
          body: ErrorView(
            failure: failure,
            onRetry: () => ref.invalidate(communitiesProvider),
          ),
        );
      }
      return Scaffold(
        appBar: AppBar(title: const Text('Moderation')),
        body: _EmptyCommunityGuard(
          onGoToLive: () {
            GoRouter.maybeOf(context)?.go('/live');
          },
        ),
      );
    }

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Moderation'),
          actions: [
            Semantics(
              button: true,
              label: 'Reputation policy settings',
              child: Tooltip(
                message: 'Reputation policy settings',
                child: TextButton.icon(
                  onPressed: () {
                    unawaited(
                      showReputationPolicySheet(
                        context,
                        communityId: activeCommunity.id,
                      ),
                    );
                  },
                  icon: const Icon(Icons.tune_rounded),
                  label: const Text('Policy'),
                ),
              ),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'At-Risk'),
              Tab(text: 'Soft-Bans'),
              Tab(text: 'Members & Reports'),
            ],
          ),
        ),
        body: AdaptiveLayout(
          phone: (_) => _ModerationTabViews(communityId: activeCommunity.id),
          tablet: (_) => _TabletModerationBody(communityId: activeCommunity.id),
        ),
      ),
    );
  }
}

class _EmptyCommunityGuard extends StatelessWidget {
  const _EmptyCommunityGuard({required this.onGoToLive});

  final VoidCallback onGoToLive;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.shield_outlined,
              size: 56,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            const EmptyView(
              message:
                  'No active community selected. Connect or select a community on Live first.',
            ),
            const SizedBox(height: 16),
            Semantics(
              button: true,
              label: 'Go to Live view to select a community',
              child: Tooltip(
                message: 'Open Live view',
                child: FilledButton.icon(
                  onPressed: onGoToLive,
                  icon: const Icon(Icons.sensors_rounded),
                  label: const Text('Go to Live'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabletModerationBody extends ConsumerWidget {
  const _TabletModerationBody({required this.communityId});

  final String communityId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inspected = ref.watch(inspectedSubjectProvider);
    final theme = Theme.of(context);

    return Row(
      children: [
        Expanded(child: _ModerationTabViews(communityId: communityId)),
        const VerticalDivider(width: 1),
        Expanded(
          child: inspected == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.person_search_rounded,
                          size: 48,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: 12),
                        const EmptyView(
                          message:
                              'Select a member to inspect their reputation and moderation report.',
                        ),
                      ],
                    ),
                  ),
                )
              : UserReputationSheet(
                  key: ValueKey(
                    '$communityId:${inspected.userId ?? inspected.displayName}',
                  ),
                  communityId: communityId,
                  subject: inspected,
                  onClose: () =>
                      ref.read(inspectedSubjectProvider.notifier).select(null),
                ),
        ),
      ],
    );
  }
}

class _ModerationTabViews extends StatelessWidget {
  const _ModerationTabViews({required this.communityId});

  final String communityId;

  @override
  Widget build(BuildContext context) {
    return TabBarView(
      children: [
        _AtRiskTab(communityId: communityId),
        _SoftBansTab(communityId: communityId),
        _MembersTab(communityId: communityId),
      ],
    );
  }
}

void _openInspector(
  BuildContext context,
  WidgetRef ref,
  String communityId,
  ReputationSubject subject,
) {
  final formFactor = FormFactor.of(context);
  if (formFactor == FormFactor.phone) {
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

Future<int?> _resolveNumericUserId(
  WidgetRef ref, {
  required String communityId,
  String? rawUserId,
  required String displayName,
}) async {
  final parsed = rawUserId != null ? int.tryParse(rawUserId) : null;
  if (parsed != null) {
    return parsed;
  }
  final member = await resolveCommunityMember(
    ref,
    communityId: communityId,
    username: displayName,
  );
  return member?.id;
}

class _AtRiskTab extends ConsumerStatefulWidget {
  const _AtRiskTab({required this.communityId});

  final String communityId;

  @override
  ConsumerState<_AtRiskTab> createState() => _AtRiskTabState();
}

class _AtRiskTabState extends ConsumerState<_AtRiskTab> {
  String? _busyKey;

  Future<void> _quickSoftBan(AtRiskMember member) async {
    final key = member.userId ?? member.displayName;
    setState(() => _busyKey = key);
    final userId = await _resolveNumericUserId(
      ref,
      communityId: widget.communityId,
      rawUserId: member.userId,
      displayName: member.displayName,
    );
    if (!mounted) {
      return;
    }
    if (userId == null) {
      setState(() => _busyKey = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not resolve member ID for ${member.displayName}.',
          ),
        ),
      );
      return;
    }
    final repo = ref.read(waddlebotRepositoryProvider);
    final result = await repo.setSoftBan(widget.communityId, userId);
    if (!mounted) {
      return;
    }
    setState(() => _busyKey = null);
    switch (result) {
      case Ok():
        ref
          ..invalidate(softBansProvider)
          ..invalidate(atRiskMembersProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Soft-banned ${member.displayName}.')),
        );
      case Err(:final failure):
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final atRiskAsync = ref.watch(atRiskMembersProvider);

    return atRiskAsync.when(
      loading: () => const LoadingView(),
      error: (error, stackTrace) => ErrorView(
        failure: error is Failure ? error : UnknownFailure(error, stackTrace),
        onRetry: () => ref.invalidate(atRiskMembersProvider),
      ),
      data: (members) {
        if (members.isEmpty) {
          return const EmptyView(message: 'No at-risk members right now.');
        }
        final sorted = [...members]..sort((a, b) => a.score.compareTo(b.score));
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: sorted.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            final member = sorted[index];
            final itemKey = member.userId ?? member.displayName;
            final isBusy = _busyKey == itemKey;
            final subject = ReputationSubject(
              userUuid: member.userId,
              displayName: member.displayName,
              score: member.score,
              tier: member.tier,
              belowSoftBanFloor: member.belowSoftBanFloor,
              belowHardBanFloor: member.belowHardBanFloor,
            );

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
                            member.displayName,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        ReputationBadge(
                          score: member.score,
                          tierLabel: member.tier,
                          belowSoftBanFloor: member.belowSoftBanFloor,
                          belowHardBanFloor: member.belowHardBanFloor,
                        ),
                      ],
                    ),
                    if (member.belowHardBanFloor ||
                        member.belowSoftBanFloor) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          if (member.belowHardBanFloor)
                            const _FloorPill(
                              label: 'Below Hard-Ban Floor',
                              color: Color(0xFFEF4444),
                            ),
                          if (member.belowSoftBanFloor)
                            const _FloorPill(
                              label: 'Below Soft-Ban Floor',
                              color: Color(0xFFF59E0B),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        Semantics(
                          button: true,
                          label: 'Inspect report for ${member.displayName}',
                          child: Tooltip(
                            message: 'Inspect reputation report',
                            child: OutlinedButton.icon(
                              onPressed: () => _openInspector(
                                context,
                                ref,
                                widget.communityId,
                                subject,
                              ),
                              icon: const Icon(Icons.fact_check_outlined),
                              label: const Text('Inspect Report'),
                            ),
                          ),
                        ),
                        Semantics(
                          button: true,
                          label: 'Quick soft-ban ${member.displayName}',
                          child: Tooltip(
                            message: 'Apply soft-ban',
                            child: FilledButton.tonalIcon(
                              onPressed: isBusy
                                  ? null
                                  : () => unawaited(_quickSoftBan(member)),
                              icon: const Icon(Icons.block_rounded),
                              label: Text(isBusy ? 'Banning...' : 'Soft-Ban'),
                            ),
                          ),
                        ),
                      ],
                    ),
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

class _FloorPill extends StatelessWidget {
  const _FloorPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _SoftBansTab extends ConsumerStatefulWidget {
  const _SoftBansTab({required this.communityId});

  final String communityId;

  @override
  ConsumerState<_SoftBansTab> createState() => _SoftBansTabState();
}

class _SoftBansTabState extends ConsumerState<_SoftBansTab> {
  String? _busyKey;

  Future<void> _confirmAndClear(SoftBanEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clear Soft-Ban'),
        content: Text(
          'Clear the active soft-ban for ${entry.displayName}? They will be eligible for giveaways and events again.',
        ),
        actions: [
          Semantics(
            button: true,
            label: 'Cancel clearing soft-ban',
            child: Tooltip(
              message: 'Cancel',
              child: TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
            ),
          ),
          Semantics(
            button: true,
            label: 'Confirm clear soft-ban for ${entry.displayName}',
            child: Tooltip(
              message: 'Confirm clear soft-ban',
              child: FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Confirm Clear'),
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }

    final key = entry.userId ?? entry.displayName;
    setState(() => _busyKey = key);
    final userId = await _resolveNumericUserId(
      ref,
      communityId: widget.communityId,
      rawUserId: entry.userId,
      displayName: entry.displayName,
    );
    if (!mounted) {
      return;
    }
    if (userId == null) {
      setState(() => _busyKey = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not resolve member ID for ${entry.displayName}.',
          ),
        ),
      );
      return;
    }
    final repo = ref.read(waddlebotRepositoryProvider);
    final result = await repo.clearSoftBan(widget.communityId, userId);
    if (!mounted) {
      return;
    }
    setState(() => _busyKey = null);
    switch (result) {
      case Ok():
        ref
          ..invalidate(softBansProvider)
          ..invalidate(atRiskMembersProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Soft-ban cleared for ${entry.displayName}.')),
        );
      case Err(:final failure):
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  String _formatExpiry(DateTime? expiresAt) {
    if (expiresAt == null) {
      return 'Indefinite';
    }
    final utc = expiresAt.toUtc();
    final month = utc.month.toString().padLeft(2, '0');
    final day = utc.day.toString().padLeft(2, '0');
    final hour = utc.hour.toString().padLeft(2, '0');
    final minute = utc.minute.toString().padLeft(2, '0');
    return '${utc.year}-$month-$day $hour:$minute UTC';
  }

  @override
  Widget build(BuildContext context) {
    final softBansAsync = ref.watch(softBansProvider);

    return softBansAsync.when(
      loading: () => const LoadingView(),
      error: (error, stackTrace) => ErrorView(
        failure: error is Failure ? error : UnknownFailure(error, stackTrace),
        onRetry: () => ref.invalidate(softBansProvider),
      ),
      data: (entries) {
        if (entries.isEmpty) {
          return const EmptyView(message: 'No active soft-bans.');
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: entries.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            final entry = entries[index];
            final itemKey = entry.userId ?? entry.displayName;
            final isBusy = _busyKey == itemKey;
            final subject = ReputationSubject(
              userUuid: entry.userId,
              displayName: entry.displayName,
              isSoftBanned: true,
            );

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
                            entry.displayName,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        Chip(
                          label: Text('By: ${entry.setByType}'),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Reason: ${entry.reason}',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Expires: ${_formatExpiry(entry.expiresAt)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        Semantics(
                          button: true,
                          label: 'Inspect report for ${entry.displayName}',
                          child: Tooltip(
                            message: 'Inspect reputation report',
                            child: OutlinedButton.icon(
                              onPressed: () => _openInspector(
                                context,
                                ref,
                                widget.communityId,
                                subject,
                              ),
                              icon: const Icon(Icons.fact_check_outlined),
                              label: const Text('Inspect Report'),
                            ),
                          ),
                        ),
                        Semantics(
                          button: true,
                          label: 'Clear soft-ban for ${entry.displayName}',
                          child: Tooltip(
                            message: 'Clear soft-ban',
                            child: FilledButton.tonalIcon(
                              onPressed: isBusy
                                  ? null
                                  : () => unawaited(_confirmAndClear(entry)),
                              icon: const Icon(Icons.lock_open_rounded),
                              label: Text(
                                isBusy ? 'Clearing...' : 'Clear Soft-Ban',
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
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

class _MembersTab extends ConsumerStatefulWidget {
  const _MembersTab({required this.communityId});

  final String communityId;

  @override
  ConsumerState<_MembersTab> createState() => _MembersTabState();
}

class _MembersTabState extends ConsumerState<_MembersTab> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _searchController.text = ref.read(membersSearchProvider);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final roleFilter = ref.watch(membersRoleFilterProvider);
    final membersAsync = ref.watch(communityMembersProvider);
    final policy = ref.watch(reputationConfigProvider).value;
    final softBans = ref.watch(softBansProvider).value ?? const [];
    final softBannedIds = {
      for (final b in softBans)
        if (b.userId != null) b.userId!,
    };
    final softBannedNames = {
      for (final b in softBans) b.displayName.toLowerCase(),
    };

    const roleOptions = <(String?, String)>[
      (null, 'All'),
      ('admin', 'admin'),
      ('moderator', 'moderator'),
      ('member', 'member'),
    ];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Semantics(
            label: 'Search community members',
            textField: true,
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search members by username...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : Tooltip(
                        message: 'Clear search',
                        child: IconButton(
                          icon: const Icon(Icons.clear_rounded),
                          onPressed: () {
                            _searchController.clear();
                            ref
                                .read(membersSearchProvider.notifier)
                                .setQuery('');
                            setState(() {});
                          },
                        ),
                      ),
                border: const OutlineInputBorder(),
              ),
              onChanged: (value) {
                ref.read(membersSearchProvider.notifier).setQuery(value);
                setState(() {});
              },
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              for (final (value, label) in roleOptions) ...[
                Semantics(
                  button: true,
                  selected: roleFilter == value,
                  label: 'Filter role $label',
                  child: Tooltip(
                    message: 'Filter by $label',
                    child: ChoiceChip(
                      label: Text(label),
                      selected: roleFilter == value,
                      onSelected: (_) {
                        ref
                            .read(membersRoleFilterProvider.notifier)
                            .setRole(value);
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: membersAsync.when(
            loading: () => const LoadingView(),
            error: (error, stackTrace) => ErrorView(
              failure: error is Failure
                  ? error
                  : UnknownFailure(error, stackTrace),
              onRetry: () => ref.invalidate(communityMembersProvider),
            ),
            data: (page) {
              if (page.members.isEmpty) {
                return const EmptyView(
                  message: 'No members match the current filters.',
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: page.members.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final member = page.members[index];
                  final name = member.username ?? 'Member #${member.id}';
                  final isSoftBanned =
                      (member.userId != null &&
                          softBannedIds.contains(member.userId)) ||
                      softBannedNames.contains(name.toLowerCase());
                  final subject = ReputationSubject.fromMember(
                    member,
                    isSoftBanned: isSoftBanned,
                    policy: policy,
                  );

                  return Semantics(
                    button: true,
                    label: 'Inspect member $name',
                    child: Card(
                      child: ListTile(
                        onTap: () => _openInspector(
                          context,
                          ref,
                          widget.communityId,
                          subject,
                        ),
                        title: Text(name),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Chip(
                                label: Text(member.role ?? 'member'),
                                visualDensity: VisualDensity.compact,
                              ),
                              ReputationBadge(
                                score: member.reputation.score,
                                tierLabel: member.reputation.shortLabel,
                                belowSoftBanFloor: subject.belowSoftBanFloor,
                                belowHardBanFloor: subject.belowHardBanFloor,
                              ),
                            ],
                          ),
                        ),
                        trailing: const Tooltip(
                          message: 'Open reputation report',
                          child: Icon(Icons.chevron_right_rounded),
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

/// Opens [ReputationPolicySheet] inside a modal bottom sheet.
Future<void> showReputationPolicySheet(
  BuildContext context, {
  required String communityId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) {
      return Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
        ),
        child: ReputationPolicySheet(communityId: communityId),
      );
    },
  );
}

/// Modal sheet for viewing and updating community reputation thresholds and
/// auto-ban switches.
class ReputationPolicySheet extends ConsumerStatefulWidget {
  /// Creates a [ReputationPolicySheet].
  const ReputationPolicySheet({required this.communityId, super.key});

  /// Community public UUID.
  final String communityId;

  @override
  ConsumerState<ReputationPolicySheet> createState() =>
      _ReputationPolicySheetState();
}

class _ReputationPolicySheetState extends ConsumerState<ReputationPolicySheet> {
  final TextEditingController _hardBanController = TextEditingController();
  final TextEditingController _softBanController = TextEditingController();
  final TextEditingController _atRiskController = TextEditingController();

  bool _initialized = false;
  bool _softBanEnabled = false;
  bool _hardBanEnabled = false;
  bool _saving = false;
  String? _validationError;

  @override
  void dispose() {
    _hardBanController.dispose();
    _softBanController.dispose();
    _atRiskController.dispose();
    super.dispose();
  }

  void _syncFromConfig(ReputationPolicyConfig config) {
    if (_initialized) {
      return;
    }
    _initialized = true;
    _softBanEnabled = config.softBanEnabled;
    _hardBanEnabled = config.hardBanEnabled;
    _hardBanController.text = '${config.hardBanFloor}';
    _softBanController.text = '${config.softBanFloor}';
    _atRiskController.text = '${config.atRiskThreshold}';
  }

  Future<void> _save() async {
    final hardBanFloor = int.tryParse(_hardBanController.text.trim());
    final softBanFloor = int.tryParse(_softBanController.text.trim());
    final atRiskThreshold = int.tryParse(_atRiskController.text.trim());

    if (hardBanFloor == null ||
        softBanFloor == null ||
        atRiskThreshold == null) {
      setState(() {
        _validationError =
            'All threshold fields must be whole numbers between 300 and 850.';
      });
      return;
    }

    if (hardBanFloor < 300 ||
        atRiskThreshold > 850 ||
        !(hardBanFloor < softBanFloor && softBanFloor < atRiskThreshold)) {
      setState(() {
        _validationError =
            'Thresholds must satisfy: 300 <= hard-ban floor < soft-ban floor < at-risk threshold <= 850.';
      });
      return;
    }

    setState(() {
      _saving = true;
      _validationError = null;
    });

    final repo = ref.read(waddlebotRepositoryProvider);
    final result = await repo.updateReputationConfig(
      widget.communityId,
      softBanEnabled: _softBanEnabled,
      softBanFloor: softBanFloor,
      hardBanEnabled: _hardBanEnabled,
      hardBanFloor: hardBanFloor,
      atRiskThreshold: atRiskThreshold,
    );

    if (!mounted) {
      return;
    }

    setState(() => _saving = false);
    switch (result) {
      case Ok():
        ref
          ..invalidate(reputationConfigProvider)
          ..invalidate(atRiskMembersProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Reputation policy updated.')),
        );
        Navigator.of(context).pop();
      case Err(:final failure):
        setState(() => _validationError = failure.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final configAsync = ref.watch(reputationConfigProvider);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: configAsync.when(
          loading: () => const SizedBox(height: 220, child: LoadingView()),
          error: (error, stackTrace) => SizedBox(
            height: 260,
            child: ErrorView(
              failure: error is Failure
                  ? error
                  : UnknownFailure(error, stackTrace),
              onRetry: () => ref.invalidate(reputationConfigProvider),
            ),
          ),
          data: (config) {
            if (config == null) {
              return const SizedBox(
                height: 200,
                child: EmptyView(
                  message:
                      'No reputation policy configured for this community.',
                ),
              );
            }
            _syncFromConfig(config);

            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Reputation Policy',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      Semantics(
                        button: true,
                        label: 'Close policy sheet',
                        child: Tooltip(
                          message: 'Close',
                          child: IconButton(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Semantics(
                    toggled: _softBanEnabled,
                    label: 'Toggle automatic soft-ban',
                    child: SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Auto Soft-Ban'),
                      subtitle: const Text(
                        'Automatically soft-ban members below the soft-ban floor.',
                      ),
                      value: _softBanEnabled,
                      onChanged: _saving
                          ? null
                          : (value) => setState(() => _softBanEnabled = value),
                    ),
                  ),
                  Semantics(
                    toggled: _hardBanEnabled,
                    label: 'Toggle automatic hard-ban',
                    child: SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Auto Hard-Ban'),
                      subtitle: const Text(
                        'Automatically hard-ban members below the hard-ban floor.',
                      ),
                      value: _hardBanEnabled,
                      onChanged: _saving
                          ? null
                          : (value) => setState(() => _hardBanEnabled = value),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Semantics(
                    label: 'Hard-ban floor',
                    textField: true,
                    child: TextField(
                      controller: _hardBanController,
                      enabled: !_saving,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Hard-Ban Floor (300–850)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Semantics(
                    label: 'Soft-ban floor',
                    textField: true,
                    child: TextField(
                      controller: _softBanController,
                      enabled: !_saving,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Soft-Ban Floor (300–850)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Semantics(
                    label: 'At-risk threshold',
                    textField: true,
                    child: TextField(
                      controller: _atRiskController,
                      enabled: !_saving,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'At-Risk Threshold (300–850)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  if (_validationError != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _validationError!,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: Semantics(
                      button: true,
                      label: 'Save reputation policy',
                      child: Tooltip(
                        message: 'Save policy',
                        child: FilledButton(
                          onPressed: _saving ? null : () => unawaited(_save()),
                          child: Text(_saving ? 'Saving...' : 'Save Policy'),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
