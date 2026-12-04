// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Gazer';

  @override
  String get homeScreenTitle => 'Gazer';

  @override
  String get settingsScreenTitle => 'Settings';

  @override
  String get settingsButtonLabel => 'Settings';

  @override
  String versionLabel(String version) {
    return 'Version $version';
  }

  @override
  String get sourcePickerTitle => 'Select camera';

  @override
  String get sourceBackCameraLabel => 'Back camera';

  @override
  String get sourceFrontCameraLabel => 'Front camera';

  @override
  String get sourcePickerEmptyLabel => 'No cameras found';

  @override
  String get pipCameraTitle => 'Camera Overlay (PiP)';

  @override
  String get pipCameraSubtitle =>
      'Bottom-left overlay on top of the capture card (one camera at a time)';

  @override
  String get pipCameraOffLabel => 'Off';

  @override
  String get goLiveButtonLabel => 'Go Live';

  @override
  String get goLiveButtonSemanticsLabel => 'Go live button';

  @override
  String get stopButtonLabel => 'Stop';

  @override
  String get stopButtonSemanticsLabel => 'Stop stream button';

  @override
  String get statusChipIdleLabel => 'Idle';

  @override
  String get statusChipPreparingLabel => 'Preparing';

  @override
  String get statusChipReadyLabel => 'Ready';

  @override
  String get statusChipConnectingLabel => 'Connecting';

  @override
  String get statusChipStreamingLabel => 'Streaming';

  @override
  String get statusChipReconnectingLabel => 'Reconnecting';

  @override
  String get statusChipStoppingLabel => 'Stopping';

  @override
  String get statusChipErrorLabel => 'Error';

  @override
  String statusChipSemanticsLabel(String status) {
    return 'Stream status: $status';
  }

  @override
  String get statusPanelTitle => 'Status';

  @override
  String get errorUsbPermissionDeniedMessage => 'USB permission was denied.';

  @override
  String get errorUsbPermissionDeniedAction =>
      'Reconnect the device and grant permission when prompted.';

  @override
  String get errorUvcNoUsableFormatMessage =>
      'No supported video format (MJPEG/YUY2) was found on this capture card.';

  @override
  String get errorUvcNoUsableFormatAction =>
      'Ensure the card supports MJPEG or YUY2 (not NV12/HDR-only) and check your USB 2.0/3.0 cable, or use the phone camera.';

  @override
  String get errorUvcOpenFailedMessage =>
      'The capture device could not be opened.';

  @override
  String get errorUvcOpenFailedAction =>
      'Reconnect the card. High-draw USB 3.0 cards may need a USB 3.0 cable or powered USB-C hub.';

  @override
  String get errorCameraUnavailableMessage => 'The camera is unavailable.';

  @override
  String get errorCameraUnavailableAction =>
      'Check camera permission in system settings.';

  @override
  String get errorCameraInUseMessage => 'The camera is in use by another app.';

  @override
  String get errorCameraInUseAction =>
      'Close other apps using the camera and try again.';

  @override
  String get errorEncoderFailedMessage => 'The video encoder failed to start.';

  @override
  String get errorEncoderFailedAction =>
      'Lower the resolution or bitrate and try again.';

  @override
  String get errorAudioSourceFailedMessage =>
      'The audio source failed to start.';

  @override
  String get errorAudioSourceFailedAction =>
      'Choose a different audio source in Settings.';

  @override
  String get errorRtmpAuthFailedMessage =>
      'The server rejected the stream credentials.';

  @override
  String get errorRtmpAuthFailedAction =>
      'Check the username and password in Settings.';

  @override
  String get errorRtmpConnectFailedMessage =>
      'Could not connect to the streaming server.';

  @override
  String get errorRtmpConnectFailedAction =>
      'Check the URL and your network connection, then try again.';

  @override
  String get errorRtmpDisconnectedMessage => 'The stream was disconnected.';

  @override
  String get errorRtmpDisconnectedAction =>
      'Reconnecting automatically; check your network if this repeats.';

  @override
  String get errorUsbDetachedMessage => 'The USB device was disconnected.';

  @override
  String get errorUsbDetachedAction => 'Reconnect the device to resume.';

  @override
  String get errorServiceStartDeniedMessage =>
      'The streaming service could not start.';

  @override
  String get errorServiceStartDeniedAction =>
      'Grant the notification/camera permissions and try again.';

  @override
  String get errorUnknownMessage => 'An unexpected error occurred.';

  @override
  String get errorUnknownAction => 'Try again; open Status for details.';

  @override
  String get targetSectionTitle => 'Stream Target';

  @override
  String get urlFieldLabel => 'RTMP URL';

  @override
  String get urlFieldHint => 'rtmp://host/app';

  @override
  String get streamKeyFieldLabel => 'Stream Key';

  @override
  String get revealStreamKeyLabel => 'Show stream key';

  @override
  String get usernameFieldLabel => 'Username';

  @override
  String get revealUsernameLabel => 'Show username';

  @override
  String get passwordFieldLabel => 'Password';

  @override
  String get revealPasswordLabel => 'Show password';

  @override
  String get qualitySectionTitle => 'Quality';

  @override
  String get resolutionFieldLabel => 'Resolution';

  @override
  String get frameRateFieldLabel => 'Frame Rate';

  @override
  String frameRateOptionLabel(int value) {
    return '$value fps';
  }

  @override
  String get bitrateFieldLabel => 'Video Bitrate';

  @override
  String bitrateValueLabel(int value) {
    return '$value kbps';
  }

  @override
  String bitrateFieldValueLabel(int value) {
    return 'Video Bitrate: $value kbps';
  }

  @override
  String get adaptiveBitrateLabel => 'Adaptive Bitrate';

  @override
  String get adaptiveBitrateDisabledHint => 'Not enabled for this license tier';

  @override
  String get audioSectionTitle => 'Audio Source';

  @override
  String get audioSourceAutoLabel => 'Automatic';

  @override
  String get audioSourceMicLabel => 'Phone Microphone';

  @override
  String get audioSourceUsbLabel => 'USB Audio';

  @override
  String get audioSourceSilenceLabel => 'Silence';

  @override
  String get developerSectionTitle => 'Developer';

  @override
  String get forceLibuvcLabel => 'Force libuvc';

  @override
  String get forceLibuvcSubtitle =>
      'Skip the 3 s Camera2 wait and use libuvc directly';

  @override
  String get saveButtonLabel => 'Save';

  @override
  String get saveButtonSemanticsLabel => 'Save settings';

  @override
  String get settingsSavedMessage => 'Settings saved';

  @override
  String get validationUrlSchemeError => 'URL must start with rtmp://';

  @override
  String get validationUrlSchemeRtmpsUnsupportedError =>
      'rtmps:// is not supported in this release - TLS host verification is unavailable. Use rtmp:// instead.';

  @override
  String get validationUrlHostError => 'URL must include a host';

  @override
  String get validationUrlPathError => 'URL must include a path, e.g. /live';

  @override
  String get validationAuthBothOrNeitherError =>
      'Enter both username and password, or leave both blank';

  @override
  String get validationRtmpAuthDisabledError =>
      'Username/password authentication is not enabled for this license tier';

  @override
  String get validationUnknownError => 'This field is invalid';

  @override
  String get statusPanelCameraLabel => 'Camera';

  @override
  String get statusPanelCameraOffLabel => 'Off';

  @override
  String statusPanelCameraOnLabel(String name) {
    return 'On ($name)';
  }

  @override
  String get statusPanelUvcLabel => 'UVC Capture';

  @override
  String get statusPanelUvcNotConnectedLabel => 'No capture card connected';

  @override
  String get statusPanelUvcBackendCamera2Label => 'Camera2';

  @override
  String get statusPanelUvcBackendLibuvcLabel => 'libuvc';

  @override
  String statusPanelUvcConnectedLabel(String name, String backend) {
    return 'Connected ($name, $backend)';
  }

  @override
  String statusPanelUvcStreamingLabel(
    String name,
    String backend,
    String format,
  ) {
    return 'Streaming $name ($backend, $format)';
  }

  @override
  String statusPanelUvcDetectedLabel(String summary) {
    return 'Detected: $summary';
  }

  @override
  String statusPanelUvcDetectedFlagOffLabel(String summary) {
    return 'Detected: $summary (feature flag off)';
  }

  @override
  String get statusPanelPipCameraLabel => 'PiP Overlay';

  @override
  String get statusPanelStreamLabel => 'Stream';

  @override
  String get statusPanelConnectionLabel => 'Connection';

  @override
  String get statusPanelConnectionProtocolLabel => 'Protocol';

  @override
  String get statusPanelConnectionHostLabel => 'Host';

  @override
  String get statusPanelConnectionPathLabel => 'Path';

  @override
  String get statusPanelConnectionKeyLabel => 'Stream Key';

  @override
  String get statusPanelConnectionAuthLabel => 'Auth';

  @override
  String get statusPanelConnectionAuthYes => 'Yes';

  @override
  String get statusPanelConnectionAuthNo => 'No';

  @override
  String get statusPanelStatsLabel => 'Live Stats';

  @override
  String statusPanelBitrateLabel(String value) {
    return 'Bitrate: $value kbps';
  }

  @override
  String statusPanelFpsLabel(String value) {
    return 'FPS: $value';
  }

  @override
  String statusPanelDroppedFramesLabel(String value) {
    return 'Dropped frames: $value';
  }

  @override
  String statusPanelUptimeLabel(String value) {
    return 'Uptime: $value';
  }

  @override
  String statusPanelReconnectCountLabel(String value) {
    return 'Reconnects: $value';
  }

  @override
  String statusPanelCongestionLabel(String value) {
    return 'Congestion: $value%';
  }

  @override
  String get statusPanelConnectivityLabel => 'Connectivity';

  @override
  String get statusPanelOnlineLabel => 'Online';

  @override
  String get statusPanelOfflineLabel => 'Offline';

  @override
  String get statusPanelLicenseLabel => 'License';

  @override
  String get statusPanelLicenseStatusUnknown => 'Unknown';

  @override
  String get statusPanelLicenseStatusValid => 'Valid';

  @override
  String get statusPanelLicenseStatusGracePeriod => 'Grace period';

  @override
  String get statusPanelLicenseStatusInvalid => 'Invalid';

  @override
  String get statusPanelLicenseFetchingLabel =>
      'Fetching features… (required to stream)';

  @override
  String get statusPanelLicenseFetchFailedLabel =>
      'Could not fetch features — streaming stays disabled';

  @override
  String get statusPanelLicenseRetryLabel => 'Retry';

  @override
  String statusPanelLicenseLastFetchedLabel(String time) {
    return 'Last fetched: $time';
  }

  @override
  String statusPanelUpdateAvailableLabel(String version) {
    return 'Update available: v$version';
  }

  @override
  String get statusPanelUpdateNoneLabel => 'Up to date';

  @override
  String get statusPanelForegroundServiceLabel => 'Foreground Service';

  @override
  String get statusPanelForegroundServiceActiveLabel => 'Active';

  @override
  String get statusPanelForegroundServiceInactiveLabel => 'Inactive';

  @override
  String get statusPanelCloseButtonLabel => 'Close';

  @override
  String get goLiveFailedMessage =>
      'Could not start the stream. Please try again.';

  @override
  String get settingsSaveFailed => 'Failed to save settings. Please try again.';

  @override
  String get settingsDebugLogsLabel => 'Debug logs';

  @override
  String get updateOpenFailed =>
      'Could not open the release page. Please try again.';

  @override
  String get permissionDeniedMessage =>
      'Camera and microphone permission are needed to go live.';

  @override
  String get permissionDeniedRetryLabel => 'Retry';

  @override
  String get permissionPermanentlyDeniedMessage =>
      'Camera or microphone permission was permanently denied.';

  @override
  String get permissionOpenSettingsLabel => 'Open settings';

  @override
  String get permissionDismissLabel => 'Not now';

  @override
  String get routeNotFoundTitle => 'Page not found';

  @override
  String get routeNotFoundMessage => 'That screen does not exist.';

  @override
  String get routeNotFoundHomeLabel => 'Back to Gazer';

  @override
  String get telemetryEndpointFieldLabel => 'Telemetry endpoint';

  @override
  String get telemetryEndpointFieldHint =>
      'https://otel-collector.example.com:4318';

  @override
  String get statusPanelTelemetryLabel => 'Telemetry';

  @override
  String get statusPanelTelemetryDisabledLabel => 'Disabled (no endpoint)';

  @override
  String get statusPanelTelemetryExportingLabel => 'Exporting';

  @override
  String get statusPanelTelemetryFailedLabel => 'Last export failed';

  @override
  String get waddlesLoginDialogTitle => 'Login to Waddles';

  @override
  String get waddlesLoginDialogSubtitle =>
      'Optional — pull streaming endpoints from your Waddles communities.';

  @override
  String get waddlesServerUrlLabel => 'Server URL';

  @override
  String get waddlesServerUrlHint => 'https://waddles.app';

  @override
  String get waddlesServerPresetProdLabel => 'Prod';

  @override
  String get waddlesServerPresetBetaLabel => 'Beta';

  @override
  String get waddlesServerPresetAlphaLabel => 'Alpha';

  @override
  String get waddlesEmailLabel => 'Email';

  @override
  String get waddlesPasswordLabel => 'Password';

  @override
  String get waddlesTenantSlugLabel => 'Tenant Slug (optional)';

  @override
  String get waddlesLoginSubmitLabel => 'Sign in';

  @override
  String get waddlesLoginCancelLabel => 'Cancel';

  @override
  String get waddlesLoginSubmittingLabel => 'Signing in…';

  @override
  String get waddlesLoginInvalidServerUrlError =>
      'Enter a valid https:// server URL.';

  @override
  String get waddlesLoginMissingCredentialsError =>
      'Enter both email and password.';

  @override
  String get waddlesLoginInvalidCredentialsError =>
      'Invalid email or password.';

  @override
  String get waddlesLoginEmailVerificationRequiredError =>
      'Verify your Waddles email address before signing in.';

  @override
  String get waddlesLoginNetworkError =>
      'Could not reach the Waddles server. Check the URL and network.';

  @override
  String get waddlesLoginGenericError =>
      'Could not sign in to Waddles. Please try again.';

  @override
  String get waddlesErrorTimeout =>
      'Connection timed out while contacting Waddles. Check the server URL and network.';

  @override
  String get waddlesErrorTls =>
      'Secure connection (TLS) failed. Check the server URL and certificate.';

  @override
  String get waddlesErrorNetwork =>
      'Could not reach the Waddles server. Check the server URL and internet connection.';

  @override
  String waddlesErrorAccessBlocked(int code) {
    return 'Access blocked by server or firewall (HTTP $code). Check Cloudflare Access or network permissions.';
  }

  @override
  String waddlesErrorNotFound(int code) {
    return 'Waddles API was not found at this URL (HTTP $code). Check the server URL.';
  }

  @override
  String waddlesErrorRateLimited(int code) {
    return 'Too many requests (HTTP $code). Wait a moment and try again.';
  }

  @override
  String waddlesErrorServerUnavailable(int code) {
    return 'Waddles server is temporarily unavailable (HTTP $code). Try again later.';
  }

  @override
  String waddlesErrorFeatureNotEnabled(int code) {
    return 'Streaming bridges require a paid Waddles community plan (HTTP $code).';
  }

  @override
  String waddlesErrorUnexpectedStatus(int code) {
    return 'Unexpected response from Waddles (HTTP $code). Please try again.';
  }

  @override
  String get waddlesSectionTitle => 'Waddles Destinations';

  @override
  String get waddlesLoginButtonLabel => 'Login to Waddles';

  @override
  String get waddlesSignedOutHint =>
      'Optional — sign in to load your community streaming endpoints, or enter an RTMP URL manually below.';

  @override
  String waddlesConnectedHeader(String host) {
    return 'Connected to $host';
  }

  @override
  String waddlesConnectedAsHeader(String user, String host) {
    return '$user · $host';
  }

  @override
  String get waddlesRefreshTooltip => 'Refresh destinations';

  @override
  String get waddlesSignOutLabel => 'Sign out';

  @override
  String get waddlesFilterSupportedLabel => 'Supported (RTMP)';

  @override
  String get waddlesFilterRtmpLabel => 'RTMP';

  @override
  String get waddlesFilterRtmpsLabel => 'RTMPS';

  @override
  String get waddlesFilterWhipLabel => 'WHIP';

  @override
  String get waddlesFilterWhepLabel => 'WHEP';

  @override
  String get waddlesFilterSrtLabel => 'SRT';

  @override
  String get waddlesFilterAllLabel => 'All';

  @override
  String waddlesFilterChipWithCount(String label, int count) {
    return '$label ($count)';
  }

  @override
  String get waddlesDestinationsLoadingLabel => 'Loading Waddles endpoints…';

  @override
  String get waddlesDestinationsEmptyAllLabel =>
      'No streaming endpoints found for your Waddles communities.';

  @override
  String get waddlesDestinationsEmptyFilteredLabel =>
      'No endpoints match this protocol filter.';

  @override
  String get waddlesDestinationsLoadErrorLabel =>
      'Could not load Waddles destinations. Check your connection and retry.';

  @override
  String get waddlesDestinationsSessionExpiredLabel =>
      'Your Waddles session expired. Sign in again to refresh endpoints.';

  @override
  String get waddlesDestinationsRetryLabel => 'Retry';

  @override
  String get waddlesDestinationUseButtonLabel => 'Use endpoint';

  @override
  String get waddlesDestinationSelectedBadge => 'Selected';

  @override
  String get waddlesDestinationRtmpsPendingLabel => 'TLS check pending';

  @override
  String get waddlesDestinationNotSupportedLabel => 'Not yet supported';

  @override
  String get waddlesDestinationPlaybackOnlyLabel => 'Playback only';

  @override
  String waddlesDestinationForwardingLabel(String platforms) {
    return 'Forwards to: $platforms';
  }

  @override
  String waddlesDestinationKeySetLabel(String fingerprint) {
    return 'Stream key set ($fingerprint)';
  }

  @override
  String get waddlesDestinationKeySetNoFingerprintLabel =>
      'Stream key configured';

  @override
  String get waddlesDestinationKeyNotSetLabel => 'No stream key yet';

  @override
  String get waddlesCreateKeyButtonLabel => 'Create Key';

  @override
  String get waddlesRotateKeyButtonLabel => 'Rotate Key';

  @override
  String get waddlesRotateKeyConfirmTitle => 'Rotate stream key?';

  @override
  String waddlesRotateKeyConfirmMessage(String community) {
    return 'Rotating the key for $community immediately invalidates the previous key and stops any active stream using it.';
  }

  @override
  String get waddlesRotateKeyConfirmAction => 'Rotate key';

  @override
  String get waddlesKeyActionSuccessMessage =>
      'Stream key updated and applied.';

  @override
  String get waddlesKeyActionErrorMessage =>
      'Could not update the stream key. Please try again.';

  @override
  String get waddlesGatewayNotConfiguredLabel =>
      'No streaming gateway configured for this community yet.';

  @override
  String get waddlesCreateGatewayButtonLabel => 'Create Gateway';

  @override
  String get waddlesGatewayCreatedMessage =>
      'Streaming gateway created and applied.';

  @override
  String get waddlesBridgesSectionLabel => 'Streaming bridges';

  @override
  String get waddlesAddBridgeButtonLabel => 'Add Bridge';

  @override
  String get waddlesAddBridgeDialogTitle => 'Create streaming bridge';

  @override
  String get waddlesAddBridgeDialogSubtitle =>
      'Forward this Waddles community broadcast to an external RTMP or RTMPS destination.';

  @override
  String get waddlesBridgePlatformLabel => 'Platform';

  @override
  String get waddlesBridgeUrlLabel => 'RTMP / RTMPS URL';

  @override
  String get waddlesBridgeUrlHint => 'rtmp://live.twitch.tv/app';

  @override
  String get waddlesBridgeStreamKeyLabel => 'Destination Stream Key';

  @override
  String get waddlesBridgeStreamKeyHint => 'Enter destination stream key';

  @override
  String get waddlesBridgeMaxResolutionLabel => 'Max resolution';

  @override
  String get waddlesBridgeForceCutLabel => 'Force cut';

  @override
  String get waddlesBridgeForceCutSubtitle =>
      'Cut over from an existing feed immediately';

  @override
  String get waddlesBridgeCreateSubmitLabel => 'Create Bridge';

  @override
  String get waddlesBridgeCreatingLabel => 'Creating…';

  @override
  String get waddlesBridgeInvalidUrlError =>
      'Enter a valid rtmp:// or rtmps:// URL.';

  @override
  String get waddlesBridgeMissingStreamKeyError =>
      'Enter the destination stream key.';

  @override
  String get waddlesBridgeConflictError =>
      'A streaming bridge with those settings already exists.';

  @override
  String waddlesBridgeCreatedMessage(String platform) {
    return 'Streaming bridge created ($platform).';
  }

  @override
  String get waddlesBridgeCreateErrorMessage =>
      'Could not create streaming bridge. Please try again.';

  @override
  String waddlesBridgeForceCutUpdatedMessage(String platform) {
    return 'Force cut updated ($platform).';
  }

  @override
  String get waddlesBridgeForceCutErrorMessage =>
      'Could not update force cut. Please try again.';

  @override
  String get waddlesBridgeDeleteTooltip => 'Remove streaming bridge';

  @override
  String get waddlesBridgeDeleteConfirmTitle => 'Remove streaming bridge?';

  @override
  String waddlesBridgeDeleteConfirmMessage(
    String platform,
    String url,
    String community,
  ) {
    return 'Remove the $platform streaming bridge ($url) from $community?';
  }

  @override
  String get waddlesBridgeDeleteConfirmAction => 'Remove bridge';

  @override
  String get waddlesBridgeDeletedMessage => 'Streaming bridge removed.';

  @override
  String get waddlesBridgeDeleteErrorMessage =>
      'Could not remove streaming bridge. Please try again.';

  @override
  String get waddlesBridgeDisabledBadge => 'Disabled';

  @override
  String get waddlesBridgeForceCutChipLabel => 'Force cut';

  @override
  String waddlesDestinationAppliedMessage(String label) {
    return 'Target set to $label.';
  }

  @override
  String waddlesDestinationAppliedNeedsKeyMessage(String label) {
    return 'Target set to $label. Set or create a stream key in Settings before going live.';
  }

  @override
  String get waddlesDestinationSaveFailedMessage =>
      'Could not apply the selected destination. Please try again.';

  @override
  String get waddlesSheetCloseTooltip => 'Close destinations';

  @override
  String get waddlesHomeDestinationsButtonLabel => 'Waddles Destinations';

  @override
  String get outputPreviewTitle => 'Output Preview';

  @override
  String get outputPreviewSubtitle => 'Exact feed sent to destination';

  @override
  String get outputPreviewShowLabel => 'Show';

  @override
  String get outputPreviewHideLabel => 'Hide';

  @override
  String get outputPreviewExpandTooltip => 'Expand preview';

  @override
  String get outputPreviewCloseTooltip => 'Close expanded preview';

  @override
  String get outputPreviewIdlePlaceholder =>
      'Preview displays the exact encoded feed once you tap Go Live.';

  @override
  String get outputPreviewHiddenPlaceholder =>
      'Preview hidden — your stream continues unaffected.';

  @override
  String get outputPreviewUnavailableLabel =>
      'Preview unavailable — your stream is unaffected.';

  @override
  String get outputPreviewAttachingLabel => 'Attaching preview…';
}
