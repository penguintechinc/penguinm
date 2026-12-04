import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:penguin_auth/penguin_auth.dart';
import 'package:penguin_core/penguin_core.dart';
import 'package:penguin_flags/penguin_flags.dart';
import 'package:penguin_offline/penguin_offline.dart';
import 'package:penguin_ui/penguin_ui.dart';

import 'app_manifest.dart';
import 'chrome.dart';
import 'providers.dart';
import 'router.dart';

final _moduleInitProvider = Provider<void>((ref) {});

void _initFeatureModules(Ref ref, AppManifest manifest) {
  final logger = ref.read(loggerProvider);
  for (final module in manifest.features) {
    unawaited(
      Future<void>.sync(() => module.init(ref)).catchError((
        Object error,
        StackTrace stackTrace,
      ) {
        logger.error(
          'Feature module initialization failed',
          attributes: {'module': module.id, 'error': error.toString()},
          error: error,
          stackTrace: stackTrace,
        );
      }),
    );
  }
}

/// Renders one penguinm app: `PenguinTheme` (unmodified except for
/// `manifest.brand.seed`), a manifest-bound `GoRouter` (built once in a
/// nested `ProviderScope` and refreshed in place via listenables on auth/flag
/// changes), and `AppChrome` wrapped around the routed content. Also kicks off
/// `AuthController.initialize()`, runs `FeatureModule.init(ref)` once per
/// module, refreshes feature flags when transitioning to [Authenticated]
/// with a user `sub`, and eagerly instantiates the offline `SyncQueue` on
/// first mount — deferred to widget lifecycle (rather than `Bootstrap.run`)
/// so the exact same provider container the rest of the widget tree reads
/// from is the one these calls run against, whether the app was started via
/// `runPenguinApp` or `pumpPenguinApp`.
class PenguinApp extends ConsumerStatefulWidget {
  /// Creates the app widget for [manifest].
  const PenguinApp({required this.manifest, super.key});

  /// The app's manifest — product identity, config, auth, modules,
  /// branding.
  final AppManifest manifest;

  @override
  ConsumerState<PenguinApp> createState() => _PenguinAppState();
}

class _PenguinAppState extends ConsumerState<PenguinApp> {
  late final ProviderSubscription<AuthState> _authSubscription;

  @override
  void initState() {
    super.initState();
    _authSubscription = ref.listenManual<AuthState>(authControllerProvider, (
      previous,
      next,
    ) {
      if (next case Authenticated(:final session)) {
        final sub = session.claims.sub;
        final prevSub = switch (previous) {
          Authenticated(:final session) => session.claims.sub,
          _ => null,
        };
        if (sub != null && (previous is! Authenticated || prevSub != sub)) {
          unawaited(ref.read(featureFlagsProvider).refresh(distinctId: sub));
        }
      }
    });
    // AuthController.initialize() has its own internal try/catch (never
    // throws) and must not block the first frame.
    unawaited(ref.read(authControllerProvider.notifier).initialize());
    // Eagerly instantiate the sync queue so its connectivity-triggered
    // drain is wired from the first frame, not lazily on first read.
    ref.read(syncQueueProvider);
  }

  @override
  void dispose() {
    _authSubscription.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final manifest = widget.manifest;
    final displayName = manifest.brand.displayName ?? manifest.appName;
    return ProviderScope(
      overrides: [
        _moduleInitProvider.overrideWith((ref) {
          _initFeatureModules(ref, manifest);
        }),
        goRouterProvider.overrideWith((ref) => buildGoRouter(ref, manifest)),
      ],
      child: Consumer(
        builder: (context, ref, _) {
          ref.read(_moduleInitProvider);
          final router = ref.watch(goRouterProvider);
          return MaterialApp.router(
            title: displayName,
            theme: PenguinTheme.dark(seed: manifest.brand.seed),
            themeMode: ThemeMode.dark,
            routerConfig: router,
            builder: (context, child) => AppChrome(
              manifest: manifest,
              child: child ?? const SizedBox.shrink(),
            ),
          );
        },
      ),
    );
  }
}
