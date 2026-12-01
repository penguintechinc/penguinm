# Gazer (apps/gazer/)

Live-streaming client for Android phones and tablets. Streams the device's
back or front camera — or an attached USB Video Class (UVC) capture card via
Camera2's `LENS_FACING_EXTERNAL` path (M2) or the `libuvc` JNI fallback (M3)
— to an RTMP endpoint (H.264 + AAC, adaptive bitrate, automatic reconnect).
Standalone by default — no login is required; supply any RTMP URL/key/auth
manually, or optionally sign in to Waddles (gated behind
`waddlebot.gazer.waddles-login`) to pull your community streaming endpoints
prefiltered by protocol. **`rtmps://` targets are rejected in M1–M3** — the encoder library validates
the server's certificate chain but cannot verify its TLS hostname, so an
`rtmps://` publish would accept any chain-valid certificate for any name;
use `rtmp://`, with RTMPS planned for a later milestone.
Scope note: USB capture cards are supported on Pixel 6+/Pixel Tablet via
Camera2-external and on Galaxy phones/tablets and other USB-host Android 10+
devices via the 16KB-page-aligned `libuvc` JNI fallback (see
`docs/superpowers/specs/2026-09-07-gazer-mobile-v2-design.md`), and **no
on-screen camera preview ships in v1** — the stream is verified from the RTMP
target and the app's own StatusPanel, not a live viewfinder.

## What works offline vs. online

| Capability | Offline | Online |
|---|---|---|
| Edit target/quality/audio settings | Yes | Yes |
| View cached license/flag status | Yes (last-fetched shown) | Yes |
| First-ever flag fetch (fresh install) | No — Go Live stays disabled until one succeeds | Yes |
| Go Live / stream to an RTMP endpoint | No (network required) | Yes |
| Sign in to Waddles / fetch destinations | No (network required) | Yes |
| Update-available check | No (silently skipped) | Yes |
| View last stream stats from this session | Yes | Yes |

A fresh install needs exactly one successful license/flag fetch before Go
Live is enabled — after that, a 7-day offline grace period keeps cached
flags usable without a network round trip.

## Permissions

| Permission | Why |
|---|---|
| `CAMERA` | Capture the phone camera for streaming |
| `RECORD_AUDIO` | Capture the phone microphone for streaming |
| `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_CAMERA`, `FOREGROUND_SERVICE_MICROPHONE` | Keep the stream alive with the screen off, per Android's foreground-service rules |
| `INTERNET` | Publish to the RTMP endpoint |
| `POST_NOTIFICATIONS` (Android 13+) | Show the persistent "streaming — Stop" notification |
| `android.hardware.usb.host` feature (`required="false"`) | USB capture-card support (M2/M3); devices with no USB host controller run every other feature unaffected |
| USB device permission (per-device, requested at runtime via `UsbManager`, no manifest entry) | Shown once per attached capture card before Go Live is allowed on it (both Camera2-external and `libuvc` backends) |

## Telemetry

OpenTelemetry logs, metrics, and traces are emitted to an env-configurable
OTLP endpoint — never a hardcoded vendor URL or SDK. Resolution order,
independently per field: a non-empty Settings screen "Telemetry endpoint"
value wins; otherwise the build-time `--dart-define=OTEL_EXPORTER_OTLP_ENDPOINT`
(and `OTEL_EXPORTER_OTLP_HEADERS`, `OTEL_SERVICE_NAME`) is used; otherwise
the field is empty and export is disabled — every signal still records to
an in-memory ring buffer, it just never leaves the device. A dead/unreachable
collector never breaks the app: buffered records are retained/dropped per
the ring buffer's own policy, never surfaced as a crash. Debug logs
(verbose diagnostic detail) are off by default and toggled on the Settings
screen's developer section — never on by default in a release build.

## USB capture cards (M2/M3)

Gazer can stream from a USB Video Class (UVC) capture card in addition to
the phone/tablet's own camera, using two Android backends:

- **Camera2 external (`LENS_FACING_EXTERNAL`, M2):** primary path on Pixel 6
  and later, Pixel Tablet, and other OEM hardware exposing an external-camera
  HAL (`camera:uvc:<cameraId>`).
- **`libuvc` JNI fallback (M3):** unrooted Android USB path
  (`usb:uvc:<usbDeviceId>`) for devices without an external-camera HAL (e.g.
  Galaxy S24, Galaxy Tab S9). Wraps `UsbDeviceConnection.getFileDescriptor()`
  via `libusb` (`NO_DEVICE_DISCOVERY`) + `libuvc` (`DISABLE_JPEG=ON`),
  negotiates MJPEG (preferred, decoded via `libjpeg-turbo`) with YUY2
  fallback (decoded via `libyuv`) onto an `ANativeWindow`/`SurfaceTexture`,
  and ships 16KB-page-aligned (`-Wl,-z,max-page-size=16384`) for `arm64-v8a`,
  `armeabi-v7a`, and `x86_64`.

**Automatic backend selection & `Force libuvc`:** when a capture card is
attached, `SourceSelector` waits up to 3 seconds for a Camera2 external
device to appear; if one appears, Camera2 is selected, otherwise Gazer
automatically falls back to `libuvc`. Matching `(vendorId, productId)`
entries are deduplicated so the source picker never lists the same card
twice. To skip the 3-second Camera2 wait and select `libuvc` directly (for
testing or working around an OEM external-camera HAL quirk), long-press the
version footer in **Settings** to reveal the **Developer** section and enable
**Force libuvc**.

**Behind a feature flag:** the entire capture-card path (both Camera2-external
and `libuvc`) is gated by `waddlebot.gazer.uvc-capture` — with the flag off,
no capture card ever appears in the source picker, even if one is attached.

**Permission prompt:** the first time you select an attached capture card
and tap Go Live, Android shows its standard "Allow Gazer to access this USB
device?" dialog. Unlike the camera/microphone permission prompt, this one
has no "don't ask again" — declining it simply re-prompts the next time you
try. If it's declined, Go Live does not start and a retry option is shown.

**Audio follows video by default:** with the audio source set to
"Automatic" (the default), selecting a capture card (Camera2 or `libuvc`)
exposing USB Audio Class input switches audio to that USB input
automatically; selecting the phone/tablet's own camera switches audio back
to the phone microphone. Override this from Settings → Audio (Phone
Microphone / USB Audio / Silence) — e.g. pick **Phone Microphone** to send
your device microphone alongside UVC video + PiP camera; an explicit
"USB Audio" choice falls back to the phone microphone if no USB audio device
is currently attached, rather than failing Go Live outright.

**Optional Camera Overlay (PiP) over UVC:** when a built-in phone/tablet
camera is selected as the main source, it streams **full screen**. When a UVC
capture card is selected as the main source, a **Camera Overlay (PiP)** selector
lets you choose **Off**, **Front camera**, or **Back camera** (never both)
to composite a bottom-left camera picture-in-picture overlay on top of the UVC
feed.

**Hot-plug:** attaching or detaching a capture card while Gazer is running
updates the source picker and StatusPanel automatically. Detaching the
card that is actively streaming stops the stream with a `usbDetached`
error (StatusPanel + the home screen's error banner both show it);
reconnect the card and tap Go Live again.

**Orientation & StatusPanel reporting:** capture cards are always treated as
landscape 16:9 — there is no "portrait capture card" concept, unlike the
phone/tablet's own camera which follows the device's physical orientation at
Go Live. While connected or streaming, StatusPanel's **UVC Capture** row
reports the active backend (`Camera2` or `libuvc`) along with the negotiated
format and geometry (e.g. `Streaming USB capture card (libuvc, MJPEG 1920x1080@30)`).

### USB 2.0 & USB 3.0 Capture Card Support

- **USB 2.0 (High-Speed) & USB 3.0 (SuperSpeed):** both USB 2.0 and USB 3.0
  UVC-compliant capture cards are supported on both the Camera2 External and
  `libuvc` backends. The `libuvc` bridge tunes `LIBUVC_NUM_TRANSFER_BUFS=16`
  so SuperSpeed isochronous/bulk transfers stay safely within Android's
  16 MB kernel `usbfs_memory_mb` cap.
- **Supported pixel formats:** **MJPEG** (preferred, hardware/TurboJPEG
  decode) and **YUY2** (uncompressed fallback via `libyuv`).
- **Unsupported cards & modes:**
  - Proprietary non-UVC capture cards that do not advertise USB Video Class
    (class `14` / `USB_CLASS_VIDEO`) cannot be enumerated.
  - Capture modes that expose **NV12-only**, **10-bit HDR (P010)**, or
    **H.264-over-UVC** without an MJPEG or YUY2 descriptor fail format
    negotiation cleanly with `uvcNoUsableFormat`.
- **Cable bandwidth & power draw:**
  - Plugging a USB 3.0 card through a USB 2.0 cable steps the link down to
    High-Speed (480 Mbps), where uncompressed YUY2 at 1080p60 exceeds USB 2.0
    bandwidth; use a certified USB 3.0/SuperSpeed data cable or select a lower
    resolution/fps (or MJPEG mode) in Settings.
  - High-draw USB 3.0 capture cards can brown out phone USB-C OTG ports
    (causing `uvcOpenFailed` or spontaneous `usbDetached` events); connect
    them through a **powered USB-C hub** with a short USB 3.0 cable.

## Optional Login to Waddles

Gazer works completely standalone with manually entered RTMP target settings.
When the `waddlebot.gazer.waddles-login` PostHog feature flag is enabled, an
optional **Login to Waddles** / **Waddles Destinations** flow becomes available
on the Home screen and at the top of **Settings → Stream Target**:

- **Server presets & TLS:** defaults to `https://waddles.app` with quick
  presets for Beta (`https://waddles.penguintech.cloud`) and Alpha
  (`https://waddles-alpha.penguintech.cloud:8443`). Bare hostnames without a
  scheme default to `https://` automatically; server URLs must use `https://`
  (explicit loopback `http://10.0.2.2`, `http://127.0.0.1`, or
  `http://localhost` is allowed for local development only).
- **Protocol prefiltering:** pulls your Waddles community streaming endpoints
  (RTMP/RTMPS broadcast ingest + WHIP/WHEP voice/call room endpoints) and
  prefilters by supported publish protocol (**RTMP**) by default
  (`Supported (RTMP)`, `RTMP`, `RTMPS`, `WHIP`, `WHEP`, `SRT`, `All`).
  Supported `RTMP` endpoints offer one-tap selection; `RTMPS` ("TLS check
  pending" per R40), `WHIP`/`SRT` ("Not yet supported"), and `WHEP`
  ("Playback only") remain clearly labelled and disabled.
- **Gateway & key management:** admins/owners can provision a missing
  community streaming gateway (**+ Create Gateway**), mint a missing stream
  key (**Create Key**), or rotate an existing key (**Rotate Key**, gated
  behind an explicit destructive confirmation dialog) without leaving Gazer.
- **Streaming bridges:** community owners/admins on licensed Waddles
  communities can view, create (**Add Bridge** — Twitch, YouTube, Facebook,
  Kick, or Custom RTMP/RTMPS with `720p`–`4K` max resolution and `force_cut`),
  toggle `force_cut`, and remove outbound forwarding bridges (`DELETE` gated
  behind confirmation). Outbound stream keys are never logged or stored
  locally, and bridge URLs are redacted to `scheme://host[:port]`.
- **Security & PII hygiene:** Waddles auth tokens and server URLs are stored
  only in `FlutterSecureStorage` (never `SharedPreferences`), password inputs
  are masked by default with a reveal toggle, and email/password/JWT/stream
  keys are never written to `GazerLog` or OpenTelemetry attributes.

## Live Output Preview

When the `waddlebot.gazer.preview` PostHog feature flag is enabled (OFF by
default), HomeScreen displays a dedicated **Output Preview** card (*"Exact
feed sent to destination"*) with **Show/Hide** and **Expand** controls:

- **Additive second render surface:** never opens a competing camera while
  idle and never uses `PlatformView`/`AndroidView`. While a stream session is
  active, Gazer attaches a Flutter `Texture` (`SurfaceTextureEntry`) directly
  to the active `StreamService` GL encoder output via Pigeon
  (`attachPreview`/`detachPreview`).
- **Stream-safe by design:** preview attach/detach is defensive and isolated
  — toggling preview off, expanding/closing it, or encountering an attach
  failure (*"Preview unavailable — your stream is unaffected."*) never stops
  or interrupts the live RTMP stream.

## Build / test / run

Gazer is a `penguinm` pub-workspace member (`apps/gazer/`). Workspace-wide
gates run from the repository root (`Makefile`):

```bash
make setup                  # Verify Flutter 3.44.8, dart pub get, melos bootstrap, install hooks
make docker-build           # Build the penguinm/flutter-android:local toolchain image
make lint                   # dart format --set-exit-if-changed . + melos exec flutter analyze --fatal-infos
make test                   # flutter test --coverage across every workspace package
make coverage               # make test + tooling/scripts/coverage-gate.sh (>=90% per package)
make test-security          # gitleaks + trivy + osv-scanner + semgrep + zizmor + hadolint
make smoke-test             # bootstrap + analyze + reference tests + telemetry-validate + check-pins + check-logging
make test-integration       # integration_test/ across packages (requires a running Android emulator)
make clean                  # Clean build artifacts and coverage output across the workspace
make pre-commit             # Full gate: lint -> test-security -> smoke-test -> test -> coverage -> check-pins
make version APP=gazer      # Apply apps/gazer/VERSION (+ epoch build) to apps/gazer/pubspec.yaml
```

Gazer-scoped Dart, localization, Pigeon, C++, and Android/Kotlin commands:

```bash
# Dart analyze, format check, and tests (from apps/gazer/)
cd apps/gazer && flutter analyze --fatal-infos
cd apps/gazer && dart format --set-exit-if-changed lib/ test/
cd apps/gazer && flutter test --coverage

# Regenerate l10n after editing lib/l10n/app_en.arb (providers/models are hand-written; no build_runner)
cd apps/gazer && flutter gen-l10n

# Regenerate Pigeon Dart/Kotlin bridge sources after editing pigeons/pipeline.dart
cd apps/gazer && dart run pigeon --input pigeons/pipeline.dart

# Host C++ native unit tests + >=90% llvm-cov gate (uvc_format_negotiator + uvc_frame_decoder)
apps/gazer/scripts/test_cpp_native.sh

# Android/Kotlin unit tests, JaCoCo (>=90%), ktlint, and Android Lint (from apps/gazer/android/)
cd apps/gazer/android && ./gradlew :app:testDebugUnitTest :app:jacocoTestReport :app:ktlintCheck :app:lint
```

To build and install a debug-signed APK for manual testing on an
already-running emulator/device:

```bash
cd apps/gazer && flutter build apk --debug
adb install -r apps/gazer/build/app/outputs/flutter-apk/app-debug.apk
```

## Device matrix

"Camera path" below is the capture source used for the stream, not an
on-screen preview — no live viewfinder ships in v1 on any device (see the
scope note above); status is surfaced via the StatusPanel instead.

| Device | Camera path | UVC capture card | Orientation | Status |
|---|---|---|---|---|
| Pixel 8 | Back/front Camera2 | Camera2-external (`LENS_FACING_EXTERNAL`); `libuvc` via **Force libuvc** | Portrait + landscape (card always landscape) | Supported |
| Pixel 9 | Back/front Camera2 | Camera2-external (`LENS_FACING_EXTERNAL`); `libuvc` via **Force libuvc** | Portrait + landscape (card always landscape) | Supported |
| Pixel Tablet | Back/front Camera2 | Camera2-external (`LENS_FACING_EXTERNAL`); `libuvc` via **Force libuvc** | Landscape primary (card always landscape) | Supported, two-pane layout (>=600dp) |
| Galaxy S24 | Back/front Camera2 | `libuvc` JNI fallback (MJPEG / YUY2, 16KB-page aligned) | Portrait + landscape (card always landscape) | Supported |
| Galaxy Tab S9 | Back/front Camera2 | `libuvc` JNI fallback (MJPEG / YUY2, 16KB-page aligned) | Portrait + landscape (card always landscape) | Supported, two-pane layout (>=600dp) |

See "Manual device checklist" below for the capture-card verification steps
that cannot be automated (no CI emulator can attach a real USB device).

## Release signing & updates

Gazer (`applicationId = io.waddlebot.gazer`, non-flavored Android release
build) is listed in `.github/workflows/release-android.yml`'s per-app
release allowlist (`gazer/vX.Y.Z` tag format in
`https://github.com/penguintechinc/penguinm/releases`; see `CHANGELOG.md`
and `docs/RELEASE.md`). The in-app update checker polls
`penguintechinc/penguinm` GitHub Releases for `gazer/vX.Y.Z` tags and
surfaces available updates in `StatusPanel`.

Release signing in `apps/gazer/android/app/build.gradle.kts` accepts either
CI environment variables (`PENGUIN_ANDROID_KEYSTORE_PATH`,
`PENGUIN_ANDROID_KEYSTORE_PASSWORD`, `PENGUIN_ANDROID_KEY_ALIAS`,
`PENGUIN_ANDROID_KEY_PASSWORD`) or a local uncommitted
`apps/gazer/android/key.properties` file, failing closed whenever
`GAZER_REQUIRE_SIGNING=1` or partial signing env vars are set. Without
signing credentials on a local non-required build, release builds fall back
to the debug key with an explicit warning.

## Native modules

Gazer uses native Kotlin and C++ modules solely for hardware and Android OS
capabilities unavailable in the Flutter/Dart ecosystem (full justification
and approved exceptions in `docs/APP_STANDARDS.md`):

- **Kotlin**: RootEncoder 2.8.1 (`library` module only; `:extra-sources`
  permanently forbidden) for MediaCodec H.264/AAC encoding and RTMP publish,
  Camera2 `LENS_FACING_EXTERNAL` capture, `StreamService` foreground service
  and wake lock, `AudioRecord` USB Audio Class routing, and `UsbManager`
  permission/hot-plug bridging.
- **C++ / JNI (`libgazer_uvc.so`)**: unrooted `libusb` 1.0.30 + `libuvc` +
  `libjpeg-turbo` 3.2.1 + `libyuv` fallback for devices without an
  external-camera HAL, zero PRC-origin dependencies, 16KB-page aligned across
  `arm64-v8a`, `armeabi-v7a`, and `x86_64`, and protected by
  `apps/gazer/android/app/proguard-rules.pro`.

Dart retains all business logic (`SourceSelector`, `AudioSourceSelector`,
`ReconnectPolicy`, settings validation, flag gating, stats aggregation);
native code is bridge-only and covered by host `googletest` (≥90% C++ line
coverage), JUnit 5 + JaCoCo (≥90% Kotlin line coverage), and Android
instrumented tests.

## Troubleshooting

| Error code | Meaning | What to check |
|---|---|---|
| `rtmpConnectFailed` | Couldn't reach the RTMP host (timeout, refused, DNS) | URL/host/port, network reachability, firewall |
| `rtmpAuthFailed` | Server rejected the username/password | Credentials in Settings; confirm the endpoint requires the auth you configured |
| `cameraInUse` | Another app holds the camera | Close the other app, retry Go Live |
| `usbPermissionDenied` | USB permission prompt was declined | Reconnect the capture card and tap Go Live again; grant the prompt this time |
| `uvcOpenFailed` | The capture card could not be opened (`UsbDeviceConnection`/Camera2/`libuvc` failure) | Disconnect and reconnect the card, or restart the app |
| `uvcNoUsableFormat` | No usable resolution/fps (MJPEG/YUY2 or Camera2 mode) was found on the card | Try a lower resolution/fps in Settings, or switch to the phone camera |
| `usbDetached` | The capture card was physically removed while streaming | Reconnect the card and tap Go Live again |

## Manual device checklist (M2/M3 — cannot be automated)

No CI emulator can attach a real USB device, so the following require a
physical device and a real UVC capture card (UGREEN MS2109/MS2130, AVerMedia,
or similar):

- [ ] Attach the capture card before launching Gazer — it appears in the
      source picker on cold start.
- [ ] Attach the capture card while Gazer is already running — it appears
      in the picker and StatusPanel within a few seconds, with no restart.
- [ ] Select the capture card, tap Go Live — the USB permission dialog
      appears; accept it, confirm the stream reaches the RTMP target.
- [ ] Repeat, but decline the permission dialog — confirm Go Live does not
      start and a retry option is shown; tapping it re-shows the dialog.
- [ ] While streaming from the capture card, set audio to "Automatic" with
      a USB Audio Class-capable card attached — confirm the RTMP target
      receives audio from the card, not the phone mic.
- [ ] While streaming from the capture card, detach it — confirm the
      stream stops with a `usbDetached` error shown in the home screen's
      error banner and StatusPanel, and no crash.
- [ ] With `waddlebot.gazer.uvc-capture` off (license server override or a
      test tenant), confirm the capture card never appears in the picker
      even while attached (neither Camera2 nor `libuvc`).
- [ ] Confirm StatusPanel's UVC row shows the active backend (`Camera2` or
      `libuvc`) and the card's negotiated format/resolution (e.g.
      `MJPEG 1920x1080@30`) once actually streaming, not just once selected.
- [ ] Confirm the capture card's video is landscape-oriented regardless of
      how the phone/tablet itself is held.
- [ ] On Galaxy S24 / Galaxy Tab S9 (no external-camera HAL): attach a
      UGREEN or AVerMedia UVC card — after the 3-second fallback wait, confirm
      the card appears once (no duplicate entry), streams via `libuvc`
      (MJPEG or YUY2), and detaches cleanly mid-stream with `usbDetached`.
- [ ] On Pixel 8/9/Tablet with **Settings → Developer → Force libuvc**
      enabled: confirm the card selects `libuvc` immediately without waiting
      3 seconds and streams with StatusPanel reporting `libuvc`.

## iOS

Deferred to a later, separate project phase (approved exception to
`client-flutter.md` — see the design spec's Rule Exceptions section).
Android-only for now.
