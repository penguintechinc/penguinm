import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_ui/penguin_ui.dart';

import '../../core/waddlebot_providers.dart';
import 'widgets/bot_modules_section.dart';
import 'widgets/broadcasts_polls_section.dart';
import 'widgets/commands_reference_section.dart';
import 'widgets/shoutouts_ai_section.dart';

/// Sub-sections available on [BotControlsScreen].
enum BotControlsSection {
  /// Installed bot modules and enable/disable toggles.
  modules('Modules', 'Bot Modules', Icons.extension_outlined),

  /// Shoutout configuration, VIP creators, history, and AI Chatter.
  shoutoutsAi(
    'Shoutouts & AI',
    'Shoutouts & AI Chatter',
    Icons.auto_awesome_outlined,
  ),

  /// Searchable commands reference list.
  commands('Commands', 'Commands Reference', Icons.terminal_outlined),

  /// Community settings, announcements, and polls.
  broadcastsPolls(
    'Broadcasts & Polls',
    'Broadcasts, Polls & Settings',
    Icons.campaign_outlined,
  );

  const BotControlsSection(this.shortLabel, this.label, this.icon);

  /// Compact label for phone segmented selector.
  final String shortLabel;

  /// Full label for tablet navigation rail/list.
  final String label;

  /// Leading icon for the section.
  final IconData icon;
}

/// Main screen for Wave 3 Feature 5 (`bot_controls`).
///
/// Adapts between a segmented selector on phone and a split navigation rail +
/// detail pane on tablet/expanded viewports.
class BotControlsScreen extends ConsumerStatefulWidget {
  /// Creates a [BotControlsScreen].
  const BotControlsScreen({super.key});

  @override
  ConsumerState<BotControlsScreen> createState() => _BotControlsScreenState();
}

class _BotControlsScreenState extends ConsumerState<BotControlsScreen> {
  BotControlsSection _selectedSection = BotControlsSection.modules;

  Widget _buildSectionBody(String communityId) {
    return switch (_selectedSection) {
      BotControlsSection.modules => BotModulesSection(communityId: communityId),
      BotControlsSection.shoutoutsAi => ShoutoutsAiSection(
        communityId: communityId,
      ),
      BotControlsSection.commands => const CommandsReferenceSection(),
      BotControlsSection.broadcastsPolls => BroadcastsPollsSection(
        communityId: communityId,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final community = ref.watch(activeCommunityProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Bot Controls')),
      body: community == null
          ? _EmptyCommunityGuard(onGoLive: () => context.go('/live'))
          : AdaptiveLayout(
              phone: (context) => Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Semantics(
                        label: 'Bot controls section selector',
                        child: SegmentedButton<BotControlsSection>(
                          showSelectedIcon: false,
                          segments: [
                            for (final section in BotControlsSection.values)
                              ButtonSegment<BotControlsSection>(
                                value: section,
                                icon: Icon(section.icon, size: 18),
                                label: Text(section.shortLabel),
                                tooltip: section.label,
                              ),
                          ],
                          selected: {_selectedSection},
                          onSelectionChanged: (selection) {
                            setState(() {
                              _selectedSection = selection.first;
                            });
                          },
                        ),
                      ),
                    ),
                  ),
                  Expanded(child: _buildSectionBody(community.id)),
                ],
              ),
              tablet: (context) => Row(
                children: [
                  SizedBox(
                    width: 240,
                    child: ListView(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      children: [
                        for (final section in BotControlsSection.values)
                          Semantics(
                            button: true,
                            selected: _selectedSection == section,
                            label: section.label,
                            child: Tooltip(
                              message: section.label,
                              child: ListTile(
                                leading: Icon(section.icon),
                                title: Text(section.label),
                                selected: _selectedSection == section,
                                onTap: () {
                                  setState(() {
                                    _selectedSection = section;
                                  });
                                },
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: _buildSectionBody(community.id)),
                ],
              ),
            ),
    );
  }
}

class _EmptyCommunityGuard extends StatelessWidget {
  const _EmptyCommunityGuard({required this.onGoLive});

  final VoidCallback onGoLive;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const EmptyView(
              message: 'Select a community on Live to manage bot controls.',
            ),
            const SizedBox(height: 16),
            Semantics(
              button: true,
              label: 'Go to Live Dashboard',
              child: Tooltip(
                message: 'Navigate to Live Dashboard to select a community',
                child: FilledButton.icon(
                  onPressed: onGoLive,
                  icon: const Icon(Icons.live_tv_outlined),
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
