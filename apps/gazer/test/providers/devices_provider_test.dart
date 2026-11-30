import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gazer/models/gazer_settings.dart';
import 'package:gazer/models/license_state.dart';
import 'package:gazer/pigeon/pipeline.g.dart';
import 'package:gazer/providers/devices_provider.dart';
import 'package:gazer/providers/license_provider.dart';
import 'package:gazer/providers/settings_provider.dart';
import 'package:gazer/telemetry/gazer_telemetry.dart';
import 'package:gazer/telemetry/telemetry_config.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../helpers/fake_host_api.dart';
import '../helpers/fakes.dart';

void main() {
  tearDown(GazerTelemetry.resetForTest);

  LicenseState licenseWith({required bool uvcOn}) => LicenseState(
    status: LicenseStatus.valid,
    flags: <String, bool>{'waddlebot.gazer.uvc-capture': uvcOn},
    lastFetched: DateTime.utc(2026, 9, 14),
    deviceId: 'test-device',
  );

  test(
    'videoDevicesProvider forwards GazerHostApi.listVideoDevices()',
    () async {
      final host = FakeGazerHostApi();
      final container = ProviderContainer(
        overrides: [gazerHostApiProvider.overrideWithValue(host)],
      );
      addTearDown(container.dispose);

      final devices = await container.read(videoDevicesProvider.future);

      expect(devices, isEmpty);
      expect(host.calls, contains('listVideoDevices'));
    },
  );

  test(
    'audioDevicesProvider forwards GazerHostApi.listAudioDevices()',
    () async {
      final host = FakeGazerHostApi();
      final container = ProviderContainer(
        overrides: [gazerHostApiProvider.overrideWithValue(host)],
      );
      addTearDown(container.dispose);

      final devices = await container.read(audioDevicesProvider.future);

      expect(devices, isEmpty);
      expect(host.calls, contains('listAudioDevices'));
    },
  );

  test(
    'videoDevicesProvider re-fetches and increments gazer.uvc.attach when a UVC device attach event arrives',
    () async {
      final List<String> metricNames = <String>[];
      GazerTelemetry.init(
        const TelemetryConfig(
          endpoint: 'http://127.0.0.1:4318',
          protocol: 'http/json',
          headers: <String, String>{},
          serviceName: 'gazer-test',
          serviceVersion: '0.0.0',
          deploymentEnvironment: 'test',
        ),
        client: MockClient((http.Request request) async {
          if (request.url.path == '/v1/metrics') {
            final Map<String, dynamic> decoded =
                jsonDecode(request.body) as Map<String, dynamic>;
            for (final dynamic rm in decoded['resourceMetrics'] as List) {
              for (final dynamic sm
                  in (rm as Map<String, dynamic>)['scopeMetrics'] as List) {
                for (final dynamic metric
                    in (sm as Map<String, dynamic>)['metrics'] as List) {
                  metricNames.add(
                    (metric as Map<String, dynamic>)['name'] as String,
                  );
                }
              }
            }
          }
          return http.Response('', 200);
        }),
      );

      final host = FakeGazerHostApi();
      // Override nativeEventBridgeProvider with the fake's own bridge so
      // emitUsbAttached reaches the provider under test. Keep an active
      // listener so autoDispose does not dispose the provider between reads
      // (proving ref.invalidateSelf() actually drives the re-fetch).
      final container = ProviderContainer(
        overrides: [
          gazerHostApiProvider.overrideWithValue(host),
          nativeEventBridgeProvider.overrideWithValue(host.bridge),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(videoDevicesProvider, (_, _) {});
      addTearDown(sub.close);

      expect(await container.read(videoDevicesProvider.future), isEmpty);

      host.videoDevices = [
        VideoDevice(
          id: 'camera:uvc:2',
          kind: VideoDeviceKind.uvcCamera2,
          name: 'USB capture card',
        ),
      ];
      await host.emitUsbAttached(host.videoDevices.single);

      final refreshed = await container.read(videoDevicesProvider.future);
      expect(refreshed, hasLength(1));
      expect(refreshed.single.id, 'camera:uvc:2');

      await GazerTelemetry.flush();
      expect(metricNames, contains('gazer.uvc.attach'));
    },
  );

  test(
    'videoDevicesProvider re-fetches when a UVC device detach event arrives',
    () async {
      final host = FakeGazerHostApi()
        ..videoDevices = [
          VideoDevice(
            id: 'camera:uvc:2',
            kind: VideoDeviceKind.uvcCamera2,
            name: 'USB capture card',
          ),
        ];
      final container = ProviderContainer(
        overrides: [
          gazerHostApiProvider.overrideWithValue(host),
          nativeEventBridgeProvider.overrideWithValue(host.bridge),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(videoDevicesProvider, (_, _) {});
      addTearDown(sub.close);

      expect(await container.read(videoDevicesProvider.future), hasLength(1));

      host.videoDevices = [];
      await host.emitUsbDetached('camera:uvc:2');

      expect(await container.read(videoDevicesProvider.future), isEmpty);
    },
  );

  test(
    'audioDevicesProvider re-fetches when UVC attach and detach events arrive',
    () async {
      final host = FakeGazerHostApi();
      final container = ProviderContainer(
        overrides: [
          gazerHostApiProvider.overrideWithValue(host),
          nativeEventBridgeProvider.overrideWithValue(host.bridge),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(audioDevicesProvider, (_, _) {});
      addTearDown(sub.close);

      expect(await container.read(audioDevicesProvider.future), isEmpty);

      host.audioDevices = [
        AudioDevice(
          id: 'audio:usb',
          kind: AudioDeviceKind.usbAudio,
          name: 'USB audio',
        ),
      ];
      await host.emitUsbAttached(
        VideoDevice(
          id: 'camera:uvc:2',
          kind: VideoDeviceKind.uvcCamera2,
          name: 'USB capture card',
        ),
      );
      expect(await container.read(audioDevicesProvider.future), hasLength(1));

      host.audioDevices = [];
      await host.emitUsbDetached('camera:uvc:2');

      expect(await container.read(audioDevicesProvider.future), isEmpty);
    },
  );

  test(
    'visibleVideoDevicesProvider hides UVC devices when the uvc-capture flag is off, shows them when on',
    () async {
      final host = FakeGazerHostApi()
        ..videoDevices = [
          VideoDevice(
            id: 'camera:back',
            kind: VideoDeviceKind.backCamera,
            name: 'Back camera',
          ),
          VideoDevice(
            id: 'camera:uvc:2',
            kind: VideoDeviceKind.uvcCamera2,
            name: 'USB capture card',
          ),
          VideoDevice(
            id: 'camera:libuvc:0',
            kind: VideoDeviceKind.uvcLibuvc,
            name: 'USB libuvc card',
          ),
        ];

      final offContainer = ProviderContainer(
        overrides: [
          gazerHostApiProvider.overrideWithValue(host),
          settingsRepositoryProvider.overrideWithValue(
            FakeSettingsRepository(),
          ),
          licenseProvider.overrideWith(
            (Ref ref) async => licenseWith(uvcOn: false),
          ),
        ],
      );
      addTearDown(offContainer.dispose);
      await offContainer.read(licenseProvider.future);
      await offContainer.read(settingsProvider.future);
      final visibleWhenOff = await offContainer.read(
        visibleVideoDevicesProvider.future,
      );
      expect(visibleWhenOff.map((d) => d.id), ['camera:back']);

      final onContainer = ProviderContainer(
        overrides: [
          gazerHostApiProvider.overrideWithValue(host),
          settingsRepositoryProvider.overrideWithValue(
            FakeSettingsRepository(),
          ),
          licenseProvider.overrideWith(
            (Ref ref) async => licenseWith(uvcOn: true),
          ),
        ],
      );
      addTearDown(onContainer.dispose);
      await onContainer.read(licenseProvider.future);
      await onContainer.read(settingsProvider.future);
      final visibleWhenOn = await onContainer.read(
        visibleVideoDevicesProvider.future,
      );
      expect(visibleWhenOn.map((d) => d.id), [
        'camera:back',
        'camera:uvc:2',
        'camera:libuvc:0',
      ]);
    },
  );

  test(
    'visibleVideoDevicesProvider keeps UVC devices hidden while license is still loading and reacts when resolved',
    () async {
      final host = FakeGazerHostApi()
        ..videoDevices = [
          VideoDevice(
            id: 'camera:back',
            kind: VideoDeviceKind.backCamera,
            name: 'Back camera',
          ),
          VideoDevice(
            id: 'camera:uvc:2',
            kind: VideoDeviceKind.uvcCamera2,
            name: 'USB capture card',
          ),
        ];
      final Completer<LicenseState> licenseGate = Completer<LicenseState>();
      final container = ProviderContainer(
        overrides: [
          gazerHostApiProvider.overrideWithValue(host),
          settingsRepositoryProvider.overrideWithValue(
            FakeSettingsRepository(),
          ),
          licenseProvider.overrideWith((Ref ref) => licenseGate.future),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(visibleVideoDevicesProvider, (_, _) {});
      addTearDown(sub.close);

      final beforeLicense = await container.read(
        visibleVideoDevicesProvider.future,
      );
      expect(beforeLicense.map((d) => d.id), ['camera:back']);

      licenseGate.complete(licenseWith(uvcOn: true));
      await Future<void>.delayed(Duration.zero);

      final afterLicense = await container.read(
        visibleVideoDevicesProvider.future,
      );
      expect(afterLicense.map((d) => d.id), ['camera:back', 'camera:uvc:2']);
    },
  );

  group('M3 SourceSelector & 3-second Camera2 wait integration', () {
    final backCamera = VideoDevice(
      id: 'camera:back',
      kind: VideoDeviceKind.backCamera,
      name: 'Back camera',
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

    test(
      'waits for Camera2 after uvcLibuvc attach, then re-polls video and audio devices and falls back to uvcLibuvc when Camera2 stays absent',
      () async {
        final usbAudio = AudioDevice(
          id: 'audio:usb',
          kind: AudioDeviceKind.usbAudio,
          name: 'USB audio',
        );
        final host = FakeGazerHostApi()..videoDevices = [backCamera];
        final container = ProviderContainer(
          overrides: [
            gazerHostApiProvider.overrideWithValue(host),
            nativeEventBridgeProvider.overrideWithValue(host.bridge),
            settingsRepositoryProvider.overrideWithValue(
              FakeSettingsRepository(),
            ),
            licenseProvider.overrideWith(
              (Ref ref) async => licenseWith(uvcOn: true),
            ),
            camera2WaitDurationProvider.overrideWithValue(
              const Duration(milliseconds: 30),
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(licenseProvider.future);
        await container.read(settingsProvider.future);
        final sub = container.listen(visibleVideoDevicesProvider, (_, _) {});
        addTearDown(sub.close);
        final audioSub = container.listen(audioDevicesProvider, (_, _) {});
        addTearDown(audioSub.close);

        expect(
          (await container.read(
            visibleVideoDevicesProvider.future,
          )).map((d) => d.id),
          ['camera:back'],
        );
        expect(await container.read(audioDevicesProvider.future), isEmpty);

        // At attach time (t=0), UsbManager sees the capture card immediately
        // while AudioManager may not have registered the UAC input yet.
        host.videoDevices = [backCamera, elgatoLibuvc];
        await host.emitUsbAttached(elgatoLibuvc);

        final duringWait = await container.read(sourceSelectionProvider.future);
        expect(duringWait.waitingForCamera2, isTrue);
        expect(duringWait.devices.map((d) => d.id), ['camera:back']);
        expect(await container.read(audioDevicesProvider.future), isEmpty);

        final int listCallsDuringWait = host.calls
            .where((c) => c == 'listVideoDevices')
            .length;

        // UAC audio enumerates asynchronously during the 3s grace window.
        host.audioDevices = [usbAudio];

        // Wait past the 30ms override so the grace timer fires and re-polls
        // both videoDevicesProvider and audioDevicesProvider.
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final afterWait = await container.read(sourceSelectionProvider.future);
        expect(afterWait.waitingForCamera2, isFalse);
        expect(afterWait.devices.map((d) => d.id), [
          'camera:back',
          'usb:uvc:1002',
        ]);
        expect(
          (await container.read(audioDevicesProvider.future)).map((d) => d.id),
          ['audio:usb'],
        );
        expect(
          host.calls.where((c) => c == 'listVideoDevices').length,
          greaterThan(listCallsDuringWait),
        );
      },
    );

    test(
      're-poll after wait selects uvcCamera2 and deduplicates uvcLibuvc when Camera2 appears during the window',
      () async {
        final host = FakeGazerHostApi()..videoDevices = [backCamera];
        final container = ProviderContainer(
          overrides: [
            gazerHostApiProvider.overrideWithValue(host),
            nativeEventBridgeProvider.overrideWithValue(host.bridge),
            settingsRepositoryProvider.overrideWithValue(
              FakeSettingsRepository(),
            ),
            licenseProvider.overrideWith(
              (Ref ref) async => licenseWith(uvcOn: true),
            ),
            camera2WaitDurationProvider.overrideWithValue(
              const Duration(milliseconds: 30),
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(licenseProvider.future);
        await container.read(settingsProvider.future);
        final sub = container.listen(visibleVideoDevicesProvider, (_, _) {});
        addTearDown(sub.close);

        await container.read(visibleVideoDevicesProvider.future);

        host.videoDevices = [backCamera, elgatoLibuvc];
        await host.emitUsbAttached(elgatoLibuvc);
        expect(
          (await container.read(
            visibleVideoDevicesProvider.future,
          )).map((d) => d.id),
          ['camera:back'],
        );

        // Camera2 external HAL enumerates before the grace window ends.
        host.videoDevices = [backCamera, elgatoCamera2, elgatoLibuvc];
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final afterPoll = await container.read(
          visibleVideoDevicesProvider.future,
        );
        expect(afterPoll.map((d) => d.id), ['camera:back', 'camera:uvc:2']);
      },
    );

    test(
      'uvcCamera2 attach event clears an active wait window immediately',
      () async {
        final host = FakeGazerHostApi()..videoDevices = [backCamera];
        final container = ProviderContainer(
          overrides: [
            gazerHostApiProvider.overrideWithValue(host),
            nativeEventBridgeProvider.overrideWithValue(host.bridge),
            settingsRepositoryProvider.overrideWithValue(
              FakeSettingsRepository(),
            ),
            licenseProvider.overrideWith(
              (Ref ref) async => licenseWith(uvcOn: true),
            ),
            // Long duration proves the uvcCamera2 attach cleared it rather
            // than the timer expiring.
            camera2WaitDurationProvider.overrideWithValue(
              const Duration(seconds: 30),
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(licenseProvider.future);
        await container.read(settingsProvider.future);
        final sub = container.listen(visibleVideoDevicesProvider, (_, _) {});
        addTearDown(sub.close);
        await container.read(visibleVideoDevicesProvider.future);

        host.videoDevices = [backCamera, elgatoLibuvc];
        await host.emitUsbAttached(elgatoLibuvc);
        expect(
          (await container.read(
            sourceSelectionProvider.future,
          )).waitingForCamera2,
          isTrue,
        );

        host.videoDevices = [backCamera, elgatoCamera2, elgatoLibuvc];
        await host.emitUsbAttached(elgatoCamera2);

        final selection = await container.read(sourceSelectionProvider.future);
        expect(selection.waitingForCamera2, isFalse);
        expect(selection.devices.map((d) => d.id), [
          'camera:back',
          'camera:uvc:2',
        ]);
      },
    );

    test(
      'forceLibuvc skips the 3-second wait at attach time and suppresses uvcCamera2',
      () async {
        final host = FakeGazerHostApi()..videoDevices = [backCamera];
        final settingsRepo = FakeSettingsRepository(
          GazerSettings.defaults().copyWith(forceLibuvc: true),
        );
        final container = ProviderContainer(
          overrides: [
            gazerHostApiProvider.overrideWithValue(host),
            nativeEventBridgeProvider.overrideWithValue(host.bridge),
            settingsRepositoryProvider.overrideWithValue(settingsRepo),
            licenseProvider.overrideWith(
              (Ref ref) async => licenseWith(uvcOn: true),
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(licenseProvider.future);
        await container.read(settingsProvider.future);
        final sub = container.listen(visibleVideoDevicesProvider, (_, _) {});
        addTearDown(sub.close);
        await container.read(visibleVideoDevicesProvider.future);

        host.videoDevices = [backCamera, elgatoCamera2, elgatoLibuvc];
        await host.emitUsbAttached(elgatoLibuvc);

        final selection = await container.read(sourceSelectionProvider.future);
        expect(selection.waitingForCamera2, isFalse);
        expect(selection.devices.map((d) => d.id), [
          'camera:back',
          'usb:uvc:1002',
        ]);
      },
    );

    test(
      'toggling forceLibuvc ON mid-wait cancels the wait and immediately exposes uvcLibuvc',
      () async {
        final host = FakeGazerHostApi()..videoDevices = [backCamera];
        final settingsRepo = FakeSettingsRepository();
        final container = ProviderContainer(
          overrides: [
            gazerHostApiProvider.overrideWithValue(host),
            nativeEventBridgeProvider.overrideWithValue(host.bridge),
            settingsRepositoryProvider.overrideWithValue(settingsRepo),
            licenseProvider.overrideWith(
              (Ref ref) async => licenseWith(uvcOn: true),
            ),
            camera2WaitDurationProvider.overrideWithValue(
              const Duration(seconds: 30),
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(licenseProvider.future);
        await container.read(settingsProvider.future);
        final sub = container.listen(visibleVideoDevicesProvider, (_, _) {});
        addTearDown(sub.close);
        await container.read(visibleVideoDevicesProvider.future);

        host.videoDevices = [backCamera, elgatoLibuvc];
        await host.emitUsbAttached(elgatoLibuvc);
        expect(
          (await container.read(
            sourceSelectionProvider.future,
          )).waitingForCamera2,
          isTrue,
        );

        await container
            .read(settingsProvider.notifier)
            .save(GazerSettings.defaults().copyWith(forceLibuvc: true));
        await Future<void>.delayed(Duration.zero);

        final selection = await container.read(sourceSelectionProvider.future);
        expect(selection.waitingForCamera2, isFalse);
        expect(selection.devices.map((d) => d.id), [
          'camera:back',
          'usb:uvc:1002',
        ]);
      },
    );

    test(
      'usbDetached during the wait window cancels the timer and clears waiting state',
      () async {
        final host = FakeGazerHostApi()..videoDevices = [backCamera];
        final container = ProviderContainer(
          overrides: [
            gazerHostApiProvider.overrideWithValue(host),
            nativeEventBridgeProvider.overrideWithValue(host.bridge),
            settingsRepositoryProvider.overrideWithValue(
              FakeSettingsRepository(),
            ),
            licenseProvider.overrideWith(
              (Ref ref) async => licenseWith(uvcOn: true),
            ),
            camera2WaitDurationProvider.overrideWithValue(
              const Duration(seconds: 30),
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(licenseProvider.future);
        await container.read(settingsProvider.future);
        final sub = container.listen(visibleVideoDevicesProvider, (_, _) {});
        addTearDown(sub.close);
        await container.read(visibleVideoDevicesProvider.future);

        host.videoDevices = [backCamera, elgatoLibuvc];
        await host.emitUsbAttached(elgatoLibuvc);
        expect(
          (await container.read(
            sourceSelectionProvider.future,
          )).waitingForCamera2,
          isTrue,
        );

        host.videoDevices = [backCamera];
        await host.emitUsbDetached('usb:uvc:1002');

        final selection = await container.read(sourceSelectionProvider.future);
        expect(selection.waitingForCamera2, isFalse);
        expect(selection.devices.map((d) => d.id), ['camera:back']);
      },
    );

    test(
      'uvcLibuvc attach while uvc-capture flag is off keeps UVC hidden and starts no wait',
      () async {
        final host = FakeGazerHostApi()..videoDevices = [backCamera];
        final container = ProviderContainer(
          overrides: [
            gazerHostApiProvider.overrideWithValue(host),
            nativeEventBridgeProvider.overrideWithValue(host.bridge),
            settingsRepositoryProvider.overrideWithValue(
              FakeSettingsRepository(),
            ),
            licenseProvider.overrideWith(
              (Ref ref) async => licenseWith(uvcOn: false),
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(licenseProvider.future);
        await container.read(settingsProvider.future);
        final sub = container.listen(visibleVideoDevicesProvider, (_, _) {});
        addTearDown(sub.close);
        await container.read(visibleVideoDevicesProvider.future);

        host.videoDevices = [backCamera, elgatoLibuvc];
        await host.emitUsbAttached(elgatoLibuvc);

        final selection = await container.read(sourceSelectionProvider.future);
        expect(selection.waitingForCamera2, isFalse);
        expect(selection.devices.map((d) => d.id), ['camera:back']);
      },
    );
  });
}
