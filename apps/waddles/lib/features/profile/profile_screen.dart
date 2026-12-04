import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';
import '../../core/models/models.dart';
import '../../core/waddles_providers.dart';

/// Displays and allows editing the signed-in user's Waddles profile.
class ProfileScreen extends ConsumerWidget {
  /// Creates a [ProfileScreen].
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(userProfileProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
        actions: [
          IconButton(
            tooltip: 'Refresh profile',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(userProfileProvider),
          ),
        ],
      ),
      body: profileAsync.when(
        loading: () => const LoadingView(),
        error: (error, stackTrace) => ErrorView(
          failure: error is Failure ? error : UnknownFailure(error, stackTrace),
          onRetry: () => ref.invalidate(userProfileProvider),
        ),
        data: (profile) => _ProfileBody(profile: profile),
      ),
    );
  }
}

class _ProfileBody extends ConsumerWidget {
  const _ProfileBody({required this.profile});

  final UserProfile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final title = profile.displayName ?? profile.username ?? 'Waddles User';

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            CircleAvatar(
              radius: 28,
              child: Text(
                title.isNotEmpty ? title[0].toUpperCase() : 'W',
                style: theme.textTheme.titleLarge,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.headlineSmall),
                  if (profile.username != null && profile.username!.isNotEmpty)
                    Text(
                      '@${profile.username}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Edit'),
              onPressed: () => _openEditDialog(context, ref, profile),
            ),
          ],
        ),
        const SizedBox(height: 20),
        if (profile.bio != null && profile.bio!.isNotEmpty) ...[
          Text(profile.bio!, style: theme.textTheme.bodyLarge),
          const SizedBox(height: 16),
        ],
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.visibility_outlined),
                title: const Text('Visibility'),
                trailing: Text(profile.visibility),
              ),
              if (profile.location != null && profile.location!.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.location_on_outlined),
                  title: const Text('Location'),
                  trailing: Text(profile.location!),
                ),
              if (profile.websiteUrl != null && profile.websiteUrl!.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.link),
                  title: const Text('Website'),
                  trailing: Text(profile.websiteUrl!),
                ),
              ListTile(
                leading: const Icon(Icons.bolt_outlined),
                title: const Text('Show Activity'),
                trailing: Text(profile.showActivity ? 'On' : 'Off'),
              ),
              ListTile(
                leading: const Icon(Icons.groups_outlined),
                title: const Text('Show Communities'),
                trailing: Text(profile.showCommunities ? 'On' : 'Off'),
              ),
              const _TelemetryOptInTile(),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _openEditDialog(
    BuildContext context,
    WidgetRef ref,
    UserProfile current,
  ) async {
    final displayNameController = TextEditingController(
      text: current.displayName ?? '',
    );
    final bioController = TextEditingController(text: current.bio ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Edit Profile'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('profile_display_name_field'),
              controller: displayNameController,
              decoration: const InputDecoration(labelText: 'Display Name'),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('profile_bio_field'),
              controller: bioController,
              decoration: const InputDecoration(labelText: 'Bio'),
              maxLines: 3,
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
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (saved == true) {
      final result = await ref
          .read(waddlesRepositoryProvider)
          .updateProfile(
            displayName: displayNameController.text.trim(),
            bio: bioController.text.trim(),
          );
      if (!context.mounted) return;
      result.fold(
        (_) {
          ref.invalidate(userProfileProvider);
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Profile updated')));
        },
        (failure) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Update failed: $failure')));
        },
      );
    }

    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 400), () {
        displayNameController.dispose();
        bioController.dispose();
      }),
    );
  }
}

class _TelemetryOptInTile extends ConsumerWidget {
  const _TelemetryOptInTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    bool enabled;
    var hasProvider = true;
    try {
      enabled = ref.watch(telemetryLogsAndTracesOptInProvider);
    } catch (_) {
      enabled = true;
      hasProvider = false;
    }
    return SwitchListTile(
      key: const Key('profile_telemetry_opt_in_switch'),
      secondary: const Icon(Icons.analytics_outlined),
      title: const Text('Anonymized logs & traces'),
      subtitle: const Text('Opt out of anonymized diagnostic logs and traces'),
      value: enabled,
      onChanged: hasProvider
          ? (value) => ref
                .read(telemetryLogsAndTracesOptInProvider.notifier)
                .setEnabled(value)
          : null,
    );
  }
}
