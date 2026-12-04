/// The single penguinm core package: contracts, API client, auth, feature
/// flags, offline sync, RASP, telemetry, UI/widgets and update checks.
///
/// Import this barrel for everything, or one area library
/// (`package:penguin_core/<area>.dart`) to keep dependencies narrow.
library;

export 'api.dart';
export 'auth.dart';
export 'contracts.dart';
export 'flags.dart';
export 'offline.dart';
export 'rasp.dart';
export 'state.dart';
export 'telemetry.dart';
export 'ui.dart';
// `Unknown` is exported by both auth (AuthState) and update (UpdateStatus);
// the barrel keeps the auth one. Import `update.dart` for UpdateStatus's `Unknown`.
export 'update.dart' hide Unknown;
export 'widgets.dart';
