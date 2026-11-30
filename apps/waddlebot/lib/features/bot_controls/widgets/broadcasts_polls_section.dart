import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';

import '../../../core/models/models.dart';
import '../../../core/waddlebot_providers.dart';
import 'bot_controls_helpers.dart';

/// Sub-section 4: Quick community settings, announcements, and polls.
class BroadcastsPollsSection extends ConsumerWidget {
  /// Creates a [BroadcastsPollsSection] for [communityId].
  const BroadcastsPollsSection({required this.communityId, super.key});

  /// Active community UUID.
  final String communityId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CommunitySettingsCard(communityId: communityId),
          const SizedBox(height: 16),
          _AnnouncementsCard(communityId: communityId),
          const SizedBox(height: 16),
          _PollsCard(communityId: communityId),
        ],
      ),
    );
  }
}

class _CommunitySettingsCard extends ConsumerWidget {
  const _CommunitySettingsCard({required this.communityId});

  final String communityId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsAsync = ref.watch(communitySettingsProvider);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Community Settings',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            settingsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: LoadingView(),
              ),
              error: (err, st) => ErrorView(
                failure: err is Failure ? err : UnknownFailure(err, st),
                onRetry: () => ref.invalidate(communitySettingsProvider),
              ),
              data: (settings) {
                if (settings == null) {
                  return const EmptyView(
                    message: 'Community settings unavailable.',
                  );
                }
                return _CommunitySettingsForm(
                  key: ValueKey('community-settings-$communityId'),
                  communityId: communityId,
                  initialSettings: settings,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _CommunitySettingsForm extends ConsumerStatefulWidget {
  const _CommunitySettingsForm({
    required this.communityId,
    required this.initialSettings,
    super.key,
  });

  final String communityId;
  final CommunitySettings initialSettings;

  @override
  ConsumerState<_CommunitySettingsForm> createState() =>
      _CommunitySettingsFormState();
}

class _CommunitySettingsFormState
    extends ConsumerState<_CommunitySettingsForm> {
  static const List<String> _joinModeOptions = <String>[
    'open',
    'approval',
    'invite_only',
  ];
  static const List<String> _channelPolicyOptions = <String>[
    'admin_only',
    'moderator',
    'everyone',
  ];

  late bool _isPublic;
  late String _joinMode;
  late String _channelCreationPolicy;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _syncFromSettings(widget.initialSettings);
  }

  @override
  void didUpdateWidget(covariant _CommunitySettingsForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialSettings != widget.initialSettings && !_saving) {
      _syncFromSettings(widget.initialSettings);
    }
  }

  void _syncFromSettings(CommunitySettings settings) {
    _isPublic = settings.isPublic;
    _joinMode = settings.joinMode;
    _channelCreationPolicy = settings.channelCreationPolicy;
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final repo = ref.read(waddlebotRepositoryProvider);
    final result = await repo.updateCommunitySettings(
      widget.communityId,
      isPublic: _isPublic,
      joinMode: _joinMode,
      channelCreationPolicy: _channelCreationPolicy,
    );
    if (!mounted) {
      return;
    }
    setState(() => _saving = false);

    switch (result) {
      case Ok():
        ref.invalidate(communitySettingsProvider);
        showBotControlsSnackBar(context, 'Community settings saved.');
      case Err(:final failure):
        showBotControlsSnackBar(
          context,
          'Failed to save settings: ${failureMessage(failure)}',
          isError: true,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final joinModes = normalizedDropdownOptions(_joinModeOptions, _joinMode);
    final policies = normalizedDropdownOptions(
      _channelPolicyOptions,
      _channelCreationPolicy,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: 'Public community visibility',
          toggled: _isPublic,
          child: Tooltip(
            message: 'Allow anyone to discover this community',
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Public Community'),
              value: _isPublic,
              onChanged: (v) => setState(() => _isPublic = v),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Semantics(
          label: 'Join mode',
          child: DropdownButtonFormField<String>(
            initialValue: _joinMode,
            decoration: const InputDecoration(
              labelText: 'Join Mode',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final opt in joinModes)
                DropdownMenuItem<String>(value: opt, child: Text(opt)),
            ],
            onChanged: (v) {
              if (v != null) {
                setState(() => _joinMode = v);
              }
            },
          ),
        ),
        const SizedBox(height: 12),
        Semantics(
          label: 'Channel creation policy',
          child: DropdownButtonFormField<String>(
            initialValue: _channelCreationPolicy,
            decoration: const InputDecoration(
              labelText: 'Channel Creation Policy',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final opt in policies)
                DropdownMenuItem<String>(value: opt, child: Text(opt)),
            ],
            onChanged: (v) {
              if (v != null) {
                setState(() => _channelCreationPolicy = v);
              }
            },
          ),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: Semantics(
            button: true,
            label: 'Save Community Settings',
            child: Tooltip(
              message: 'Save community settings',
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save_outlined),
                label: Text(_saving ? 'Saving...' : 'Save Settings'),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AnnouncementsCard extends ConsumerWidget {
  const _AnnouncementsCard({required this.communityId});

  final String communityId;

  Future<void> _showCreateAnnouncementDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final result =
        await showDialog<
          ({
            String title,
            String content,
            String announcementType,
            bool publishImmediately,
            bool broadcastImmediately,
          })
        >(context: context, builder: (_) => const _CreateAnnouncementDialog());

    if (result == null || result.title.isEmpty || result.content.isEmpty) {
      return;
    }

    final repo = ref.read(waddlebotRepositoryProvider);
    final createResult = await repo.createAnnouncement(
      communityId,
      title: result.title,
      content: result.content,
      announcementType: result.announcementType,
    );

    switch (createResult) {
      case Err(:final failure):
        if (context.mounted) {
          showBotControlsSnackBar(
            context,
            'Failed to create announcement: ${failureMessage(failure)}',
            isError: true,
          );
        }
        return;
      case Ok(:final value):
        if (result.publishImmediately) {
          final publishResult = await repo.publishAnnouncement(
            communityId,
            value.id,
          );
          if (publishResult case Err(:final failure)) {
            ref.invalidate(announcementsProvider);
            if (context.mounted) {
              showBotControlsSnackBar(
                context,
                'Created draft, but publish failed: ${failureMessage(failure)}',
                isError: true,
              );
            }
            return;
          }
          if (result.broadcastImmediately) {
            final broadcastResult = await repo.broadcastAnnouncement(
              communityId,
              value.id,
            );
            if (broadcastResult case Err(:final failure)) {
              ref.invalidate(announcementsProvider);
              if (context.mounted) {
                showBotControlsSnackBar(
                  context,
                  'Published, but broadcast failed: ${failureMessage(failure)}',
                  isError: true,
                );
              }
              return;
            }
          }
        }
        ref.invalidate(announcementsProvider);
        if (context.mounted) {
          final summary = result.broadcastImmediately
              ? 'Announcement created, published, and broadcast.'
              : result.publishImmediately
              ? 'Announcement created and published.'
              : 'Announcement draft created.';
          showBotControlsSnackBar(context, summary);
        }
    }
  }

  Future<void> _publish(
    BuildContext context,
    WidgetRef ref,
    CommunityAnnouncement announcement,
  ) async {
    final repo = ref.read(waddlebotRepositoryProvider);
    final result = await repo.publishAnnouncement(communityId, announcement.id);
    if (!context.mounted) {
      return;
    }
    switch (result) {
      case Ok():
        ref.invalidate(announcementsProvider);
        showBotControlsSnackBar(context, 'Published "${announcement.title}".');
      case Err(:final failure):
        showBotControlsSnackBar(
          context,
          'Failed to publish: ${failureMessage(failure)}',
          isError: true,
        );
    }
  }

  Future<void> _broadcast(
    BuildContext context,
    WidgetRef ref,
    CommunityAnnouncement announcement,
  ) async {
    final repo = ref.read(waddlebotRepositoryProvider);
    final result = await repo.broadcastAnnouncement(
      communityId,
      announcement.id,
    );
    if (!context.mounted) {
      return;
    }
    switch (result) {
      case Ok():
        ref.invalidate(announcementsProvider);
        showBotControlsSnackBar(
          context,
          'Broadcast "${announcement.title}" to platforms.',
        );
      case Err(:final failure):
        showBotControlsSnackBar(
          context,
          'Failed to broadcast: ${failureMessage(failure)}',
          isError: true,
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final announcementsAsync = ref.watch(announcementsProvider);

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
                    'Announcements',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Semantics(
                  button: true,
                  label: 'New Announcement',
                  child: Tooltip(
                    message: 'Create a new community announcement',
                    child: FilledButton.tonalIcon(
                      onPressed: () => unawaited(
                        _showCreateAnnouncementDialog(context, ref),
                      ),
                      icon: const Icon(Icons.campaign_outlined),
                      label: const Text('New Announcement'),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            announcementsAsync.when(
              loading: () => const LoadingView(),
              error: (err, st) => ErrorView(
                failure: err is Failure ? err : UnknownFailure(err, st),
                onRetry: () => ref.invalidate(announcementsProvider),
              ),
              data: (announcements) {
                if (announcements.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('No announcements yet.'),
                  );
                }
                return Column(
                  children: [
                    for (final item in announcements)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(item.title),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.content,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 6,
                              children: [
                                Chip(
                                  label: Text(item.status),
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                ),
                                Chip(
                                  label: Text(item.announcementType),
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                ),
                              ],
                            ),
                          ],
                        ),
                        trailing: item.status == 'draft'
                            ? Semantics(
                                button: true,
                                label: 'Publish ${item.title}',
                                child: Tooltip(
                                  message: 'Publish announcement',
                                  child: TextButton(
                                    onPressed: () =>
                                        unawaited(_publish(context, ref, item)),
                                    child: const Text('Publish'),
                                  ),
                                ),
                              )
                            : item.status == 'published'
                            ? Semantics(
                                button: true,
                                label: 'Broadcast ${item.title}',
                                child: Tooltip(
                                  message: 'Broadcast to connected platforms',
                                  child: TextButton(
                                    onPressed: () => unawaited(
                                      _broadcast(context, ref, item),
                                    ),
                                    child: const Text('Broadcast'),
                                  ),
                                ),
                              )
                            : null,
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
}

class _PollsCard extends ConsumerWidget {
  const _PollsCard({required this.communityId});

  final String communityId;

  List<String> _parseOptions(String raw) {
    return raw
        .split(RegExp(r'[\n,]'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  Future<void> _showCreatePollDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final result =
        await showDialog<
          ({String question, List<String> options, int? durationMinutes})
        >(
          context: context,
          builder: (_) => _CreatePollDialog(parseOptions: _parseOptions),
        );

    if (result == null ||
        result.question.isEmpty ||
        result.options.length < 2) {
      return;
    }

    final repo = ref.read(waddlebotRepositoryProvider);
    final apiResult = await repo.createPoll(
      communityId,
      question: result.question,
      options: result.options,
      durationMinutes: result.durationMinutes,
    );
    if (!context.mounted) {
      return;
    }
    switch (apiResult) {
      case Ok():
        ref.invalidate(pollsProvider);
        showBotControlsSnackBar(context, 'Poll created.');
      case Err(:final failure):
        showBotControlsSnackBar(
          context,
          'Failed to create poll: ${failureMessage(failure)}',
          isError: true,
        );
    }
  }

  Future<void> _confirmDeletePoll(
    BuildContext context,
    WidgetRef ref,
    CommunityPoll poll,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Poll'),
        content: Text('Delete "${poll.question}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true) {
      return;
    }

    final repo = ref.read(waddlebotRepositoryProvider);
    final result = await repo.deletePoll(communityId, poll.id);
    if (!context.mounted) {
      return;
    }
    switch (result) {
      case Ok():
        ref.invalidate(pollsProvider);
        showBotControlsSnackBar(context, 'Poll deleted.');
      case Err(:final failure):
        showBotControlsSnackBar(
          context,
          'Failed to delete poll: ${failureMessage(failure)}',
          isError: true,
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pollsAsync = ref.watch(pollsProvider);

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
                    'Polls',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Semantics(
                  button: true,
                  label: 'Create Poll',
                  child: Tooltip(
                    message: 'Create a new community poll',
                    child: FilledButton.tonalIcon(
                      onPressed: () =>
                          unawaited(_showCreatePollDialog(context, ref)),
                      icon: const Icon(Icons.poll_outlined),
                      label: const Text('+ Create Poll'),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            pollsAsync.when(
              loading: () => const LoadingView(),
              error: (err, st) => ErrorView(
                failure: err is Failure ? err : UnknownFailure(err, st),
                onRetry: () => ref.invalidate(pollsProvider),
              ),
              data: (polls) {
                if (polls.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('No polls yet.'),
                  );
                }
                return Column(
                  children: [
                    for (final poll in polls)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(poll.question),
                        subtitle: Text(
                          '${poll.status} • ${poll.totalVotes} votes • ${poll.options.length} options',
                        ),
                        trailing: Semantics(
                          button: true,
                          label: 'Delete poll ${poll.question}',
                          child: Tooltip(
                            message: 'Delete poll',
                            child: IconButton(
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => unawaited(
                                _confirmDeletePoll(context, ref, poll),
                              ),
                            ),
                          ),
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
}

class _CreateAnnouncementDialog extends StatefulWidget {
  const _CreateAnnouncementDialog();

  @override
  State<_CreateAnnouncementDialog> createState() =>
      _CreateAnnouncementDialogState();
}

class _CreateAnnouncementDialogState extends State<_CreateAnnouncementDialog> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _contentController = TextEditingController();
  String _announcementType = 'general';
  bool _publishImmediately = true;
  bool _broadcastImmediately = false;

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New Announcement'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _titleController,
              decoration: const InputDecoration(
                labelText: 'Title',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _contentController,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Content',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _announcementType,
              decoration: const InputDecoration(
                labelText: 'Type',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'general', child: Text('general')),
                DropdownMenuItem(value: 'important', child: Text('important')),
                DropdownMenuItem(value: 'event', child: Text('event')),
                DropdownMenuItem(value: 'update', child: Text('update')),
              ],
              onChanged: (v) {
                if (v != null) {
                  setState(() => _announcementType = v);
                }
              },
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Publish immediately'),
              value: _publishImmediately,
              onChanged: (v) {
                setState(() {
                  _publishImmediately = v ?? false;
                  if (!_publishImmediately) {
                    _broadcastImmediately = false;
                  }
                });
              },
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Broadcast to platforms'),
              value: _broadcastImmediately,
              onChanged: _publishImmediately
                  ? (v) {
                      setState(() => _broadcastImmediately = v ?? false);
                    }
                  : null,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop((
            title: _titleController.text.trim(),
            content: _contentController.text.trim(),
            announcementType: _announcementType,
            publishImmediately: _publishImmediately,
            broadcastImmediately: _broadcastImmediately,
          )),
          child: const Text('Submit'),
        ),
      ],
    );
  }
}

class _CreatePollDialog extends StatefulWidget {
  const _CreatePollDialog({required this.parseOptions});

  final List<String> Function(String) parseOptions;

  @override
  State<_CreatePollDialog> createState() => _CreatePollDialogState();
}

class _CreatePollDialogState extends State<_CreatePollDialog> {
  final TextEditingController _questionController = TextEditingController();
  final TextEditingController _optionsController = TextEditingController();
  final TextEditingController _durationController = TextEditingController(
    text: '60',
  );
  String? _errorText;

  @override
  void dispose() {
    _questionController.dispose();
    _optionsController.dispose();
    _durationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Create Poll'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _questionController,
              decoration: const InputDecoration(
                labelText: 'Question',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _optionsController,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Options (comma or newline separated)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _durationController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Duration (minutes)',
                border: OutlineInputBorder(),
              ),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 8),
              Text(
                _errorText!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final q = _questionController.text.trim();
            final opts = widget.parseOptions(_optionsController.text);
            if (q.isEmpty) {
              setState(() => _errorText = 'Question is required.');
              return;
            }
            if (opts.length < 2) {
              setState(() => _errorText = 'Provide at least 2 options.');
              return;
            }
            Navigator.of(context).pop((
              question: q,
              options: opts,
              durationMinutes: int.tryParse(_durationController.text.trim()),
            ));
          },
          child: const Text('Create'),
        ),
      ],
    );
  }
}
