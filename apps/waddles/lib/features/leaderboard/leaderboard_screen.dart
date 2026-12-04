import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_ui/penguin_ui.dart';
import '../../core/models/models.dart';
import '../../core/waddles_providers.dart';

enum _LeaderboardKind { reputation, messages }

/// Displays caller reputation and community leaderboards.
class LeaderboardScreen extends ConsumerStatefulWidget {
  /// Creates a [LeaderboardScreen].
  const LeaderboardScreen({super.key});

  @override
  ConsumerState<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends ConsumerState<LeaderboardScreen> {
  _LeaderboardKind _kind = _LeaderboardKind.reputation;

  @override
  Widget build(BuildContext context) {
    final communityId = ref.watch(selectedCommunityIdProvider);
    if (communityId == null || communityId.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Ranks & Reputation')),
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

    final myRepAsync = ref.watch(myReputationProvider);
    final entriesAsync = _kind == _LeaderboardKind.reputation
        ? ref.watch(reputationLeaderboardProvider)
        : ref.watch(messageLeaderboardProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Ranks & Reputation'),
        actions: [
          IconButton(
            tooltip: 'Refresh leaderboard',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              ref.invalidate(myReputationProvider);
              ref.invalidate(reputationLeaderboardProvider);
              ref.invalidate(messageLeaderboardProvider);
            },
          ),
        ],
      ),
      body: Column(
        children: [
          _MyReputationCard(myRepAsync: myRepAsync),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<_LeaderboardKind>(
              segments: const [
                ButtonSegment(
                  value: _LeaderboardKind.reputation,
                  label: Text('Reputation'),
                  icon: Icon(Icons.stars_outlined),
                ),
                ButtonSegment(
                  value: _LeaderboardKind.messages,
                  label: Text('Top Chatters'),
                  icon: Icon(Icons.chat_outlined),
                ),
              ],
              selected: {_kind},
              onSelectionChanged: (selection) {
                setState(() => _kind = selection.first);
              },
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: entriesAsync.when(
              loading: () => const LoadingView(),
              error: (err, st) => ErrorView(
                failure: err is Failure ? err : UnknownFailure(err, st),
                onRetry: () {
                  ref.invalidate(reputationLeaderboardProvider);
                  ref.invalidate(messageLeaderboardProvider);
                },
              ),
              data: (entries) {
                if (entries.isEmpty) {
                  return const EmptyView(message: 'No leaderboard entries yet');
                }
                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: entries.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final entry = entries[index];
                    return Card(
                      child: ListTile(
                        leading: CircleAvatar(child: Text('#${entry.rank}')),
                        title: Text(entry.username ?? 'Member'),
                        trailing: Text(
                          entry.valueFormatted ?? '${entry.value}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _MyReputationCard extends StatelessWidget {
  const _MyReputationCard({required this.myRepAsync});

  final AsyncValue<ReputationSummary?> myRepAsync;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: myRepAsync.when(
            loading: () => const LoadingView(),
            error: (_, _) => const Text('Reputation unavailable'),
            data: (summary) {
              if (summary == null) {
                return const Text('No reputation recorded yet');
              }
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _MetricTile(
                    label: 'Community',
                    value: '${summary.communityScore}',
                  ),
                  _MetricTile(label: 'Global', value: '${summary.tenantScore}'),
                  if (summary.rank != null)
                    _MetricTile(label: 'Rank', value: '#${summary.rank}'),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value, style: Theme.of(context).textTheme.headlineSmall),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
