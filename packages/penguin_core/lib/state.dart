/// Riverpod wiring for the cross-cutting contracts: the persisted
/// `AppConfigController`, `KeyValueStore` implementations, and the shared
/// clock / logger / sink / RASP-engine providers every feature builds on.
library;

export 'src/state/app_config_controller.dart';
export 'src/state/providers.dart';
