import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:penguin_telemetry/penguin_telemetry.dart';

/// The app's `GoRouter` instance, built from the enabled feature modules.
/// `PenguinApp` overrides this in a nested `ProviderScope` bound to its own
/// `AppManifest` — reading it before that override is a programming error.
final goRouterProvider = Provider<GoRouter>(
  (ref) => throw UnimplementedError(
    'goRouterProvider must be overridden by PenguinApp with a manifest-bound router',
  ),
);

/// Manages the active API base URL, initialized from `AppManifest.config`
/// and updatable at runtime via the login screen's server URL override.
class ApiBaseUrlNotifier extends Notifier<Uri> {
  /// Creates an [ApiBaseUrlNotifier] with [initial] as the default URL.
  ApiBaseUrlNotifier(this._initial);

  final Uri _initial;

  @override
  Uri build() => _initial;

  /// Updates the active API base URL.
  void setBaseUrl(Uri url) {
    state = url;
  }

  /// Resets the API base URL back to the manifest's initial default.
  void reset() {
    state = _initial;
  }
}

/// Active API base URL provider, overridden during `Bootstrap.run`.
final apiBaseUrlProvider = NotifierProvider<ApiBaseUrlNotifier, Uri>(
  () => throw UnimplementedError(
    'apiBaseUrlProvider must be overridden by Bootstrap.run',
  ),
);

/// Manages the user's opt-in/opt-out preference for anonymized OTel logs
/// and traces (enabled by default; metrics remain independent).
class TelemetryLogsAndTracesOptInNotifier extends Notifier<bool> {
  /// Creates a notifier bound to [telemetry].
  TelemetryLogsAndTracesOptInNotifier(this._telemetry, {this._initial = true});

  final Telemetry _telemetry;
  final bool _initial;

  @override
  bool build() {
    _telemetry.exportLogsAndTraces = _initial;
    return _initial;
  }

  /// Updates whether anonymized logs and traces are exported.
  void setEnabled(bool enabled) {
    _telemetry.exportLogsAndTraces = enabled;
    state = enabled;
  }
}

/// Opt-in state for anonymized logs and traces (`true` by default).
final telemetryLogsAndTracesOptInProvider =
    NotifierProvider<TelemetryLogsAndTracesOptInNotifier, bool>(
      () => throw UnimplementedError(
        'telemetryLogsAndTracesOptInProvider must be overridden by Bootstrap.run',
      ),
    );
