import 'package:flutter_test/flutter_test.dart';
import 'package:gazer/models/gazer_settings.dart';
import 'package:gazer/pigeon/pipeline.g.dart';
import 'package:gazer/services/audio_source_selector.dart';

void main() {
  const selector = AudioSourceSelector();
  // Not `const`: the Pigeon-generated AudioDevice class has a plain
  // (non-const) constructor and mutable fields, so neither this instance
  // nor a list literal containing it can be `const`.
  final usbAudioDevice = AudioDevice(
    id: 'audio:usb',
    kind: AudioDeviceKind.usbAudio,
    name: 'USB audio',
  );
  final micDevice = AudioDevice(
    id: 'audio:mic',
    kind: AudioDeviceKind.mic,
    name: 'Phone Microphone',
  );

  group('AudioSourceSelector.deviceIdFor (table-driven)', () {
    final cases =
        <
          String,
          ({
            AudioSourceChoice choice,
            VideoDeviceKind? videoKind,
            List<AudioDevice> audioDevices,
            String expected,
          })
        >{
          'silence always wins regardless of video source or USB audio presence':
              (
                choice: AudioSourceChoice.silence,
                videoKind: VideoDeviceKind.uvcCamera2,
                audioDevices: [usbAudioDevice],
                expected: 'audio:silence',
              ),
          'silence always wins for uvcLibuvc even when USB audio is present': (
            choice: AudioSourceChoice.silence,
            videoKind: VideoDeviceKind.uvcLibuvc,
            audioDevices: [usbAudioDevice],
            expected: 'audio:silence',
          ),
          'mic is explicit even when USB audio is present': (
            choice: AudioSourceChoice.mic,
            videoKind: VideoDeviceKind.uvcCamera2,
            audioDevices: [usbAudioDevice],
            expected: 'audio:mic',
          ),
          'mic is explicit for uvcLibuvc even when USB audio is present': (
            choice: AudioSourceChoice.mic,
            videoKind: VideoDeviceKind.uvcLibuvc,
            audioDevices: [usbAudioDevice, micDevice],
            expected: 'audio:mic',
          ),
          'explicit usbAudio resolves to audio:usb when present': (
            choice: AudioSourceChoice.usbAudio,
            videoKind: VideoDeviceKind.backCamera,
            audioDevices: [usbAudioDevice],
            expected: 'audio:usb',
          ),
          'explicit usbAudio falls back to mic when absent': (
            choice: AudioSourceChoice.usbAudio,
            videoKind: VideoDeviceKind.backCamera,
            audioDevices: [],
            expected: 'audio:mic',
          ),
          'auto with a phone camera selected follows to mic': (
            choice: AudioSourceChoice.auto,
            videoKind: VideoDeviceKind.backCamera,
            audioDevices: [usbAudioDevice],
            expected: 'audio:mic',
          ),
          'auto with a UVC Camera2 source selected and USB audio present follows to USB audio':
              (
                choice: AudioSourceChoice.auto,
                videoKind: VideoDeviceKind.uvcCamera2,
                audioDevices: [usbAudioDevice],
                expected: 'audio:usb',
              ),
          'auto with a UVC Camera2 source selected but no USB audio falls back to mic':
              (
                choice: AudioSourceChoice.auto,
                videoKind: VideoDeviceKind.uvcCamera2,
                audioDevices: [],
                expected: 'audio:mic',
              ),
          'auto with a UVC libuvc source selected and USB audio present follows to USB audio':
              (
                choice: AudioSourceChoice.auto,
                videoKind: VideoDeviceKind.uvcLibuvc,
                audioDevices: [usbAudioDevice],
                expected: 'audio:usb',
              ),
          'auto with a UVC libuvc source selected but no USB audio falls back to mic':
              (
                choice: AudioSourceChoice.auto,
                videoKind: VideoDeviceKind.uvcLibuvc,
                audioDevices: [],
                expected: 'audio:mic',
              ),
          'auto with no video device selected yet defaults to mic': (
            choice: AudioSourceChoice.auto,
            videoKind: null,
            audioDevices: [usbAudioDevice],
            expected: 'audio:mic',
          ),
        };

    cases.forEach((description, testCase) {
      test(description, () {
        final result = selector.deviceIdFor(
          choice: testCase.choice,
          selectedVideoKind: testCase.videoKind,
          audioDevices: testCase.audioDevices,
        );
        expect(result, testCase.expected);
      });
    });
  });
}
