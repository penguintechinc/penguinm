import '../models/gazer_settings.dart';
import '../pigeon/pipeline.g.dart';
import 'source_selector.dart';

/// Resolves the user's [AudioSourceChoice] to the Pigeon audio device id
/// `PipelineController.goLive` passes as `StreamConfig.audioDeviceId`.
///
/// Implements the spec's audio-follows-video-source rule: "auto = camera ->
/// mic / UVC (Camera2 or libuvc) -> USB audio if available else mic"; an
/// explicit `usbAudio` choice falls back to mic when no USB audio device is
/// currently listed, rather than failing Go Live outright. Stateless and
/// side-effect free.
class AudioSourceSelector {
  const AudioSourceSelector();

  /// [selectedVideoKind] is the currently-selected video device's kind (null
  /// if none is selected yet); [audioDevices] is the live
  /// `audioDevicesProvider` list.
  String deviceIdFor({
    required AudioSourceChoice choice,
    required VideoDeviceKind? selectedVideoKind,
    required List<AudioDevice> audioDevices,
  }) {
    final bool hasUsbAudio = audioDevices.any(
      (AudioDevice d) => d.kind == AudioDeviceKind.usbAudio,
    );
    switch (choice) {
      case AudioSourceChoice.silence:
        return 'audio:silence';
      case AudioSourceChoice.mic:
        return 'audio:mic';
      case AudioSourceChoice.usbAudio:
        return hasUsbAudio ? 'audio:usb' : 'audio:mic';
      case AudioSourceChoice.auto:
        final bool followsUsb =
            SourceSelector.isUvcKind(selectedVideoKind) && hasUsbAudio;
        return followsUsb ? 'audio:usb' : 'audio:mic';
    }
  }
}
