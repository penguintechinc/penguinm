import 'package:flutter_test/flutter_test.dart';
import 'package:gazer/config/flag_keys.dart';
import 'package:gazer/models/license_state.dart';
import 'package:gazer/pigeon/pipeline.g.dart';
import 'package:gazer/services/feature_flags.dart';
import 'package:gazer/services/source_selector.dart';

void main() {
  const selector = SourceSelector();

  FeatureFlags flagsWith({required bool uvcCapture}) => FeatureFlags(
    LicenseState(
      status: LicenseStatus.valid,
      flags: <String, bool>{
        FlagKeys.cameraStream: true,
        FlagKeys.uvcCapture: uvcCapture,
      },
      lastFetched: DateTime.utc(2026, 9, 14),
      deviceId: 'test-device',
    ),
  );

  final backCamera = VideoDevice(
    id: 'camera:back',
    kind: VideoDeviceKind.backCamera,
    name: 'Back camera',
  );
  final frontCamera = VideoDevice(
    id: 'camera:front',
    kind: VideoDeviceKind.frontCamera,
    name: 'Front camera',
  );
  final elgatoCamera2 = VideoDevice(
    id: 'camera:uvc:2',
    kind: VideoDeviceKind.uvcCamera2,
    name: 'Elgato Cam Link 4K',
    vendorId: 0x0fd9,
    productId: 0x0066,
  );
  final elgatoLibuvc = VideoDevice(
    id: 'usb:uvc:1002',
    kind: VideoDeviceKind.uvcLibuvc,
    name: 'Elgato Cam Link 4K',
    vendorId: 0x0fd9,
    productId: 0x0066,
  );
  final avermediaLibuvc = VideoDevice(
    id: 'usb:uvc:1003',
    kind: VideoDeviceKind.uvcLibuvc,
    name: 'AVerMedia Live Gamer',
    vendorId: 0x07ca,
    productId: 0x0551,
  );

  group('SourceSelector.isUvcKind', () {
    test('returns true only for uvcCamera2 and uvcLibuvc', () {
      expect(SourceSelector.isUvcKind(VideoDeviceKind.uvcCamera2), isTrue);
      expect(SourceSelector.isUvcKind(VideoDeviceKind.uvcLibuvc), isTrue);
      expect(SourceSelector.isUvcKind(VideoDeviceKind.backCamera), isFalse);
      expect(SourceSelector.isUvcKind(VideoDeviceKind.frontCamera), isFalse);
      expect(SourceSelector.isUvcKind(null), isFalse);
    });
  });

  group('flag gating', () {
    test(
      'hides both uvcCamera2 and uvcLibuvc when uvc-capture flag is off (even with forceLibuvc)',
      () {
        final result = selector.select(
          devices: [backCamera, frontCamera, elgatoCamera2, elgatoLibuvc],
          flags: flagsWith(uvcCapture: false),
          forceLibuvc: true,
        );

        expect(result.devices.map((d) => d.id), [
          'camera:back',
          'camera:front',
        ]);
        expect(result.waitingForCamera2, isFalse);
        expect(result.remainingWait, Duration.zero);
      },
    );
  });

  group('cold start (no pending attach window)', () {
    test(
      'prefers uvcCamera2 and deduplicates matching (vendorId, productId) uvcLibuvc',
      () {
        final result = selector.select(
          devices: [backCamera, elgatoCamera2, elgatoLibuvc],
          flags: flagsWith(uvcCapture: true),
          forceLibuvc: false,
        );

        expect(result.devices.map((d) => d.id), [
          'camera:back',
          'camera:uvc:2',
        ]);
        expect(result.waitingForCamera2, isFalse);
      },
    );

    test(
      'exposes uvcLibuvc immediately on cold start when Camera2 is absent',
      () {
        final result = selector.select(
          devices: [backCamera, elgatoLibuvc],
          flags: flagsWith(uvcCapture: true),
          forceLibuvc: false,
        );

        expect(result.devices.map((d) => d.id), [
          'camera:back',
          'usb:uvc:1002',
        ]);
        expect(result.waitingForCamera2, isFalse);
      },
    );

    test(
      'keeps distinct capture cards with different (vendorId, productId)',
      () {
        final result = selector.select(
          devices: [backCamera, elgatoCamera2, elgatoLibuvc, avermediaLibuvc],
          flags: flagsWith(uvcCapture: true),
          forceLibuvc: false,
        );

        expect(result.devices.map((d) => d.id), [
          'camera:back',
          'camera:uvc:2',
          'usb:uvc:1003',
        ]);
        expect(result.waitingForCamera2, isFalse);
      },
    );

    test(
      'collapses duplicate uvcLibuvc entries sharing (vendorId, productId)',
      () {
        final duplicateElgato = VideoDevice(
          id: 'usb:uvc:1009',
          kind: VideoDeviceKind.uvcLibuvc,
          name: 'Elgato Cam Link 4K',
          vendorId: 0x0fd9,
          productId: 0x0066,
        );
        final result = selector.select(
          devices: [backCamera, elgatoLibuvc, duplicateElgato],
          flags: flagsWith(uvcCapture: true),
          forceLibuvc: false,
        );

        expect(result.devices.map((d) => d.id), [
          'camera:back',
          'usb:uvc:1002',
        ]);
      },
    );

    test(
      'does not falsely collapse devices whose vendorId/productId are null',
      () {
        final noVidCamera2 = VideoDevice(
          id: 'camera:uvc:2',
          kind: VideoDeviceKind.uvcCamera2,
          name: 'USB capture card',
        );
        final noVidLibuvc = VideoDevice(
          id: 'usb:uvc:99',
          kind: VideoDeviceKind.uvcLibuvc,
          name: 'USB libuvc card',
        );
        final result = selector.select(
          devices: [backCamera, noVidCamera2, noVidLibuvc],
          flags: flagsWith(uvcCapture: true),
          forceLibuvc: false,
        );

        expect(result.devices.map((d) => d.id), [
          'camera:back',
          'camera:uvc:2',
          'usb:uvc:99',
        ]);
      },
    );
  });

  group('3-second Camera2 attach wait window', () {
    final DateTime attachTime = DateTime.utc(2026, 9, 14, 12, 0, 0);

    test(
      'holds back unmatched uvcLibuvc while elapsed < 3s and reports remainingWait',
      () {
        final atZero = selector.select(
          devices: [backCamera, elgatoLibuvc],
          flags: flagsWith(uvcCapture: true),
          forceLibuvc: false,
          lastUsbAttachAt: attachTime,
          now: attachTime,
        );
        expect(atZero.devices.map((d) => d.id), ['camera:back']);
        expect(atZero.waitingForCamera2, isTrue);
        expect(atZero.remainingWait, const Duration(seconds: 3));

        final justBefore = selector.select(
          devices: [backCamera, elgatoLibuvc],
          flags: flagsWith(uvcCapture: true),
          forceLibuvc: false,
          lastUsbAttachAt: attachTime,
          now: attachTime.add(const Duration(milliseconds: 2999)),
        );
        expect(justBefore.devices.map((d) => d.id), ['camera:back']);
        expect(justBefore.waitingForCamera2, isTrue);
        expect(justBefore.remainingWait, const Duration(milliseconds: 1));
      },
    );

    test('falls back automatically to uvcLibuvc once elapsed >= 3s', () {
      final atBoundary = selector.select(
        devices: [backCamera, elgatoLibuvc],
        flags: flagsWith(uvcCapture: true),
        forceLibuvc: false,
        lastUsbAttachAt: attachTime,
        now: attachTime.add(const Duration(seconds: 3)),
      );
      expect(atBoundary.devices.map((d) => d.id), [
        'camera:back',
        'usb:uvc:1002',
      ]);
      expect(atBoundary.waitingForCamera2, isFalse);
      expect(atBoundary.remainingWait, Duration.zero);
    });

    test('clamps negative clock skew to Duration.zero and keeps waiting', () {
      final skewed = selector.select(
        devices: [backCamera, elgatoLibuvc],
        flags: flagsWith(uvcCapture: true),
        forceLibuvc: false,
        lastUsbAttachAt: attachTime,
        now: attachTime.subtract(const Duration(seconds: 1)),
      );
      expect(skewed.devices.map((d) => d.id), ['camera:back']);
      expect(skewed.waitingForCamera2, isTrue);
      expect(skewed.remainingWait, const Duration(seconds: 3));
    });

    test(
      'selects uvcCamera2 immediately during wait when matching (vendorId, productId) is already present',
      () {
        final result = selector.select(
          devices: [backCamera, elgatoCamera2, elgatoLibuvc],
          flags: flagsWith(uvcCapture: true),
          forceLibuvc: false,
          lastUsbAttachAt: attachTime,
          now: attachTime.add(const Duration(milliseconds: 500)),
        );
        expect(result.devices.map((d) => d.id), [
          'camera:back',
          'camera:uvc:2',
        ]);
        expect(result.waitingForCamera2, isFalse);
      },
    );

    test(
      'shows already-enumerated Camera2 card while holding a second unmatched libuvc card during wait',
      () {
        final result = selector.select(
          devices: [backCamera, elgatoCamera2, elgatoLibuvc, avermediaLibuvc],
          flags: flagsWith(uvcCapture: true),
          forceLibuvc: false,
          lastUsbAttachAt: attachTime,
          now: attachTime.add(const Duration(seconds: 1)),
        );
        expect(result.devices.map((d) => d.id), [
          'camera:back',
          'camera:uvc:2',
        ]);
        expect(result.waitingForCamera2, isTrue);
        expect(result.remainingWait, const Duration(seconds: 2));
      },
    );
  });

  group('forceLibuvc developer override', () {
    final DateTime attachTime = DateTime.utc(2026, 9, 14, 12, 0, 0);

    test('skips the 3s wait and selects uvcLibuvc immediately', () {
      final result = selector.select(
        devices: [backCamera, elgatoLibuvc],
        flags: flagsWith(uvcCapture: true),
        forceLibuvc: true,
        lastUsbAttachAt: attachTime,
        now: attachTime,
      );
      expect(result.devices.map((d) => d.id), ['camera:back', 'usb:uvc:1002']);
      expect(result.waitingForCamera2, isFalse);
      expect(result.remainingWait, Duration.zero);
    });

    test(
      'suppresses uvcCamera2 and deduplicates uvcLibuvc when both are present',
      () {
        final duplicateLibuvc = VideoDevice(
          id: 'usb:uvc:2002',
          kind: VideoDeviceKind.uvcLibuvc,
          name: 'Elgato Cam Link 4K',
          vendorId: 0x0fd9,
          productId: 0x0066,
        );
        final result = selector.select(
          devices: [backCamera, elgatoCamera2, elgatoLibuvc, duplicateLibuvc],
          flags: flagsWith(uvcCapture: true),
          forceLibuvc: true,
          lastUsbAttachAt: attachTime,
          now: attachTime,
        );
        expect(result.devices.map((d) => d.id), [
          'camera:back',
          'usb:uvc:1002',
        ]);
        expect(result.waitingForCamera2, isFalse);
      },
    );
  });
}
