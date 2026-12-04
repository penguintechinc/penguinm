import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';
import '../../core/models/models.dart';
import '../../core/waddles_providers.dart';

/// Displays Town Hall stage and live voice rooms for the selected community.
class VoiceScreen extends ConsumerWidget {
  /// Creates a [VoiceScreen].
  const VoiceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final communityId = ref.watch(selectedCommunityIdProvider);
    if (communityId == null || communityId.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Voice & Stage')),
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

    final townHallAsync = ref.watch(townHallProvider);
    final roomsAsync = ref.watch(voiceRoomsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Voice & Stage'),
        actions: [
          IconButton(
            tooltip: 'Refresh rooms',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              ref.invalidate(townHallProvider);
              ref.invalidate(voiceRoomsProvider);
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add_call),
        label: const Text('New Room'),
        onPressed: () => _openCreateRoomDialog(context, ref, communityId),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _TownHallCard(communityId: communityId, townHallAsync: townHallAsync),
          const SizedBox(height: 20),
          Text('Voice Rooms', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          roomsAsync.when(
            loading: () => const LoadingView(),
            error: (err, st) => ErrorView(
              failure: err is Failure ? err : UnknownFailure(err, st),
              onRetry: () => ref.invalidate(voiceRoomsProvider),
            ),
            data: (rooms) {
              if (rooms.isEmpty) {
                return const EmptyView(message: 'No active voice rooms');
              }
              return Column(
                children: [
                  for (final room in rooms)
                    Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        leading: Icon(
                          room.locked ? Icons.lock_outline : Icons.mic_none,
                        ),
                        title: Text(room.label ?? room.roomId),
                        subtitle: Text(
                          '${room.publisherIds.length} speakers · ${room.subscriberCount} listening',
                        ),
                        trailing: Wrap(
                          spacing: 4,
                          children: [
                            IconButton(
                              tooltip: 'Raise hand',
                              icon: const Icon(Icons.pan_tool_outlined),
                              onPressed: () => _raiseHand(
                                context,
                                ref,
                                communityId,
                                room.roomId,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _raiseHand(
    BuildContext context,
    WidgetRef ref,
    String communityId,
    String roomId,
  ) async {
    final result = await ref
        .read(waddlesRepositoryProvider)
        .raiseHand(communityId, roomId);
    if (!context.mounted) return;
    result.fold(
      (_) => ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Hand raised'))),
      (failure) => ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not raise hand: $failure'))),
    );
  }

  Future<void> _openCreateRoomDialog(
    BuildContext context,
    WidgetRef ref,
    String communityId,
  ) async {
    final labelController = TextEditingController();
    final created = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Create Voice Room'),
        content: TextField(
          key: const Key('voice_room_label_field'),
          controller: labelController,
          decoration: const InputDecoration(labelText: 'Room Name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Create'),
          ),
        ],
      ),
    );

    if (created == true && labelController.text.trim().isNotEmpty) {
      final res = await ref
          .read(waddlesRepositoryProvider)
          .createVoiceRoom(communityId, label: labelController.text.trim());
      if (!context.mounted) return;
      res.fold(
        (_) => ref.invalidate(voiceRoomsProvider),
        (failure) => ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to create room: $failure')),
        ),
      );
    }

    unawaited(
      Future<void>.delayed(
        const Duration(milliseconds: 400),
        labelController.dispose,
      ),
    );
  }
}

class _TownHallCard extends ConsumerWidget {
  const _TownHallCard({required this.communityId, required this.townHallAsync});

  final String communityId;
  final AsyncValue<TownHallRoom?> townHallAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: townHallAsync.when(
          loading: () => const LoadingView(),
          error: (_, _) => const Text('Town Hall unavailable'),
          data: (room) {
            if (room == null) {
              return Row(
                children: [
                  const Icon(Icons.campaign_outlined, size: 32),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Community Town Hall'),
                        Text('Start the persistent community stage.'),
                      ],
                    ),
                  ),
                  FilledButton(
                    onPressed: () async {
                      await ref
                          .read(waddlesRepositoryProvider)
                          .ensureTownHall(communityId);
                      ref.invalidate(townHallProvider);
                    },
                    child: const Text('Open'),
                  ),
                ],
              );
            }
            return Row(
              children: [
                const Icon(Icons.campaign, size: 32),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        room.label,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        '${room.participantCount} participants · ${room.locked ? 'Locked' : 'Open'}',
                      ),
                    ],
                  ),
                ),
                Chip(label: Text(room.locked ? 'Locked' : 'Live')),
              ],
            );
          },
        ),
      ),
    );
  }
}
