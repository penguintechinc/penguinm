import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';

import '../../../core/models/models.dart';
import '../../../core/waddlebot_providers.dart';
import '../../../core/widgets/platform_badge.dart';
import 'bot_controls_helpers.dart';

/// Sub-section 2: Shoutout configuration, VIP shoutout creators, shoutout
/// history, and AI Chatter configuration.
class ShoutoutsAiSection extends ConsumerWidget {
  /// Creates a [ShoutoutsAiSection] for [communityId].
  const ShoutoutsAiSection({required this.communityId, super.key});

  /// Active community UUID.
  final String communityId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ShoutoutConfigCard(communityId: communityId),
          const SizedBox(height: 16),
          _ShoutoutCreatorsAndHistoryCard(communityId: communityId),
          const SizedBox(height: 16),
          _AiChatterCard(communityId: communityId),
        ],
      ),
    );
  }
}

class _ShoutoutConfigCard extends ConsumerWidget {
  const _ShoutoutConfigCard({required this.communityId});

  final String communityId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configAsync = ref.watch(shoutoutConfigProvider);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Shoutout Controls',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            configAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: LoadingView(),
              ),
              error: (err, st) => ErrorView(
                failure: err is Failure ? err : UnknownFailure(err, st),
                onRetry: () => ref.invalidate(shoutoutConfigProvider),
              ),
              data: (config) {
                if (config == null) {
                  return const EmptyView(
                    message: 'Shoutout configuration unavailable.',
                  );
                }
                return _ShoutoutConfigForm(
                  key: ValueKey('shoutout-form-$communityId'),
                  communityId: communityId,
                  initialConfig: config,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ShoutoutConfigForm extends ConsumerStatefulWidget {
  const _ShoutoutConfigForm({
    required this.communityId,
    required this.initialConfig,
    super.key,
  });

  final String communityId;
  final ShoutoutConfig initialConfig;

  @override
  ConsumerState<_ShoutoutConfigForm> createState() =>
      _ShoutoutConfigFormState();
}

class _ShoutoutConfigFormState extends ConsumerState<_ShoutoutConfigForm> {
  static const List<String> _permissionOptions = <String>[
    'everyone',
    'moderator',
    'admin',
  ];
  static const List<String> _autoModeOptions = <String>[
    'off',
    'creators_only',
    'all',
  ];

  late bool _soEnabled;
  late String _soPermission;
  late bool _vsoEnabled;
  late String _vsoPermission;
  late String _autoShoutoutMode;
  late bool _triggerFirstMessage;
  late bool _triggerRaidHost;
  late TextEditingController _cooldownController;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _cooldownController = TextEditingController();
    _syncFromConfig(widget.initialConfig);
  }

  @override
  void didUpdateWidget(covariant _ShoutoutConfigForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialConfig != widget.initialConfig && !_saving) {
      _syncFromConfig(widget.initialConfig);
    }
  }

  void _syncFromConfig(ShoutoutConfig cfg) {
    _soEnabled = cfg.soEnabled;
    _soPermission = cfg.soPermission;
    _vsoEnabled = cfg.vsoEnabled;
    _vsoPermission = cfg.vsoPermission;
    _autoShoutoutMode = cfg.autoShoutoutMode;
    _triggerFirstMessage = cfg.triggerFirstMessage;
    _triggerRaidHost = cfg.triggerRaidHost;
    _cooldownController.text = cfg.cooldownMinutes.toString();
  }

  @override
  void dispose() {
    _cooldownController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final cooldown = int.tryParse(_cooldownController.text.trim());
    if (cooldown == null || cooldown < 0) {
      showBotControlsSnackBar(
        context,
        'Cooldown minutes must be a non-negative integer.',
        isError: true,
      );
      return;
    }

    setState(() => _saving = true);
    final updated = ShoutoutConfig(
      soEnabled: _soEnabled,
      soPermission: _soPermission,
      vsoEnabled: _vsoEnabled,
      vsoPermission: _vsoPermission,
      autoShoutoutMode: _autoShoutoutMode,
      triggerFirstMessage: _triggerFirstMessage,
      triggerRaidHost: _triggerRaidHost,
      widgetPosition: widget.initialConfig.widgetPosition,
      widgetDurationSeconds: widget.initialConfig.widgetDurationSeconds,
      cooldownMinutes: cooldown,
    );

    final repo = ref.read(waddlebotRepositoryProvider);
    final result = await repo.updateShoutoutConfig(widget.communityId, updated);
    if (!mounted) {
      return;
    }
    setState(() => _saving = false);

    switch (result) {
      case Ok():
        ref.invalidate(shoutoutConfigProvider);
        showBotControlsSnackBar(context, 'Shoutout settings saved.');
      case Err(:final failure):
        showBotControlsSnackBar(
          context,
          'Failed to save shoutout settings: ${failureMessage(failure)}',
          isError: true,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final soPermItems = normalizedDropdownOptions(
      _permissionOptions,
      _soPermission,
    );
    final vsoPermItems = normalizedDropdownOptions(
      _permissionOptions,
      _vsoPermission,
    );
    final modeItems = normalizedDropdownOptions(
      _autoModeOptions,
      _autoShoutoutMode,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: 'Enable !so shoutouts',
          toggled: _soEnabled,
          child: Tooltip(
            message: 'Enable or disable !so shoutout command',
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Enable !so Shoutouts'),
              value: _soEnabled,
              onChanged: (v) => setState(() => _soEnabled = v),
            ),
          ),
        ),
        Semantics(
          label: '!so permission level',
          child: DropdownButtonFormField<String>(
            initialValue: _soPermission,
            decoration: const InputDecoration(
              labelText: '!so Permission',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final opt in soPermItems)
                DropdownMenuItem<String>(value: opt, child: Text(opt)),
            ],
            onChanged: (v) {
              if (v != null) {
                setState(() => _soPermission = v);
              }
            },
          ),
        ),
        const SizedBox(height: 12),
        Semantics(
          label: 'Enable !vso visual shoutouts',
          toggled: _vsoEnabled,
          child: Tooltip(
            message: 'Enable or disable !vso visual shoutout overlay',
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Enable !vso Visual Shoutouts'),
              value: _vsoEnabled,
              onChanged: (v) => setState(() => _vsoEnabled = v),
            ),
          ),
        ),
        Semantics(
          label: '!vso permission level',
          child: DropdownButtonFormField<String>(
            initialValue: _vsoPermission,
            decoration: const InputDecoration(
              labelText: '!vso Permission',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final opt in vsoPermItems)
                DropdownMenuItem<String>(value: opt, child: Text(opt)),
            ],
            onChanged: (v) {
              if (v != null) {
                setState(() => _vsoPermission = v);
              }
            },
          ),
        ),
        const SizedBox(height: 12),
        Semantics(
          label: 'Auto-shoutout mode',
          child: DropdownButtonFormField<String>(
            initialValue: _autoShoutoutMode,
            decoration: const InputDecoration(
              labelText: 'Auto-Shoutout Mode',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final opt in modeItems)
                DropdownMenuItem<String>(value: opt, child: Text(opt)),
            ],
            onChanged: (v) {
              if (v != null) {
                setState(() => _autoShoutoutMode = v);
              }
            },
          ),
        ),
        const SizedBox(height: 8),
        Semantics(
          label: 'Trigger auto-shoutout on first message',
          toggled: _triggerFirstMessage,
          child: Tooltip(
            message: 'Auto-shoutout creators on their first chat message',
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Trigger on First Message'),
              value: _triggerFirstMessage,
              onChanged: (v) => setState(() => _triggerFirstMessage = v),
            ),
          ),
        ),
        Semantics(
          label: 'Trigger auto-shoutout on raid or host',
          toggled: _triggerRaidHost,
          child: Tooltip(
            message: 'Auto-shoutout creators on raid or host events',
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Trigger on Raid / Host'),
              value: _triggerRaidHost,
              onChanged: (v) => setState(() => _triggerRaidHost = v),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Semantics(
          label: 'Shoutout cooldown minutes',
          child: TextField(
            controller: _cooldownController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Cooldown (minutes)',
              border: OutlineInputBorder(),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: Semantics(
            button: true,
            label: 'Save Shoutout Settings',
            child: Tooltip(
              message: 'Save shoutout configuration',
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save_outlined),
                label: Text(_saving ? 'Saving...' : 'Save Shoutout Settings'),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ShoutoutCreatorsAndHistoryCard extends ConsumerWidget {
  const _ShoutoutCreatorsAndHistoryCard({required this.communityId});

  final String communityId;

  Future<void> _showAddCreatorDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final result = await showDialog<({String platform, String username})>(
      context: context,
      builder: (_) => const _AddCreatorDialog(),
    );

    if (result == null || result.username.isEmpty) {
      return;
    }

    final repo = ref.read(waddlebotRepositoryProvider);
    final apiResult = await repo.addShoutoutCreator(
      communityId,
      platform: result.platform,
      username: result.username,
    );
    if (!context.mounted) {
      return;
    }
    switch (apiResult) {
      case Ok():
        ref.invalidate(shoutoutCreatorsProvider);
        showBotControlsSnackBar(
          context,
          'Added ${result.username} to VIP shoutouts.',
        );
      case Err(:final failure):
        showBotControlsSnackBar(
          context,
          'Failed to add creator: ${failureMessage(failure)}',
          isError: true,
        );
    }
  }

  Future<void> _removeCreator(
    BuildContext context,
    WidgetRef ref,
    ShoutoutCreator creator,
  ) async {
    final repo = ref.read(waddlebotRepositoryProvider);
    final result = await repo.removeShoutoutCreator(communityId, creator.id);
    if (!context.mounted) {
      return;
    }
    switch (result) {
      case Ok():
        ref.invalidate(shoutoutCreatorsProvider);
        showBotControlsSnackBar(
          context,
          'Removed ${creator.platformUsername}.',
        );
      case Err(:final failure):
        showBotControlsSnackBar(
          context,
          'Failed to remove creator: ${failureMessage(failure)}',
          isError: true,
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final creatorsAsync = ref.watch(shoutoutCreatorsProvider);
    final historyAsync = ref.watch(shoutoutHistoryProvider);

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
                    'VIP Shoutout Creators',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Semantics(
                  button: true,
                  label: 'Add VIP Shoutout Creator',
                  child: Tooltip(
                    message: 'Add a creator to the auto-shoutout list',
                    child: FilledButton.tonalIcon(
                      onPressed: () =>
                          unawaited(_showAddCreatorDialog(context, ref)),
                      icon: const Icon(Icons.person_add_alt_1_outlined),
                      label: const Text('Add Creator'),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            creatorsAsync.when(
              loading: () => const LoadingView(),
              error: (err, st) => ErrorView(
                failure: err is Failure ? err : UnknownFailure(err, st),
                onRetry: () => ref.invalidate(shoutoutCreatorsProvider),
              ),
              data: (creators) {
                if (creators.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('No VIP shoutout creators added yet.'),
                  );
                }
                return Column(
                  children: [
                    for (final creator in creators)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: PlatformBadge(
                          platform: ChatPlatform.parse(creator.platform),
                          compact: true,
                        ),
                        title: Text(creator.platformUsername),
                        subtitle: Text(creator.platform),
                        trailing: Semantics(
                          button: true,
                          label: 'Remove ${creator.platformUsername}',
                          child: Tooltip(
                            message: 'Remove ${creator.platformUsername}',
                            child: IconButton(
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => unawaited(
                                _removeCreator(context, ref, creator),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            const Divider(height: 24),
            Text(
              'Recent Shoutouts',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            historyAsync.when(
              loading: () => const LoadingView(),
              error: (err, st) => ErrorView(
                failure: err is Failure ? err : UnknownFailure(err, st),
                onRetry: () => ref.invalidate(shoutoutHistoryProvider),
              ),
              data: (history) {
                if (history.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('No recent shoutouts recorded.'),
                  );
                }
                return Column(
                  children: [
                    for (final entry in history)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: PlatformBadge(
                          platform: ChatPlatform.parse(entry.platform),
                          compact: true,
                        ),
                        title: Text(entry.targetUsername),
                        subtitle: Text(
                          '${entry.shoutoutType.toUpperCase()} • ${entry.triggerType}'
                          '${entry.triggeredBy != null ? ' by ${entry.triggeredBy}' : ''}',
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

class _AiChatterCard extends ConsumerWidget {
  const _AiChatterCard({required this.communityId});

  final String communityId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final aiAsync = ref.watch(aiChatterConfigProvider);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('AI Chatter', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            aiAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: LoadingView(),
              ),
              error: (err, st) {
                if (isAiChatterUnavailable(err)) {
                  return const _AiChatterUnavailableBanner();
                }
                return ErrorView(
                  failure: err is Failure ? err : UnknownFailure(err, st),
                  onRetry: () => ref.invalidate(aiChatterConfigProvider),
                );
              },
              data: (config) {
                if (config == null) {
                  return const _AiChatterUnavailableBanner();
                }
                return _AiChatterForm(
                  key: ValueKey('ai-chatter-form-$communityId'),
                  communityId: communityId,
                  initialConfig: config,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _AiChatterUnavailableBanner extends StatelessWidget {
  const _AiChatterUnavailableBanner();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'AI Chatter is not deployed on this environment',
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colorScheme.outlineVariant),
        ),
        child: Row(
          children: [
            Icon(Icons.cloud_off_outlined, color: colorScheme.onSurfaceVariant),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'AI Chatter is not deployed on this environment',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AiChatterForm extends ConsumerStatefulWidget {
  const _AiChatterForm({
    required this.communityId,
    required this.initialConfig,
    super.key,
  });

  final String communityId;
  final AiChatterConfig initialConfig;

  @override
  ConsumerState<_AiChatterForm> createState() => _AiChatterFormState();
}

class _AiChatterFormState extends ConsumerState<_AiChatterForm> {
  late bool _enabled;
  late double _responseProbability;
  late TextEditingController _maxResponsesController;
  late TextEditingController _windowSecondsController;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _maxResponsesController = TextEditingController();
    _windowSecondsController = TextEditingController();
    _syncFromConfig(widget.initialConfig);
  }

  @override
  void didUpdateWidget(covariant _AiChatterForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialConfig != widget.initialConfig && !_saving) {
      _syncFromConfig(widget.initialConfig);
    }
  }

  void _syncFromConfig(AiChatterConfig cfg) {
    _enabled = cfg.enabled;
    _responseProbability = cfg.responseProbability.clamp(0.0, 1.0);
    _maxResponsesController.text = cfg.maxResponsesPerWindow.toString();
    _windowSecondsController.text = cfg.windowSeconds.toString();
  }

  @override
  void dispose() {
    _maxResponsesController.dispose();
    _windowSecondsController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final maxResponses = int.tryParse(_maxResponsesController.text.trim());
    final windowSeconds = int.tryParse(_windowSecondsController.text.trim());
    if (maxResponses == null ||
        maxResponses < 1 ||
        windowSeconds == null ||
        windowSeconds < 1) {
      showBotControlsSnackBar(
        context,
        'Max responses and window seconds must be positive integers.',
        isError: true,
      );
      return;
    }

    setState(() => _saving = true);
    final repo = ref.read(waddlebotRepositoryProvider);
    final result = await repo.updateAiChatterConfig(
      widget.communityId,
      enabled: _enabled,
      responseProbability: _responseProbability,
      maxResponsesPerWindow: maxResponses,
      windowSeconds: windowSeconds,
    );
    if (!mounted) {
      return;
    }
    setState(() => _saving = false);

    switch (result) {
      case Ok():
        ref.invalidate(aiChatterConfigProvider);
        showBotControlsSnackBar(context, 'AI Chatter settings saved.');
      case Err(:final failure):
        if (isAiChatterUnavailable(failure)) {
          ref.invalidate(aiChatterConfigProvider);
          showBotControlsSnackBar(
            context,
            'AI Chatter is not deployed on this environment',
          );
          return;
        }
        showBotControlsSnackBar(
          context,
          'Failed to save AI Chatter: ${failureMessage(failure)}',
          isError: true,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pct = (_responseProbability * 100).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: 'Enable AI Chatter',
          toggled: _enabled,
          child: Tooltip(
            message: 'Enable or disable AI Chatter for this community',
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Enable AI Chatter'),
              value: _enabled,
              onChanged: (v) => setState(() => _enabled = v),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Response Probability'),
            Text('$pct%', style: Theme.of(context).textTheme.labelLarge),
          ],
        ),
        Semantics(
          label: 'AI Chatter response probability',
          value: '$pct%',
          child: Slider(
            value: _responseProbability,
            divisions: 20,
            label: '$pct%',
            onChanged: (v) => setState(() => _responseProbability = v),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Semantics(
                label: 'Max responses per window',
                child: TextField(
                  controller: _maxResponsesController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Max Responses / Window',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Semantics(
                label: 'Window seconds',
                child: TextField(
                  controller: _windowSecondsController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Window Seconds',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: Semantics(
            button: true,
            label: 'Save AI Chatter',
            child: Tooltip(
              message: 'Save AI Chatter configuration',
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save_outlined),
                label: Text(_saving ? 'Saving...' : 'Save AI Chatter'),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AddCreatorDialog extends StatefulWidget {
  const _AddCreatorDialog();

  @override
  State<_AddCreatorDialog> createState() => _AddCreatorDialogState();
}

class _AddCreatorDialogState extends State<_AddCreatorDialog> {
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
      title: const Text('Add VIP Shoutout Creator'),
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
            onChanged: (v) {
              if (v != null) {
                setState(() => _selectedPlatform = v);
              }
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _usernameController,
            decoration: const InputDecoration(
              labelText: 'Username',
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
          onPressed: () => Navigator.of(context).pop((
            platform: _selectedPlatform,
            username: _usernameController.text.trim(),
          )),
          child: const Text('Add'),
        ),
      ],
    );
  }
}
