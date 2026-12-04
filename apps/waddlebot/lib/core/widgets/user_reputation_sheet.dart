import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_offline/penguin_offline.dart';

import '../models/models.dart';
import '../waddlebot_providers.dart';
import 'platform_badge.dart';
import 'reputation_badge.dart';

/// Subject descriptor passed to [UserReputationSheet] and
/// [showUserReputationSheet].
class ReputationSubject {
  /// Creates a [ReputationSubject].
  const ReputationSubject({
    this.userId,
    this.userUuid,
    required this.displayName,
    this.platform,
    this.score,
    this.tier,
    this.role,
    this.isSoftBanned = false,
    this.belowSoftBanFloor = false,
    this.belowHardBanFloor = false,
  });

  /// Builds a [ReputationSubject] from a [CommunityMember].
  factory ReputationSubject.fromMember(
    CommunityMember member, {
    bool isSoftBanned = false,
    ReputationPolicyConfig? policy,
  }) {
    final score = member.reputation.score;
    return ReputationSubject(
      userId: member.id,
      userUuid: member.userId,
      displayName: member.username ?? 'Member #${member.id}',
      score: score,
      tier: member.reputation.label,
      role: member.role,
      isSoftBanned: isSoftBanned,
      belowSoftBanFloor: policy != null && score < policy.softBanFloor,
      belowHardBanFloor: policy != null && score < policy.hardBanFloor,
    );
  }

  /// Numeric hub user ID, if resolved.
  final int? userId;

  /// Public UUID of the user, if available.
  final String? userUuid;

  /// Display name shown in the sheet header.
  final String displayName;

  /// Source platform, if known.
  final ChatPlatform? platform;

  /// Current FICO-style reputation score (300–850), if known.
  final int? score;

  /// Current reputation tier label, if known.
  final String? tier;

  /// Current community role name, if known.
  final String? role;

  /// Whether the member currently has an active soft ban.
  final bool isSoftBanned;

  /// Whether [score] is below the community's soft-ban floor.
  final bool belowSoftBanFloor;

  /// Whether [score] is below the community's hard-ban floor.
  final bool belowHardBanFloor;

  /// Returns a copy with updated fields.
  ReputationSubject copyWith({
    int? userId,
    String? userUuid,
    String? displayName,
    ChatPlatform? platform,
    int? score,
    String? tier,
    String? role,
    bool? isSoftBanned,
    bool? belowSoftBanFloor,
    bool? belowHardBanFloor,
  }) {
    return ReputationSubject(
      userId: userId ?? this.userId,
      userUuid: userUuid ?? this.userUuid,
      displayName: displayName ?? this.displayName,
      platform: platform ?? this.platform,
      score: score ?? this.score,
      tier: tier ?? this.tier,
      role: role ?? this.role,
      isSoftBanned: isSoftBanned ?? this.isSoftBanned,
      belowSoftBanFloor: belowSoftBanFloor ?? this.belowSoftBanFloor,
      belowHardBanFloor: belowHardBanFloor ?? this.belowHardBanFloor,
    );
  }
}

/// Resolves a [CommunityMember] by [userId] or [username] using
/// [WaddleBotRepository.fetchMembers] when a chat/activity tap only has a
/// username or partial sender ID.
Future<CommunityMember?> resolveCommunityMember(
  WidgetRef ref, {
  required String communityId,
  int? userId,
  String? username,
}) async {
  final repo = ref.read(waddlebotRepositoryProvider);
  final result = await repo.fetchMembers(
    communityId,
    limit: 25,
    search: username,
  );
  if (result case Ok(:final value)) {
    for (final member in value.members) {
      if (userId != null && member.id == userId) {
        return member;
      }
      if (username != null &&
          member.username?.toLowerCase() == username.toLowerCase()) {
        return member;
      }
    }
    if (value.members.length == 1) {
      return value.members.first;
    }
  }
  return null;
}

/// Opens [UserReputationSheet] inside a modal bottom sheet for phone layouts.
Future<void> showUserReputationSheet(
  BuildContext context,
  WidgetRef ref, {
  required String communityId,
  required ReputationSubject subject,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) {
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        minChildSize: 0.45,
        maxChildSize: 0.95,
        builder: (_, controller) {
          return UserReputationSheet(
            communityId: communityId,
            subject: subject,
            scrollController: controller,
            onClose: () => Navigator.of(sheetContext).pop(),
          );
        },
      );
    },
  );
}

/// Interactive reputation & moderation inspector sheet.
///
/// Works both inside [showModalBottomSheet] on phone and embedded inside a
/// right-hand tablet detail pane. Fails loudly when offline on destructive
/// actions.
class UserReputationSheet extends ConsumerStatefulWidget {
  /// Creates a [UserReputationSheet].
  const UserReputationSheet({
    required this.communityId,
    required this.subject,
    this.scrollController,
    this.onClose,
    super.key,
  });

  /// Community public UUID.
  final String communityId;

  /// Initial subject to inspect.
  final ReputationSubject subject;

  /// Optional scroll controller provided by [DraggableScrollableSheet].
  final ScrollController? scrollController;

  /// Optional close callback (e.g., to dismiss a bottom sheet or tablet pane).
  final VoidCallback? onClose;

  @override
  ConsumerState<UserReputationSheet> createState() =>
      _UserReputationSheetState();
}

class _UserReputationSheetState extends ConsumerState<UserReputationSheet> {
  late ReputationSubject _subject;
  bool _busy = false;
  bool _resolving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _subject = widget.subject;
    if (_subject.userId == null) {
      unawaited(_resolveIfNeeded());
    }
  }

  @override
  void didUpdateWidget(covariant UserReputationSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.subject.userId != widget.subject.userId ||
        oldWidget.subject.displayName != widget.subject.displayName ||
        oldWidget.subject.score != widget.subject.score) {
      _subject = widget.subject;
      _errorMessage = null;
      if (_subject.userId == null) {
        unawaited(_resolveIfNeeded());
      }
    }
  }

  Future<void> _resolveIfNeeded() async {
    setState(() => _resolving = true);
    final member = await resolveCommunityMember(
      ref,
      communityId: widget.communityId,
      userId: _subject.userId,
      username: _subject.displayName,
    );
    if (!mounted) {
      return;
    }
    if (member != null) {
      setState(() {
        _subject = _subject.copyWith(
          userId: member.id,
          userUuid: member.userId,
          score: member.reputation.score,
          tier: member.reputation.label,
          role: member.role,
        );
        _resolving = false;
      });
    } else {
      setState(() => _resolving = false);
    }
  }

  bool _ensureOnlineForMutation() {
    final streamStatus = ref.read(connectivityProvider).value;
    final currentStatus = ref.read(connectivityMonitorProvider).current;
    if (streamStatus == ConnectivityStatus.offline ||
        currentStatus == ConnectivityStatus.offline) {
      const msg =
          'You are offline. Moderation actions require an active connection.';
      setState(() => _errorMessage = msg);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text(msg)));
      return false;
    }
    return true;
  }

  Future<void> _adjustScore({int? amount, int? setTo, String? reason}) async {
    final userId = _subject.userId;
    if (userId == null || !_ensureOnlineForMutation()) {
      return;
    }
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    final repo = ref.read(waddlebotRepositoryProvider);
    final result = await repo.adjustReputation(
      widget.communityId,
      userId,
      amount: amount,
      setTo: setTo,
      reason: reason,
    );
    if (!mounted) {
      return;
    }
    switch (result) {
      case Ok(:final value):
        setState(() {
          _subject = _subject.copyWith(score: value.score, tier: value.label);
          _busy = false;
        });
        ref
          ..invalidate(memberHistoryProvider(userId))
          ..invalidate(atRiskMembersProvider)
          ..invalidate(communityMembersProvider);
      case Err(:final failure):
        setState(() {
          _busy = false;
          _errorMessage = failure.message;
        });
    }
  }

  Future<void> _applySoftBan(Duration? duration) async {
    final userId = _subject.userId;
    if (userId == null || !_ensureOnlineForMutation()) {
      return;
    }
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    final expiresAt = duration == null
        ? null
        : ref.read(clockProvider).now().toUtc().add(duration).toIso8601String();
    final repo = ref.read(waddlebotRepositoryProvider);
    final result = await repo.setSoftBan(
      widget.communityId,
      userId,
      expiresAt: expiresAt,
    );
    if (!mounted) {
      return;
    }
    switch (result) {
      case Ok():
        setState(() {
          _subject = _subject.copyWith(isSoftBanned: true);
          _busy = false;
        });
        ref
          ..invalidate(softBansProvider)
          ..invalidate(atRiskMembersProvider);
      case Err(:final failure):
        setState(() {
          _busy = false;
          _errorMessage = failure.message;
        });
    }
  }

  Future<void> _clearSoftBan() async {
    final userId = _subject.userId;
    if (userId == null || !_ensureOnlineForMutation()) {
      return;
    }
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    final repo = ref.read(waddlebotRepositoryProvider);
    final result = await repo.clearSoftBan(widget.communityId, userId);
    if (!mounted) {
      return;
    }
    switch (result) {
      case Ok():
        setState(() {
          _subject = _subject.copyWith(isSoftBanned: false);
          _busy = false;
        });
        ref
          ..invalidate(softBansProvider)
          ..invalidate(atRiskMembersProvider);
      case Err(:final failure):
        setState(() {
          _busy = false;
          _errorMessage = failure.message;
        });
    }
  }

  Future<void> _changeRole(String role) async {
    final userId = _subject.userId;
    if (userId == null || !_ensureOnlineForMutation()) {
      return;
    }
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    final repo = ref.read(waddlebotRepositoryProvider);
    final result = await repo.updateMemberRole(
      widget.communityId,
      userId,
      role: role,
    );
    if (!mounted) {
      return;
    }
    switch (result) {
      case Ok():
        setState(() {
          _subject = _subject.copyWith(role: role);
          _busy = false;
        });
        ref.invalidate(communityMembersProvider);
      case Err(:final failure):
        setState(() {
          _busy = false;
          _errorMessage = failure.message;
        });
    }
  }

  Future<void> _removeMemberWithConfirm() async {
    final userId = _subject.userId;
    if (userId == null || !_ensureOnlineForMutation()) {
      return;
    }
    final reason = await showDialog<String?>(
      context: context,
      builder: (_) => _RemoveMemberDialog(displayName: _subject.displayName),
    );
    if (reason == null || !mounted) {
      return;
    }

    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    final repo = ref.read(waddlebotRepositoryProvider);
    final result = await repo.removeMember(
      widget.communityId,
      userId,
      reason: reason.isEmpty ? null : reason,
    );
    if (!mounted) {
      return;
    }
    switch (result) {
      case Ok():
        setState(() => _busy = false);
        ref
          ..invalidate(communityMembersProvider)
          ..invalidate(atRiskMembersProvider)
          ..invalidate(softBansProvider);
        widget.onClose?.call();
      case Err(:final failure):
        setState(() {
          _busy = false;
          _errorMessage = failure.message;
        });
    }
  }

  Future<void> _promptCustomScore() async {
    final result = await showDialog<(int, String)>(
      context: context,
      builder: (_) => _CustomScoreDialog(initialScore: _subject.score ?? 650),
    );
    if (result != null && mounted) {
      final (targetScore, reason) = result;
      await _adjustScore(
        setTo: targetScore,
        reason: reason.isEmpty ? null : reason,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final score = _subject.score ?? 650;
    final rep = ReputationScore.fromScore(score);
    final normalized = ((score - 300) / (850 - 300)).clamp(0.0, 1.0);
    final scoreColor = ReputationBadge.colorForScore(score);
    final userId = _subject.userId;

    return ListView(
      controller: widget.scrollController,
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_subject.displayName, style: theme.textTheme.titleLarge),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (_subject.platform != null)
                        PlatformBadge(platform: _subject.platform!),
                      if (_subject.role != null)
                        Chip(
                          label: Text(_subject.role!),
                          visualDensity: VisualDensity.compact,
                        ),
                      if (_subject.isSoftBanned)
                        Chip(
                          label: const Text('Soft-banned'),
                          backgroundColor: theme.colorScheme.errorContainer,
                          labelStyle: TextStyle(
                            color: theme.colorScheme.onErrorContainer,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            if (widget.onClose != null)
              IconButton(
                onPressed: widget.onClose,
                tooltip: 'Close',
                icon: const Icon(Icons.close),
              ),
          ],
        ),
        if (_errorMessage != null) ...[
          const SizedBox(height: 12),
          MaterialBanner(
            content: Text(_errorMessage!),
            backgroundColor: theme.colorScheme.errorContainer,
            actions: [
              TextButton(
                onPressed: () => setState(() => _errorMessage = null),
                child: const Text('Dismiss'),
              ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Reputation Score', style: theme.textTheme.titleSmall),
                    ReputationBadge(
                      score: score,
                      tierLabel: _subject.tier ?? rep.label,
                      belowSoftBanFloor: _subject.belowSoftBanFloor,
                      belowHardBanFloor: _subject.belowHardBanFloor,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: normalized,
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(4),
                  color: scoreColor,
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('300', style: theme.textTheme.labelSmall),
                    Text(
                      '${rep.tierMin}–${rep.tierMax} (${rep.label})',
                      style: theme.textTheme.labelSmall,
                    ),
                    Text('850', style: theme.textTheme.labelSmall),
                  ],
                ),
                if (_subject.belowSoftBanFloor || _subject.belowHardBanFloor)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _subject.belowHardBanFloor
                          ? 'Score is below the hard-ban floor.'
                          : 'Score is below the soft-ban floor.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text('Quick Actions', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        if (_resolving)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: LinearProgressIndicator(),
          )
        else if (userId == null)
          Text(
            'Member ID not linked yet; actions unavailable.',
            style: theme.textTheme.bodySmall,
          )
        else ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: _busy ? null : () => _adjustScore(amount: -50),
                child: const Text('-50'),
              ),
              OutlinedButton(
                onPressed: _busy ? null : () => _adjustScore(amount: -25),
                child: const Text('-25'),
              ),
              OutlinedButton(
                onPressed: _busy ? null : () => _adjustScore(amount: 10),
                child: const Text('+10'),
              ),
              FilledButton.tonal(
                onPressed: _busy ? null : _promptCustomScore,
                child: const Text('Custom Score'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_subject.isSoftBanned)
                FilledButton.icon(
                  onPressed: _busy ? null : _clearSoftBan,
                  icon: const Icon(Icons.lock_open_rounded),
                  label: const Text('Clear Soft-Ban'),
                )
              else
                PopupMenuButton<Duration?>(
                  enabled: !_busy,
                  onSelected: _applySoftBan,
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: Duration(hours: 1),
                      child: Text('Soft-Ban 1 hour'),
                    ),
                    PopupMenuItem(
                      value: Duration(hours: 24),
                      child: Text('Soft-Ban 24 hours'),
                    ),
                    PopupMenuItem(
                      value: Duration(days: 7),
                      child: Text('Soft-Ban 7 days'),
                    ),
                    PopupMenuItem(
                      value: null,
                      child: Text('Soft-Ban Indefinite'),
                    ),
                  ],
                  child: IgnorePointer(
                    child: FilledButton.tonalIcon(
                      onPressed: _busy ? null : () {},
                      icon: const Icon(Icons.gavel_rounded),
                      label: const Text('Soft-Ban'),
                    ),
                  ),
                ),
              PopupMenuButton<String>(
                enabled: !_busy,
                onSelected: _changeRole,
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'member', child: Text('Role: Member')),
                  PopupMenuItem(
                    value: 'moderator',
                    child: Text('Role: Moderator'),
                  ),
                  PopupMenuItem(value: 'admin', child: Text('Role: Admin')),
                ],
                child: IgnorePointer(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () {},
                    icon: const Icon(Icons.manage_accounts_rounded),
                    label: const Text('Change Role'),
                  ),
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                ),
                onPressed: _busy ? null : _removeMemberWithConfirm,
                icon: const Icon(Icons.person_remove_rounded),
                label: const Text('Remove'),
              ),
            ],
          ),
        ],
        const SizedBox(height: 20),
        Text('Reputation Ledger', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        if (userId == null)
          Text(
            'No ledger history available without a member ID.',
            style: theme.textTheme.bodySmall,
          )
        else
          _LedgerHistoryList(userId: userId),
      ],
    );
  }
}

class _LedgerHistoryList extends ConsumerWidget {
  const _LedgerHistoryList({required this.userId});

  final int userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(memberHistoryProvider(userId));
    return historyAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Text('Failed to load history: $err'),
      data: (entries) {
        if (entries.isEmpty) {
          return const Text('No reputation changes recorded yet.');
        }
        return Column(
          children: [
            for (final entry in entries)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  entry.delta >= 0
                      ? Icons.trending_up_rounded
                      : Icons.trending_down_rounded,
                  color: entry.delta >= 0
                      ? const Color(0xFF10B981)
                      : const Color(0xFFEF4444),
                ),
                title: Text(
                  '${entry.delta >= 0 ? '+' : ''}${entry.delta} (${entry.kind})',
                ),
                subtitle: Text(
                  'Actor: ${entry.actorType}'
                  '${entry.sourceEvent != null ? ' • ${entry.sourceEvent}' : ''}',
                ),
                trailing: entry.balanceAfter != null
                    ? Text('${entry.balanceAfter}')
                    : null,
              ),
          ],
        );
      },
    );
  }
}

class _RemoveMemberDialog extends StatefulWidget {
  const _RemoveMemberDialog({required this.displayName});

  final String displayName;

  @override
  State<_RemoveMemberDialog> createState() => _RemoveMemberDialogState();
}

class _RemoveMemberDialogState extends State<_RemoveMemberDialog> {
  final TextEditingController _reasonController = TextEditingController();

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Remove ${widget.displayName}?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('This deactivates the member from this community.'),
          const SizedBox(height: 12),
          TextField(
            controller: _reasonController,
            decoration: const InputDecoration(
              labelText: 'Reason (optional)',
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
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: () =>
              Navigator.of(context).pop(_reasonController.text.trim()),
          child: const Text('Remove'),
        ),
      ],
    );
  }
}

class _CustomScoreDialog extends StatefulWidget {
  const _CustomScoreDialog({required this.initialScore});

  final int initialScore;

  @override
  State<_CustomScoreDialog> createState() => _CustomScoreDialogState();
}

class _CustomScoreDialogState extends State<_CustomScoreDialog> {
  late final TextEditingController _scoreController = TextEditingController(
    text: widget.initialScore.toString(),
  );
  final TextEditingController _reasonController = TextEditingController();

  @override
  void dispose() {
    _scoreController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Set Reputation Score'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _scoreController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Score (300–850)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reasonController,
            decoration: const InputDecoration(
              labelText: 'Reason (optional)',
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
          onPressed: () {
            final parsed = int.tryParse(_scoreController.text.trim());
            if (parsed != null && parsed >= 300 && parsed <= 850) {
              Navigator.of(
                context,
              ).pop((parsed, _reasonController.text.trim()));
            }
          },
          child: const Text('Apply'),
        ),
      ],
    );
  }
}
