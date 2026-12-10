/// FeatureFlags: PostHog flag source + license-server tier, cached for
/// offline use, plus the FeatureGate widget. Unseen flags default OFF.
library;

export 'src/flags/config.dart';
export 'src/flags/license_tier.dart';
export 'src/flags/license_entitlement.dart';
export 'src/flags/flag_source.dart';
export 'src/flags/posthog_flag_source.dart';
export 'src/flags/license_source.dart';
export 'src/flags/penguin_license_source.dart';
export 'src/flags/cached_flags.dart';
export 'src/flags/flag_cache.dart';
export 'src/flags/feature_flags.dart';
export 'src/flags/feature_gate.dart';
export 'src/flags/providers.dart';
