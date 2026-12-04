import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_app_shell/penguin_app_shell.dart';
import 'package:penguin_ui/penguin_ui.dart';
import 'voice_screen.dart';

/// Voice rooms and Town Hall stage module (`/voice`).
class VoiceModule extends FeatureModule {
  /// Creates the [VoiceModule].
  VoiceModule();

  @override
  String get id => 'voice';

  @override
  String? get flagKey => 'waddlebot.voice';

  @override
  List<RouteBase> routes(Ref ref) => [
    GoRoute(path: '/voice', builder: (_, _) => const VoiceScreen()),
  ];

  @override
  List<NavigationDestinationSpec> get destinations => const [
    NavigationDestinationSpec(
      label: 'Voice',
      icon: Icons.spatial_audio_outlined,
      selectedIcon: Icons.spatial_audio,
      route: '/voice',
    ),
  ];
}
