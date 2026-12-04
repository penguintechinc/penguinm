import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';
import '../../core/waddles_providers.dart';

/// Displays recent live activity events for the selected community.
class ActivityScreen extends ConsumerWidget {
  /// Creates an [ActivityScreen].
  const ActivityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final communityId = ref.watch(selectedCommunityIdProvider);
    if (communityId == null || communityId.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Activity')),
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

    final activityAsync = ref.watch(liveActivityProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Live Activity'),
        actions: [
          IconButton(
            tooltip: 'Refresh activity',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(liveActivityProvider),
          ),
        ],
      ),
      body: activityAsync.when(
        loading: () => const LoadingView(),
        error: (error, stackTrace) => ErrorView(
          failure: error is Failure ? error : UnknownFailure(error, stackTrace),
          onRetry: () => ref.invalidate(liveActivityProvider),
        ),
        data: (events) {
          if (events.isEmpty) {
            return const EmptyView(message: 'No recent activity');
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: events.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final event = events[index];
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Chip(
                            label: Text(event.platform),
                            visualDensity: VisualDensity.compact,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              event.actor ?? 'System',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ),
                        ],
                      ),
                      if (event.messageIn != null &&
                          event.messageIn!.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(event.messageIn!),
                      ],
                      if (event.replyOut != null &&
                          event.replyOut!.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Reply: ${event.replyOut}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
