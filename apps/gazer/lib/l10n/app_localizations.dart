import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en')];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Gazer'**
  String get appTitle;

  /// No description provided for @homeScreenTitle.
  ///
  /// In en, this message translates to:
  /// **'Gazer'**
  String get homeScreenTitle;

  /// No description provided for @settingsScreenTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsScreenTitle;

  /// No description provided for @settingsButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsButtonLabel;

  /// No description provided for @versionLabel.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String versionLabel(String version);

  /// No description provided for @sourcePickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Select camera'**
  String get sourcePickerTitle;

  /// No description provided for @sourceBackCameraLabel.
  ///
  /// In en, this message translates to:
  /// **'Back camera'**
  String get sourceBackCameraLabel;

  /// No description provided for @sourceFrontCameraLabel.
  ///
  /// In en, this message translates to:
  /// **'Front camera'**
  String get sourceFrontCameraLabel;

  /// No description provided for @sourcePickerEmptyLabel.
  ///
  /// In en, this message translates to:
  /// **'No cameras found'**
  String get sourcePickerEmptyLabel;

  /// No description provided for @pipCameraTitle.
  ///
  /// In en, this message translates to:
  /// **'Camera Overlay (PiP)'**
  String get pipCameraTitle;

  /// No description provided for @pipCameraSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Bottom-left overlay on top of the capture card (one camera at a time)'**
  String get pipCameraSubtitle;

  /// No description provided for @pipCameraOffLabel.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get pipCameraOffLabel;

  /// No description provided for @goLiveButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Go Live'**
  String get goLiveButtonLabel;

  /// No description provided for @goLiveButtonSemanticsLabel.
  ///
  /// In en, this message translates to:
  /// **'Go live button'**
  String get goLiveButtonSemanticsLabel;

  /// No description provided for @stopButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get stopButtonLabel;

  /// No description provided for @stopButtonSemanticsLabel.
  ///
  /// In en, this message translates to:
  /// **'Stop stream button'**
  String get stopButtonSemanticsLabel;

  /// No description provided for @statusChipIdleLabel.
  ///
  /// In en, this message translates to:
  /// **'Idle'**
  String get statusChipIdleLabel;

  /// No description provided for @statusChipPreparingLabel.
  ///
  /// In en, this message translates to:
  /// **'Preparing'**
  String get statusChipPreparingLabel;

  /// No description provided for @statusChipReadyLabel.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get statusChipReadyLabel;

  /// No description provided for @statusChipConnectingLabel.
  ///
  /// In en, this message translates to:
  /// **'Connecting'**
  String get statusChipConnectingLabel;

  /// No description provided for @statusChipStreamingLabel.
  ///
  /// In en, this message translates to:
  /// **'Streaming'**
  String get statusChipStreamingLabel;

  /// No description provided for @statusChipReconnectingLabel.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting'**
  String get statusChipReconnectingLabel;

  /// No description provided for @statusChipStoppingLabel.
  ///
  /// In en, this message translates to:
  /// **'Stopping'**
  String get statusChipStoppingLabel;

  /// No description provided for @statusChipErrorLabel.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get statusChipErrorLabel;

  /// No description provided for @statusChipSemanticsLabel.
  ///
  /// In en, this message translates to:
  /// **'Stream status: {status}'**
  String statusChipSemanticsLabel(String status);

  /// No description provided for @statusPanelTitle.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get statusPanelTitle;

  /// No description provided for @errorUsbPermissionDeniedMessage.
  ///
  /// In en, this message translates to:
  /// **'USB permission was denied.'**
  String get errorUsbPermissionDeniedMessage;

  /// No description provided for @errorUsbPermissionDeniedAction.
  ///
  /// In en, this message translates to:
  /// **'Reconnect the device and grant permission when prompted.'**
  String get errorUsbPermissionDeniedAction;

  /// No description provided for @errorUvcNoUsableFormatMessage.
  ///
  /// In en, this message translates to:
  /// **'No supported video format (MJPEG/YUY2) was found on this capture card.'**
  String get errorUvcNoUsableFormatMessage;

  /// No description provided for @errorUvcNoUsableFormatAction.
  ///
  /// In en, this message translates to:
  /// **'Ensure the card supports MJPEG or YUY2 (not NV12/HDR-only) and check your USB 2.0/3.0 cable, or use the phone camera.'**
  String get errorUvcNoUsableFormatAction;

  /// No description provided for @errorUvcOpenFailedMessage.
  ///
  /// In en, this message translates to:
  /// **'The capture device could not be opened.'**
  String get errorUvcOpenFailedMessage;

  /// No description provided for @errorUvcOpenFailedAction.
  ///
  /// In en, this message translates to:
  /// **'Reconnect the card. High-draw USB 3.0 cards may need a USB 3.0 cable or powered USB-C hub.'**
  String get errorUvcOpenFailedAction;

  /// No description provided for @errorCameraUnavailableMessage.
  ///
  /// In en, this message translates to:
  /// **'The camera is unavailable.'**
  String get errorCameraUnavailableMessage;

  /// No description provided for @errorCameraUnavailableAction.
  ///
  /// In en, this message translates to:
  /// **'Check camera permission in system settings.'**
  String get errorCameraUnavailableAction;

  /// No description provided for @errorCameraInUseMessage.
  ///
  /// In en, this message translates to:
  /// **'The camera is in use by another app.'**
  String get errorCameraInUseMessage;

  /// No description provided for @errorCameraInUseAction.
  ///
  /// In en, this message translates to:
  /// **'Close other apps using the camera and try again.'**
  String get errorCameraInUseAction;

  /// No description provided for @errorEncoderFailedMessage.
  ///
  /// In en, this message translates to:
  /// **'The video encoder failed to start.'**
  String get errorEncoderFailedMessage;

  /// No description provided for @errorEncoderFailedAction.
  ///
  /// In en, this message translates to:
  /// **'Lower the resolution or bitrate and try again.'**
  String get errorEncoderFailedAction;

  /// No description provided for @errorAudioSourceFailedMessage.
  ///
  /// In en, this message translates to:
  /// **'The audio source failed to start.'**
  String get errorAudioSourceFailedMessage;

  /// No description provided for @errorAudioSourceFailedAction.
  ///
  /// In en, this message translates to:
  /// **'Choose a different audio source in Settings.'**
  String get errorAudioSourceFailedAction;

  /// No description provided for @errorRtmpAuthFailedMessage.
  ///
  /// In en, this message translates to:
  /// **'The server rejected the stream credentials.'**
  String get errorRtmpAuthFailedMessage;

  /// No description provided for @errorRtmpAuthFailedAction.
  ///
  /// In en, this message translates to:
  /// **'Check the username and password in Settings.'**
  String get errorRtmpAuthFailedAction;

  /// No description provided for @errorRtmpConnectFailedMessage.
  ///
  /// In en, this message translates to:
  /// **'Could not connect to the streaming server.'**
  String get errorRtmpConnectFailedMessage;

  /// No description provided for @errorRtmpConnectFailedAction.
  ///
  /// In en, this message translates to:
  /// **'Check the URL and your network connection, then try again.'**
  String get errorRtmpConnectFailedAction;

  /// No description provided for @errorRtmpDisconnectedMessage.
  ///
  /// In en, this message translates to:
  /// **'The stream was disconnected.'**
  String get errorRtmpDisconnectedMessage;

  /// No description provided for @errorRtmpDisconnectedAction.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting automatically; check your network if this repeats.'**
  String get errorRtmpDisconnectedAction;

  /// No description provided for @errorUsbDetachedMessage.
  ///
  /// In en, this message translates to:
  /// **'The USB device was disconnected.'**
  String get errorUsbDetachedMessage;

  /// No description provided for @errorUsbDetachedAction.
  ///
  /// In en, this message translates to:
  /// **'Reconnect the device to resume.'**
  String get errorUsbDetachedAction;

  /// No description provided for @errorServiceStartDeniedMessage.
  ///
  /// In en, this message translates to:
  /// **'The streaming service could not start.'**
  String get errorServiceStartDeniedMessage;

  /// No description provided for @errorServiceStartDeniedAction.
  ///
  /// In en, this message translates to:
  /// **'Grant the notification/camera permissions and try again.'**
  String get errorServiceStartDeniedAction;

  /// No description provided for @errorUnknownMessage.
  ///
  /// In en, this message translates to:
  /// **'An unexpected error occurred.'**
  String get errorUnknownMessage;

  /// No description provided for @errorUnknownAction.
  ///
  /// In en, this message translates to:
  /// **'Try again; open Status for details.'**
  String get errorUnknownAction;

  /// No description provided for @targetSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Stream Target'**
  String get targetSectionTitle;

  /// No description provided for @urlFieldLabel.
  ///
  /// In en, this message translates to:
  /// **'RTMP URL'**
  String get urlFieldLabel;

  /// No description provided for @urlFieldHint.
  ///
  /// In en, this message translates to:
  /// **'rtmp://host/app'**
  String get urlFieldHint;

  /// No description provided for @streamKeyFieldLabel.
  ///
  /// In en, this message translates to:
  /// **'Stream Key'**
  String get streamKeyFieldLabel;

  /// No description provided for @revealStreamKeyLabel.
  ///
  /// In en, this message translates to:
  /// **'Show stream key'**
  String get revealStreamKeyLabel;

  /// No description provided for @usernameFieldLabel.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get usernameFieldLabel;

  /// No description provided for @revealUsernameLabel.
  ///
  /// In en, this message translates to:
  /// **'Show username'**
  String get revealUsernameLabel;

  /// No description provided for @passwordFieldLabel.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get passwordFieldLabel;

  /// No description provided for @revealPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Show password'**
  String get revealPasswordLabel;

  /// No description provided for @qualitySectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Quality'**
  String get qualitySectionTitle;

  /// No description provided for @resolutionFieldLabel.
  ///
  /// In en, this message translates to:
  /// **'Resolution'**
  String get resolutionFieldLabel;

  /// No description provided for @frameRateFieldLabel.
  ///
  /// In en, this message translates to:
  /// **'Frame Rate'**
  String get frameRateFieldLabel;

  /// No description provided for @frameRateOptionLabel.
  ///
  /// In en, this message translates to:
  /// **'{value} fps'**
  String frameRateOptionLabel(int value);

  /// No description provided for @bitrateFieldLabel.
  ///
  /// In en, this message translates to:
  /// **'Video Bitrate'**
  String get bitrateFieldLabel;

  /// No description provided for @bitrateValueLabel.
  ///
  /// In en, this message translates to:
  /// **'{value} kbps'**
  String bitrateValueLabel(int value);

  /// No description provided for @bitrateFieldValueLabel.
  ///
  /// In en, this message translates to:
  /// **'Video Bitrate: {value} kbps'**
  String bitrateFieldValueLabel(int value);

  /// No description provided for @adaptiveBitrateLabel.
  ///
  /// In en, this message translates to:
  /// **'Adaptive Bitrate'**
  String get adaptiveBitrateLabel;

  /// No description provided for @adaptiveBitrateDisabledHint.
  ///
  /// In en, this message translates to:
  /// **'Not enabled for this license tier'**
  String get adaptiveBitrateDisabledHint;

  /// No description provided for @audioSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Audio Source'**
  String get audioSectionTitle;

  /// No description provided for @audioSourceAutoLabel.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get audioSourceAutoLabel;

  /// No description provided for @audioSourceMicLabel.
  ///
  /// In en, this message translates to:
  /// **'Phone Microphone'**
  String get audioSourceMicLabel;

  /// No description provided for @audioSourceUsbLabel.
  ///
  /// In en, this message translates to:
  /// **'USB Audio'**
  String get audioSourceUsbLabel;

  /// No description provided for @audioSourceSilenceLabel.
  ///
  /// In en, this message translates to:
  /// **'Silence'**
  String get audioSourceSilenceLabel;

  /// No description provided for @developerSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Developer'**
  String get developerSectionTitle;

  /// No description provided for @forceLibuvcLabel.
  ///
  /// In en, this message translates to:
  /// **'Force libuvc'**
  String get forceLibuvcLabel;

  /// No description provided for @forceLibuvcSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Skip the 3 s Camera2 wait and use libuvc directly'**
  String get forceLibuvcSubtitle;

  /// No description provided for @saveButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get saveButtonLabel;

  /// No description provided for @saveButtonSemanticsLabel.
  ///
  /// In en, this message translates to:
  /// **'Save settings'**
  String get saveButtonSemanticsLabel;

  /// No description provided for @settingsSavedMessage.
  ///
  /// In en, this message translates to:
  /// **'Settings saved'**
  String get settingsSavedMessage;

  /// No description provided for @validationUrlSchemeError.
  ///
  /// In en, this message translates to:
  /// **'URL must start with rtmp://'**
  String get validationUrlSchemeError;

  /// No description provided for @validationUrlSchemeRtmpsUnsupportedError.
  ///
  /// In en, this message translates to:
  /// **'rtmps:// is not supported in this release - TLS host verification is unavailable. Use rtmp:// instead.'**
  String get validationUrlSchemeRtmpsUnsupportedError;

  /// No description provided for @validationUrlHostError.
  ///
  /// In en, this message translates to:
  /// **'URL must include a host'**
  String get validationUrlHostError;

  /// No description provided for @validationUrlPathError.
  ///
  /// In en, this message translates to:
  /// **'URL must include a path, e.g. /live'**
  String get validationUrlPathError;

  /// No description provided for @validationAuthBothOrNeitherError.
  ///
  /// In en, this message translates to:
  /// **'Enter both username and password, or leave both blank'**
  String get validationAuthBothOrNeitherError;

  /// No description provided for @validationRtmpAuthDisabledError.
  ///
  /// In en, this message translates to:
  /// **'Username/password authentication is not enabled for this license tier'**
  String get validationRtmpAuthDisabledError;

  /// No description provided for @validationUnknownError.
  ///
  /// In en, this message translates to:
  /// **'This field is invalid'**
  String get validationUnknownError;

  /// No description provided for @statusPanelCameraLabel.
  ///
  /// In en, this message translates to:
  /// **'Camera'**
  String get statusPanelCameraLabel;

  /// No description provided for @statusPanelCameraOffLabel.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get statusPanelCameraOffLabel;

  /// No description provided for @statusPanelCameraOnLabel.
  ///
  /// In en, this message translates to:
  /// **'On ({name})'**
  String statusPanelCameraOnLabel(String name);

  /// No description provided for @statusPanelUvcLabel.
  ///
  /// In en, this message translates to:
  /// **'UVC Capture'**
  String get statusPanelUvcLabel;

  /// No description provided for @statusPanelUvcNotConnectedLabel.
  ///
  /// In en, this message translates to:
  /// **'No capture card connected'**
  String get statusPanelUvcNotConnectedLabel;

  /// No description provided for @statusPanelUvcBackendCamera2Label.
  ///
  /// In en, this message translates to:
  /// **'Camera2'**
  String get statusPanelUvcBackendCamera2Label;

  /// No description provided for @statusPanelUvcBackendLibuvcLabel.
  ///
  /// In en, this message translates to:
  /// **'libuvc'**
  String get statusPanelUvcBackendLibuvcLabel;

  /// No description provided for @statusPanelUvcConnectedLabel.
  ///
  /// In en, this message translates to:
  /// **'Connected ({name}, {backend})'**
  String statusPanelUvcConnectedLabel(String name, String backend);

  /// No description provided for @statusPanelUvcStreamingLabel.
  ///
  /// In en, this message translates to:
  /// **'Streaming {name} ({backend}, {format})'**
  String statusPanelUvcStreamingLabel(
    String name,
    String backend,
    String format,
  );

  /// No description provided for @statusPanelUvcDetectedLabel.
  ///
  /// In en, this message translates to:
  /// **'Detected: {summary}'**
  String statusPanelUvcDetectedLabel(String summary);

  /// No description provided for @statusPanelUvcDetectedFlagOffLabel.
  ///
  /// In en, this message translates to:
  /// **'Detected: {summary} (feature flag off)'**
  String statusPanelUvcDetectedFlagOffLabel(String summary);

  /// No description provided for @statusPanelPipCameraLabel.
  ///
  /// In en, this message translates to:
  /// **'PiP Overlay'**
  String get statusPanelPipCameraLabel;

  /// No description provided for @statusPanelStreamLabel.
  ///
  /// In en, this message translates to:
  /// **'Stream'**
  String get statusPanelStreamLabel;

  /// No description provided for @statusPanelConnectionLabel.
  ///
  /// In en, this message translates to:
  /// **'Connection'**
  String get statusPanelConnectionLabel;

  /// No description provided for @statusPanelConnectionProtocolLabel.
  ///
  /// In en, this message translates to:
  /// **'Protocol'**
  String get statusPanelConnectionProtocolLabel;

  /// No description provided for @statusPanelConnectionHostLabel.
  ///
  /// In en, this message translates to:
  /// **'Host'**
  String get statusPanelConnectionHostLabel;

  /// No description provided for @statusPanelConnectionPathLabel.
  ///
  /// In en, this message translates to:
  /// **'Path'**
  String get statusPanelConnectionPathLabel;

  /// No description provided for @statusPanelConnectionKeyLabel.
  ///
  /// In en, this message translates to:
  /// **'Stream Key'**
  String get statusPanelConnectionKeyLabel;

  /// No description provided for @statusPanelConnectionAuthLabel.
  ///
  /// In en, this message translates to:
  /// **'Auth'**
  String get statusPanelConnectionAuthLabel;

  /// No description provided for @statusPanelConnectionAuthYes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get statusPanelConnectionAuthYes;

  /// No description provided for @statusPanelConnectionAuthNo.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get statusPanelConnectionAuthNo;

  /// No description provided for @statusPanelStatsLabel.
  ///
  /// In en, this message translates to:
  /// **'Live Stats'**
  String get statusPanelStatsLabel;

  /// No description provided for @statusPanelBitrateLabel.
  ///
  /// In en, this message translates to:
  /// **'Bitrate: {value} kbps'**
  String statusPanelBitrateLabel(String value);

  /// No description provided for @statusPanelFpsLabel.
  ///
  /// In en, this message translates to:
  /// **'FPS: {value}'**
  String statusPanelFpsLabel(String value);

  /// No description provided for @statusPanelDroppedFramesLabel.
  ///
  /// In en, this message translates to:
  /// **'Dropped frames: {value}'**
  String statusPanelDroppedFramesLabel(String value);

  /// No description provided for @statusPanelUptimeLabel.
  ///
  /// In en, this message translates to:
  /// **'Uptime: {value}'**
  String statusPanelUptimeLabel(String value);

  /// No description provided for @statusPanelReconnectCountLabel.
  ///
  /// In en, this message translates to:
  /// **'Reconnects: {value}'**
  String statusPanelReconnectCountLabel(String value);

  /// No description provided for @statusPanelCongestionLabel.
  ///
  /// In en, this message translates to:
  /// **'Congestion: {value}%'**
  String statusPanelCongestionLabel(String value);

  /// No description provided for @statusPanelConnectivityLabel.
  ///
  /// In en, this message translates to:
  /// **'Connectivity'**
  String get statusPanelConnectivityLabel;

  /// No description provided for @statusPanelOnlineLabel.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get statusPanelOnlineLabel;

  /// No description provided for @statusPanelOfflineLabel.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get statusPanelOfflineLabel;

  /// No description provided for @statusPanelLicenseLabel.
  ///
  /// In en, this message translates to:
  /// **'License'**
  String get statusPanelLicenseLabel;

  /// No description provided for @statusPanelLicenseStatusUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get statusPanelLicenseStatusUnknown;

  /// No description provided for @statusPanelLicenseStatusValid.
  ///
  /// In en, this message translates to:
  /// **'Valid'**
  String get statusPanelLicenseStatusValid;

  /// No description provided for @statusPanelLicenseStatusGracePeriod.
  ///
  /// In en, this message translates to:
  /// **'Grace period'**
  String get statusPanelLicenseStatusGracePeriod;

  /// No description provided for @statusPanelLicenseStatusInvalid.
  ///
  /// In en, this message translates to:
  /// **'Invalid'**
  String get statusPanelLicenseStatusInvalid;

  /// No description provided for @statusPanelLicenseFetchingLabel.
  ///
  /// In en, this message translates to:
  /// **'Fetching features… (required to stream)'**
  String get statusPanelLicenseFetchingLabel;

  /// No description provided for @statusPanelLicenseFetchFailedLabel.
  ///
  /// In en, this message translates to:
  /// **'Could not fetch features — streaming stays disabled'**
  String get statusPanelLicenseFetchFailedLabel;

  /// No description provided for @statusPanelLicenseRetryLabel.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get statusPanelLicenseRetryLabel;

  /// No description provided for @statusPanelLicenseLastFetchedLabel.
  ///
  /// In en, this message translates to:
  /// **'Last fetched: {time}'**
  String statusPanelLicenseLastFetchedLabel(String time);

  /// No description provided for @statusPanelUpdateAvailableLabel.
  ///
  /// In en, this message translates to:
  /// **'Update available: v{version}'**
  String statusPanelUpdateAvailableLabel(String version);

  /// No description provided for @statusPanelUpdateNoneLabel.
  ///
  /// In en, this message translates to:
  /// **'Up to date'**
  String get statusPanelUpdateNoneLabel;

  /// No description provided for @statusPanelForegroundServiceLabel.
  ///
  /// In en, this message translates to:
  /// **'Foreground Service'**
  String get statusPanelForegroundServiceLabel;

  /// No description provided for @statusPanelForegroundServiceActiveLabel.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get statusPanelForegroundServiceActiveLabel;

  /// No description provided for @statusPanelForegroundServiceInactiveLabel.
  ///
  /// In en, this message translates to:
  /// **'Inactive'**
  String get statusPanelForegroundServiceInactiveLabel;

  /// No description provided for @statusPanelCloseButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get statusPanelCloseButtonLabel;

  /// No description provided for @goLiveFailedMessage.
  ///
  /// In en, this message translates to:
  /// **'Could not start the stream. Please try again.'**
  String get goLiveFailedMessage;

  /// No description provided for @settingsSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save settings. Please try again.'**
  String get settingsSaveFailed;

  /// No description provided for @settingsDebugLogsLabel.
  ///
  /// In en, this message translates to:
  /// **'Debug logs'**
  String get settingsDebugLogsLabel;

  /// No description provided for @updateOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open the release page. Please try again.'**
  String get updateOpenFailed;

  /// No description provided for @permissionDeniedMessage.
  ///
  /// In en, this message translates to:
  /// **'Camera and microphone permission are needed to go live.'**
  String get permissionDeniedMessage;

  /// No description provided for @permissionDeniedRetryLabel.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get permissionDeniedRetryLabel;

  /// No description provided for @permissionPermanentlyDeniedMessage.
  ///
  /// In en, this message translates to:
  /// **'Camera or microphone permission was permanently denied.'**
  String get permissionPermanentlyDeniedMessage;

  /// No description provided for @permissionOpenSettingsLabel.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get permissionOpenSettingsLabel;

  /// No description provided for @permissionDismissLabel.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get permissionDismissLabel;

  /// No description provided for @routeNotFoundTitle.
  ///
  /// In en, this message translates to:
  /// **'Page not found'**
  String get routeNotFoundTitle;

  /// No description provided for @routeNotFoundMessage.
  ///
  /// In en, this message translates to:
  /// **'That screen does not exist.'**
  String get routeNotFoundMessage;

  /// No description provided for @routeNotFoundHomeLabel.
  ///
  /// In en, this message translates to:
  /// **'Back to Gazer'**
  String get routeNotFoundHomeLabel;

  /// No description provided for @telemetryEndpointFieldLabel.
  ///
  /// In en, this message translates to:
  /// **'Telemetry endpoint'**
  String get telemetryEndpointFieldLabel;

  /// No description provided for @telemetryEndpointFieldHint.
  ///
  /// In en, this message translates to:
  /// **'https://otel-collector.example.com:4318'**
  String get telemetryEndpointFieldHint;

  /// No description provided for @statusPanelTelemetryLabel.
  ///
  /// In en, this message translates to:
  /// **'Telemetry'**
  String get statusPanelTelemetryLabel;

  /// No description provided for @statusPanelTelemetryDisabledLabel.
  ///
  /// In en, this message translates to:
  /// **'Disabled (no endpoint)'**
  String get statusPanelTelemetryDisabledLabel;

  /// No description provided for @statusPanelTelemetryExportingLabel.
  ///
  /// In en, this message translates to:
  /// **'Exporting'**
  String get statusPanelTelemetryExportingLabel;

  /// No description provided for @statusPanelTelemetryFailedLabel.
  ///
  /// In en, this message translates to:
  /// **'Last export failed'**
  String get statusPanelTelemetryFailedLabel;

  /// No description provided for @waddlesLoginDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Login to Waddles'**
  String get waddlesLoginDialogTitle;

  /// No description provided for @waddlesLoginDialogSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Optional — pull streaming endpoints from your Waddles communities.'**
  String get waddlesLoginDialogSubtitle;

  /// No description provided for @waddlesServerUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'Server URL'**
  String get waddlesServerUrlLabel;

  /// No description provided for @waddlesServerUrlHint.
  ///
  /// In en, this message translates to:
  /// **'https://waddles.app'**
  String get waddlesServerUrlHint;

  /// No description provided for @waddlesServerPresetProdLabel.
  ///
  /// In en, this message translates to:
  /// **'Prod'**
  String get waddlesServerPresetProdLabel;

  /// No description provided for @waddlesServerPresetBetaLabel.
  ///
  /// In en, this message translates to:
  /// **'Beta'**
  String get waddlesServerPresetBetaLabel;

  /// No description provided for @waddlesServerPresetAlphaLabel.
  ///
  /// In en, this message translates to:
  /// **'Alpha'**
  String get waddlesServerPresetAlphaLabel;

  /// No description provided for @waddlesEmailLabel.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get waddlesEmailLabel;

  /// No description provided for @waddlesPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get waddlesPasswordLabel;

  /// No description provided for @waddlesTenantSlugLabel.
  ///
  /// In en, this message translates to:
  /// **'Tenant Slug (optional)'**
  String get waddlesTenantSlugLabel;

  /// No description provided for @waddlesLoginSubmitLabel.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get waddlesLoginSubmitLabel;

  /// No description provided for @waddlesLoginCancelLabel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get waddlesLoginCancelLabel;

  /// No description provided for @waddlesLoginSubmittingLabel.
  ///
  /// In en, this message translates to:
  /// **'Signing in…'**
  String get waddlesLoginSubmittingLabel;

  /// No description provided for @waddlesLoginInvalidServerUrlError.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid https:// server URL.'**
  String get waddlesLoginInvalidServerUrlError;

  /// No description provided for @waddlesLoginMissingCredentialsError.
  ///
  /// In en, this message translates to:
  /// **'Enter both email and password.'**
  String get waddlesLoginMissingCredentialsError;

  /// No description provided for @waddlesLoginInvalidCredentialsError.
  ///
  /// In en, this message translates to:
  /// **'Invalid email or password.'**
  String get waddlesLoginInvalidCredentialsError;

  /// No description provided for @waddlesLoginEmailVerificationRequiredError.
  ///
  /// In en, this message translates to:
  /// **'Verify your Waddles email address before signing in.'**
  String get waddlesLoginEmailVerificationRequiredError;

  /// No description provided for @waddlesLoginNetworkError.
  ///
  /// In en, this message translates to:
  /// **'Could not reach the Waddles server. Check the URL and network.'**
  String get waddlesLoginNetworkError;

  /// No description provided for @waddlesLoginGenericError.
  ///
  /// In en, this message translates to:
  /// **'Could not sign in to Waddles. Please try again.'**
  String get waddlesLoginGenericError;

  /// No description provided for @waddlesErrorTimeout.
  ///
  /// In en, this message translates to:
  /// **'Connection timed out while contacting Waddles. Check the server URL and network.'**
  String get waddlesErrorTimeout;

  /// No description provided for @waddlesErrorTls.
  ///
  /// In en, this message translates to:
  /// **'Secure connection (TLS) failed. Check the server URL and certificate.'**
  String get waddlesErrorTls;

  /// No description provided for @waddlesErrorNetwork.
  ///
  /// In en, this message translates to:
  /// **'Could not reach the Waddles server. Check the server URL and internet connection.'**
  String get waddlesErrorNetwork;

  /// No description provided for @waddlesErrorAccessBlocked.
  ///
  /// In en, this message translates to:
  /// **'Access blocked by server or firewall (HTTP {code}). Check Cloudflare Access or network permissions.'**
  String waddlesErrorAccessBlocked(int code);

  /// No description provided for @waddlesErrorNotFound.
  ///
  /// In en, this message translates to:
  /// **'Waddles API was not found at this URL (HTTP {code}). Check the server URL.'**
  String waddlesErrorNotFound(int code);

  /// No description provided for @waddlesErrorRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many requests (HTTP {code}). Wait a moment and try again.'**
  String waddlesErrorRateLimited(int code);

  /// No description provided for @waddlesErrorServerUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Waddles server is temporarily unavailable (HTTP {code}). Try again later.'**
  String waddlesErrorServerUnavailable(int code);

  /// No description provided for @waddlesErrorFeatureNotEnabled.
  ///
  /// In en, this message translates to:
  /// **'Streaming bridges require a paid Waddles community plan (HTTP {code}).'**
  String waddlesErrorFeatureNotEnabled(int code);

  /// No description provided for @waddlesErrorUnexpectedStatus.
  ///
  /// In en, this message translates to:
  /// **'Unexpected response from Waddles (HTTP {code}). Please try again.'**
  String waddlesErrorUnexpectedStatus(int code);

  /// No description provided for @waddlesSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Waddles Destinations'**
  String get waddlesSectionTitle;

  /// No description provided for @waddlesLoginButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Login to Waddles'**
  String get waddlesLoginButtonLabel;

  /// No description provided for @waddlesSignedOutHint.
  ///
  /// In en, this message translates to:
  /// **'Optional — sign in to load your community streaming endpoints, or enter an RTMP URL manually below.'**
  String get waddlesSignedOutHint;

  /// No description provided for @waddlesConnectedHeader.
  ///
  /// In en, this message translates to:
  /// **'Connected to {host}'**
  String waddlesConnectedHeader(String host);

  /// No description provided for @waddlesConnectedAsHeader.
  ///
  /// In en, this message translates to:
  /// **'{user} · {host}'**
  String waddlesConnectedAsHeader(String user, String host);

  /// No description provided for @waddlesRefreshTooltip.
  ///
  /// In en, this message translates to:
  /// **'Refresh destinations'**
  String get waddlesRefreshTooltip;

  /// No description provided for @waddlesSignOutLabel.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get waddlesSignOutLabel;

  /// No description provided for @waddlesFilterSupportedLabel.
  ///
  /// In en, this message translates to:
  /// **'Supported (RTMP)'**
  String get waddlesFilterSupportedLabel;

  /// No description provided for @waddlesFilterRtmpLabel.
  ///
  /// In en, this message translates to:
  /// **'RTMP'**
  String get waddlesFilterRtmpLabel;

  /// No description provided for @waddlesFilterRtmpsLabel.
  ///
  /// In en, this message translates to:
  /// **'RTMPS'**
  String get waddlesFilterRtmpsLabel;

  /// No description provided for @waddlesFilterWhipLabel.
  ///
  /// In en, this message translates to:
  /// **'WHIP'**
  String get waddlesFilterWhipLabel;

  /// No description provided for @waddlesFilterWhepLabel.
  ///
  /// In en, this message translates to:
  /// **'WHEP'**
  String get waddlesFilterWhepLabel;

  /// No description provided for @waddlesFilterSrtLabel.
  ///
  /// In en, this message translates to:
  /// **'SRT'**
  String get waddlesFilterSrtLabel;

  /// No description provided for @waddlesFilterAllLabel.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get waddlesFilterAllLabel;

  /// No description provided for @waddlesFilterChipWithCount.
  ///
  /// In en, this message translates to:
  /// **'{label} ({count})'**
  String waddlesFilterChipWithCount(String label, int count);

  /// No description provided for @waddlesDestinationsLoadingLabel.
  ///
  /// In en, this message translates to:
  /// **'Loading Waddles endpoints…'**
  String get waddlesDestinationsLoadingLabel;

  /// No description provided for @waddlesDestinationsEmptyAllLabel.
  ///
  /// In en, this message translates to:
  /// **'No streaming endpoints found for your Waddles communities.'**
  String get waddlesDestinationsEmptyAllLabel;

  /// No description provided for @waddlesDestinationsEmptyFilteredLabel.
  ///
  /// In en, this message translates to:
  /// **'No endpoints match this protocol filter.'**
  String get waddlesDestinationsEmptyFilteredLabel;

  /// No description provided for @waddlesDestinationsLoadErrorLabel.
  ///
  /// In en, this message translates to:
  /// **'Could not load Waddles destinations. Check your connection and retry.'**
  String get waddlesDestinationsLoadErrorLabel;

  /// No description provided for @waddlesDestinationsSessionExpiredLabel.
  ///
  /// In en, this message translates to:
  /// **'Your Waddles session expired. Sign in again to refresh endpoints.'**
  String get waddlesDestinationsSessionExpiredLabel;

  /// No description provided for @waddlesDestinationsRetryLabel.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get waddlesDestinationsRetryLabel;

  /// No description provided for @waddlesDestinationUseButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Use endpoint'**
  String get waddlesDestinationUseButtonLabel;

  /// No description provided for @waddlesDestinationSelectedBadge.
  ///
  /// In en, this message translates to:
  /// **'Selected'**
  String get waddlesDestinationSelectedBadge;

  /// No description provided for @waddlesDestinationRtmpsPendingLabel.
  ///
  /// In en, this message translates to:
  /// **'TLS check pending'**
  String get waddlesDestinationRtmpsPendingLabel;

  /// No description provided for @waddlesDestinationNotSupportedLabel.
  ///
  /// In en, this message translates to:
  /// **'Not yet supported'**
  String get waddlesDestinationNotSupportedLabel;

  /// No description provided for @waddlesDestinationPlaybackOnlyLabel.
  ///
  /// In en, this message translates to:
  /// **'Playback only'**
  String get waddlesDestinationPlaybackOnlyLabel;

  /// No description provided for @waddlesDestinationForwardingLabel.
  ///
  /// In en, this message translates to:
  /// **'Forwards to: {platforms}'**
  String waddlesDestinationForwardingLabel(String platforms);

  /// No description provided for @waddlesDestinationKeySetLabel.
  ///
  /// In en, this message translates to:
  /// **'Stream key set ({fingerprint})'**
  String waddlesDestinationKeySetLabel(String fingerprint);

  /// No description provided for @waddlesDestinationKeySetNoFingerprintLabel.
  ///
  /// In en, this message translates to:
  /// **'Stream key configured'**
  String get waddlesDestinationKeySetNoFingerprintLabel;

  /// No description provided for @waddlesDestinationKeyNotSetLabel.
  ///
  /// In en, this message translates to:
  /// **'No stream key yet'**
  String get waddlesDestinationKeyNotSetLabel;

  /// No description provided for @waddlesCreateKeyButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Create Key'**
  String get waddlesCreateKeyButtonLabel;

  /// No description provided for @waddlesRotateKeyButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Rotate Key'**
  String get waddlesRotateKeyButtonLabel;

  /// No description provided for @waddlesRotateKeyConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Rotate stream key?'**
  String get waddlesRotateKeyConfirmTitle;

  /// No description provided for @waddlesRotateKeyConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'Rotating the key for {community} immediately invalidates the previous key and stops any active stream using it.'**
  String waddlesRotateKeyConfirmMessage(String community);

  /// No description provided for @waddlesRotateKeyConfirmAction.
  ///
  /// In en, this message translates to:
  /// **'Rotate key'**
  String get waddlesRotateKeyConfirmAction;

  /// No description provided for @waddlesKeyActionSuccessMessage.
  ///
  /// In en, this message translates to:
  /// **'Stream key updated and applied.'**
  String get waddlesKeyActionSuccessMessage;

  /// No description provided for @waddlesKeyActionErrorMessage.
  ///
  /// In en, this message translates to:
  /// **'Could not update the stream key. Please try again.'**
  String get waddlesKeyActionErrorMessage;

  /// No description provided for @waddlesGatewayNotConfiguredLabel.
  ///
  /// In en, this message translates to:
  /// **'No streaming gateway configured for this community yet.'**
  String get waddlesGatewayNotConfiguredLabel;

  /// No description provided for @waddlesCreateGatewayButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Create Gateway'**
  String get waddlesCreateGatewayButtonLabel;

  /// No description provided for @waddlesGatewayCreatedMessage.
  ///
  /// In en, this message translates to:
  /// **'Streaming gateway created and applied.'**
  String get waddlesGatewayCreatedMessage;

  /// No description provided for @waddlesBridgesSectionLabel.
  ///
  /// In en, this message translates to:
  /// **'Streaming bridges'**
  String get waddlesBridgesSectionLabel;

  /// No description provided for @waddlesAddBridgeButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Add Bridge'**
  String get waddlesAddBridgeButtonLabel;

  /// No description provided for @waddlesAddBridgeDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Create streaming bridge'**
  String get waddlesAddBridgeDialogTitle;

  /// No description provided for @waddlesAddBridgeDialogSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Forward this Waddles community broadcast to an external RTMP or RTMPS destination.'**
  String get waddlesAddBridgeDialogSubtitle;

  /// No description provided for @waddlesBridgePlatformLabel.
  ///
  /// In en, this message translates to:
  /// **'Platform'**
  String get waddlesBridgePlatformLabel;

  /// No description provided for @waddlesBridgeUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'RTMP / RTMPS URL'**
  String get waddlesBridgeUrlLabel;

  /// No description provided for @waddlesBridgeUrlHint.
  ///
  /// In en, this message translates to:
  /// **'rtmp://live.twitch.tv/app'**
  String get waddlesBridgeUrlHint;

  /// No description provided for @waddlesBridgeStreamKeyLabel.
  ///
  /// In en, this message translates to:
  /// **'Destination Stream Key'**
  String get waddlesBridgeStreamKeyLabel;

  /// No description provided for @waddlesBridgeStreamKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Enter destination stream key'**
  String get waddlesBridgeStreamKeyHint;

  /// No description provided for @waddlesBridgeMaxResolutionLabel.
  ///
  /// In en, this message translates to:
  /// **'Max resolution'**
  String get waddlesBridgeMaxResolutionLabel;

  /// No description provided for @waddlesBridgeForceCutLabel.
  ///
  /// In en, this message translates to:
  /// **'Force cut'**
  String get waddlesBridgeForceCutLabel;

  /// No description provided for @waddlesBridgeForceCutSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Cut over from an existing feed immediately'**
  String get waddlesBridgeForceCutSubtitle;

  /// No description provided for @waddlesBridgeCreateSubmitLabel.
  ///
  /// In en, this message translates to:
  /// **'Create Bridge'**
  String get waddlesBridgeCreateSubmitLabel;

  /// No description provided for @waddlesBridgeCreatingLabel.
  ///
  /// In en, this message translates to:
  /// **'Creating…'**
  String get waddlesBridgeCreatingLabel;

  /// No description provided for @waddlesBridgeInvalidUrlError.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid rtmp:// or rtmps:// URL.'**
  String get waddlesBridgeInvalidUrlError;

  /// No description provided for @waddlesBridgeMissingStreamKeyError.
  ///
  /// In en, this message translates to:
  /// **'Enter the destination stream key.'**
  String get waddlesBridgeMissingStreamKeyError;

  /// No description provided for @waddlesBridgeConflictError.
  ///
  /// In en, this message translates to:
  /// **'A streaming bridge with those settings already exists.'**
  String get waddlesBridgeConflictError;

  /// No description provided for @waddlesBridgeCreatedMessage.
  ///
  /// In en, this message translates to:
  /// **'Streaming bridge created ({platform}).'**
  String waddlesBridgeCreatedMessage(String platform);

  /// No description provided for @waddlesBridgeCreateErrorMessage.
  ///
  /// In en, this message translates to:
  /// **'Could not create streaming bridge. Please try again.'**
  String get waddlesBridgeCreateErrorMessage;

  /// No description provided for @waddlesBridgeForceCutUpdatedMessage.
  ///
  /// In en, this message translates to:
  /// **'Force cut updated ({platform}).'**
  String waddlesBridgeForceCutUpdatedMessage(String platform);

  /// No description provided for @waddlesBridgeForceCutErrorMessage.
  ///
  /// In en, this message translates to:
  /// **'Could not update force cut. Please try again.'**
  String get waddlesBridgeForceCutErrorMessage;

  /// No description provided for @waddlesBridgeDeleteTooltip.
  ///
  /// In en, this message translates to:
  /// **'Remove streaming bridge'**
  String get waddlesBridgeDeleteTooltip;

  /// No description provided for @waddlesBridgeDeleteConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove streaming bridge?'**
  String get waddlesBridgeDeleteConfirmTitle;

  /// No description provided for @waddlesBridgeDeleteConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'Remove the {platform} streaming bridge ({url}) from {community}?'**
  String waddlesBridgeDeleteConfirmMessage(
    String platform,
    String url,
    String community,
  );

  /// No description provided for @waddlesBridgeDeleteConfirmAction.
  ///
  /// In en, this message translates to:
  /// **'Remove bridge'**
  String get waddlesBridgeDeleteConfirmAction;

  /// No description provided for @waddlesBridgeDeletedMessage.
  ///
  /// In en, this message translates to:
  /// **'Streaming bridge removed.'**
  String get waddlesBridgeDeletedMessage;

  /// No description provided for @waddlesBridgeDeleteErrorMessage.
  ///
  /// In en, this message translates to:
  /// **'Could not remove streaming bridge. Please try again.'**
  String get waddlesBridgeDeleteErrorMessage;

  /// No description provided for @waddlesBridgeDisabledBadge.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get waddlesBridgeDisabledBadge;

  /// No description provided for @waddlesBridgeForceCutChipLabel.
  ///
  /// In en, this message translates to:
  /// **'Force cut'**
  String get waddlesBridgeForceCutChipLabel;

  /// No description provided for @waddlesDestinationAppliedMessage.
  ///
  /// In en, this message translates to:
  /// **'Target set to {label}.'**
  String waddlesDestinationAppliedMessage(String label);

  /// No description provided for @waddlesDestinationAppliedNeedsKeyMessage.
  ///
  /// In en, this message translates to:
  /// **'Target set to {label}. Set or create a stream key in Settings before going live.'**
  String waddlesDestinationAppliedNeedsKeyMessage(String label);

  /// No description provided for @waddlesDestinationSaveFailedMessage.
  ///
  /// In en, this message translates to:
  /// **'Could not apply the selected destination. Please try again.'**
  String get waddlesDestinationSaveFailedMessage;

  /// No description provided for @waddlesSheetCloseTooltip.
  ///
  /// In en, this message translates to:
  /// **'Close destinations'**
  String get waddlesSheetCloseTooltip;

  /// No description provided for @waddlesHomeDestinationsButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Waddles Destinations'**
  String get waddlesHomeDestinationsButtonLabel;

  /// No description provided for @outputPreviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Output Preview'**
  String get outputPreviewTitle;

  /// No description provided for @outputPreviewSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Exact feed sent to destination'**
  String get outputPreviewSubtitle;

  /// No description provided for @outputPreviewShowLabel.
  ///
  /// In en, this message translates to:
  /// **'Show'**
  String get outputPreviewShowLabel;

  /// No description provided for @outputPreviewHideLabel.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get outputPreviewHideLabel;

  /// No description provided for @outputPreviewExpandTooltip.
  ///
  /// In en, this message translates to:
  /// **'Expand preview'**
  String get outputPreviewExpandTooltip;

  /// No description provided for @outputPreviewCloseTooltip.
  ///
  /// In en, this message translates to:
  /// **'Close expanded preview'**
  String get outputPreviewCloseTooltip;

  /// No description provided for @outputPreviewIdlePlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Preview displays the exact encoded feed once you tap Go Live.'**
  String get outputPreviewIdlePlaceholder;

  /// No description provided for @outputPreviewHiddenPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Preview hidden — your stream continues unaffected.'**
  String get outputPreviewHiddenPlaceholder;

  /// No description provided for @outputPreviewUnavailableLabel.
  ///
  /// In en, this message translates to:
  /// **'Preview unavailable — your stream is unaffected.'**
  String get outputPreviewUnavailableLabel;

  /// No description provided for @outputPreviewAttachingLabel.
  ///
  /// In en, this message translates to:
  /// **'Attaching preview…'**
  String get outputPreviewAttachingLabel;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
