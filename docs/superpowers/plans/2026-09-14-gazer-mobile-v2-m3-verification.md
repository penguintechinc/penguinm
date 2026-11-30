# Gazer Mobile 2.0 M3 — Verification Results

**Date:** 2026-11-29 | **Base HEAD:** `b491cb5afc11c4a9375997a122acacc43e23c094` (uncommitted M2+M3 working tree) | **Branch:** `feature/gazer-m2` | **CI run:** pending push (local verification run before commit/push)

Verification run against the combined M2+M3 working tree (`apps/gazer/` in `penguinm` — native `libusb` + `libuvc` + `libjpeg-turbo` + `libyuv` JNI pipeline, Kotlin `LibuvcVideoSource` / `UvcNative` / `UsbDeviceOpener` / hot-plug integration, Dart `SourceSelector` 3 s Camera2→`libuvc` fallback + `forceLibuvc` developer override + UI/l10n/README). Every host C++, 3-ABI ELF/JNI, Kotlin, Dart, instrumented Android, coverage, lint, pin, logging, security, and APK build gate is green. The same two pre-existing / environment-scoped exceptions from M2 remain unchanged and are recorded transparently rather than masked: (1) `osv-scanner` flags 1 pre-existing advisory on `com.google.guava:guava@32.0.0-android` in the unmodified `apps/gazer/android/app/gradle.lockfile`, and (2) the unmodified M1 Dart integration test (`integration_test/go_live_unreachable_test.dart`) remains blocked on the host Android 17 (`Pixel_10a(AVD) - 17`) GFXSTREAM emulator and requires CI's API 34 swiftshader emulator. Physical-device UVC capture-card checks (Pixel 8/9/Tablet + Galaxy S24/Tab S9) cannot be performed in an automated emulator environment and are recorded as **deferred**, not fabricated.

## Gate results

Harmonized `penguinm` commands (app root `apps/gazer/`, host toolchain Flutter `3.44.8` / Dart `3.12.2`, JDK `JAVA_HOME=/snap/android-studio/254/jbr` OpenJDK `25.0.4.1`, Android NDK `28.2.13676358`, SDK CMake `3.22.1`, host GCC `13.3.0`):

| Gate | Result |
|---|---|
| Host C++ native tests + coverage (`bash apps/gazer/scripts/test_cpp_native.sh`) | **PASS** — **19/19** googletest cases passed (0 failures/errors/disabled: 12 `UvcFormatNegotiatorTest` + 7 `UvcFrameDecoderTest`); gcov line coverage **97.52%** (197/202 lines, threshold 90% met: `uvc_format_negotiator.cpp` **97.62%** [123/126], `uvc_frame_decoder.cpp` **97.37%** [74/76]) |
| 3-ABI APK packaging, 16KB ELF alignment & JNI symbol visibility (`llvm-readelf -l`, `llvm-nm -D` on `.so` extracted from `app-debug.apk`) | **PASS** — `arm64-v8a`, `armeabi-v7a`, and `x86_64` all bundle `libgazer_uvc.so` + `libc++_shared.so`; all 3 ABIs have **3/3 `LOAD` segments `Align 0x4000`** (16KB page aligned) and **4/4 exact JNI exports** (`nativeOpen`, `nativeStartStreaming`, `nativeStopStreaming`, `nativeClose`) with 0 leaked internal symbols |
| Dart lint & format (`flutter analyze --fatal-infos`, `dart format --output=none --set-exit-if-changed lib/ test/`) | **PASS** — `flutter analyze --fatal-infos`: 0 issues; `dart format`: **109 files, 0 changed** |
| Android lint (`./gradlew :app:ktlintCheck :app:lint --rerun-tasks`) | **PASS** — `:app:ktlintCheck`: 0 issues; `:app:lint`: **0 errors** (22 warnings, 0 new in `src/main/kotlin/`) |
| Dart tests + coverage (`flutter test --coverage` + `scripts/coverage_gate.sh 90 coverage/lcov.info lcov lib`) | **PASS** — **397/397** Dart tests passed (+37 over M2's 360; +70 over M1's 327; includes 4/4 `status_panel_golden_test.dart`); lcov **94.44%** (2003/2121 lines), **47 of 48** hand-written `lib/` files covered, **1 allowlisted** (`lib/config/constants.dart`, R43), 3 generated files excluded — threshold 90% met |
| Telemetry emission (`test/telemetry/otlp_sink_test.dart`) | **PASS** — `telemetry sink received: logs=1 metrics=2 histograms=1 spans=2` (all four counts ≥1); `gazer.uvc.attach` counter and `videoSource` state-change attributes verified across `uvcCamera2` and `uvcLibuvc` |
| Kotlin unit tests + JaCoCo (`./gradlew :app:testDebugUnitTest :app:jacocoTestReport --rerun-tasks` + `scripts/coverage_gate.sh 90 ... jacoco`) | **PASS** — **255/255** JUnit 5 tests across **28** test suites (+34 over M2's 221; +113 over M1's 142; 0 failures/errors/skipped); JaCoCo **98.23%** LINE (1107/1127), **92.49%** INSTRUCTION (6171/6672), **86.60%** BRANCH (407/470) — threshold 90% met (`:app:jacocoTestReport` executed fresh, 530/530 Gradle tasks) |
| Android instrumented tests (`./gradlew :app:connectedDebugAndroidTest --rerun-tasks` on `emulator-5554`) | **PASS** — **8/8** tests passed on `Pixel_10a(AVD) - 17` (0 failures/errors/skipped): **2** new `LibuvcInstrumentedTest` cases (real `libgazer_uvc.so` JNI load, invalid fd → `UVC_OPEN_FAILED`, idempotent handle=0 stop/close) + **5** `UsbHotplugInstrumentedTest` cases + **1** `StreamServiceTest` |
| Debug APK build (`flutter build apk --debug`) | **PASS** — `apps/gazer/build/app/outputs/flutter-apk/app-debug.apk` built cleanly (**224,336,033 bytes / 214 MB**, universal 3-ABI debug APK) |
| Native supply chain, pins, logging & banned-word checks (`check-pins.sh`, `check-logging.sh`, `grep`) | **PASS** — zero PRC-origin native libraries (0 matches for `UVCAndroid`/`AndroidUSBCamera`/`herohan`/`shiyinghan`/`saki4510t`/`extra-sources`); all C++ FetchContent deps pinned to immutable tag/commit + SHA256; `check-pins.sh`: **20 pubspecs, 5 workflows** clean; `check-logging.sh`: **258 files**, 0 hand-rolled logging calls; Kotlin `src/main/kotlin/`: 0 `println`/`print`; banned-word (`\bre[[:space:]_-]*stream`): **0 matches** across all Dart, Kotlin, C/C++, CMake, XML, scripts, and `README.md`; zero diff in `pubspec.yaml`, `pubspec.lock`, `libs.versions.toml`, `gradle.lockfile`, or `pigeons/` |
| Security scans (`gitleaks`, `semgrep@1.177.0`, `osv-scanner`) | **PARTIAL (1 pre-existing Gradle advisory)** — `gitleaks --no-git` across `apps/gazer/{lib,test,android/app/src,scripts,README.md}` (~1,238 KB): **0 leaks**; `semgrep@1.177.0` (`p/security-audit`, `p/kotlin`, `p/secrets`): **0 findings** across **119 files** (99 tracked / 133 rules + 20 untracked new M3 files / 56 rules); `osv-scanner` (lockfiles unmodified from M2): `pubspec.lock` **151 packages, 0 vulnerabilities**; `apps/gazer/android/app/gradle.lockfile` **168 packages, 1 pre-existing advisory** (`GHSA-xxph-c9ww-hj94`, CVSS 8.2, `com.google.guava:guava@32.0.0-android`) |
| Dart integration test (`integration_test/go_live_unreachable_test.dart`) | **ENV-BLOCKED (carried from M2; unmodified by M3)** — host Android 17 GFXSTREAM emulator renderer/timing issue documented in `2026-09-14-gazer-mobile-v2-m2-verification.md`; verify on CI API 34 swiftshader emulator |
| CI (`ci.yml` / `e2e-android.yml` / `security.yml`) | **PENDING PUSH** — branch `feature/gazer-m2` is uncommitted/unpushed pending explicit commit/push approval |
| Manual UVC device checklist (M2/M3 — 11 items) | **DEFERRED** — see below, not fabricated |

## Per-gate detail notes

### Native C++ 3-ABI packaging, 16KB ELF alignment & JNI symbols

Verified directly on `.so` binaries extracted from `apps/gazer/build/app/outputs/flutter-apk/app-debug.apk` using NDK `28.2.13676358` `llvm-readelf -l` and `llvm-nm -D --defined-only`:

| ABI | `libgazer_uvc.so` | `libc++_shared.so` | ELF `LOAD` alignment | Exported JNI symbols |
|---|---|---|---|---|
| `arm64-v8a` | 1,792,048 B | 1,253,544 B | 3/3 `Align 0x4000` (16KB) | 4/4 exact (`nativeOpen`, `nativeStartStreaming`, `nativeStopStreaming`, `nativeClose`) |
| `armeabi-v7a` | 1,058,576 B | 850,380 B | 3/3 `Align 0x4000` (16KB) | 4/4 exact (`nativeOpen`, `nativeStartStreaming`, `nativeStopStreaming`, `nativeClose`) |
| `x86_64` | 1,972,560 B | 1,229,808 B | 3/3 `Align 0x4000` (16KB) | 4/4 exact (`nativeOpen`, `nativeStartStreaming`, `nativeStopStreaming`, `nativeClose`) |

Linker flags confirmed in `apps/gazer/android/app/src/main/cpp/CMakeLists.txt`: `-Wl,-z,max-page-size=16384 -Wl,--exclude-libs,ALL` with `-fvisibility=hidden` so only the 4 `JNIEXPORT` symbols on `io.waddlebot.gazer.pipeline.sources.JniUvcNativeBridge` are visible.

### Native C++ supply-chain pins (zero PRC-origin libraries)

| Dependency | Pin / Source | Verification / Config |
|---|---|---|
| `libusb` | `v1.0.30` (upstream tarball) | `SHA256=fea36f34f9156400209595e300840767ab1a385ede1dc7ee893015aea9c6dbaf`; `LIBUSB_OPTION_NO_DEVICE_DISCOVERY` |
| `libuvc` | `d2b41e451b13206c108a38c5966b78fb718528f9` (`libuvc/libuvc`) | `SHA256=5dc168c93a6cd52534816353afdcb47df60512d6aeea49bdeb4ec0f48141abc7`; `LIBUVC_HAS_JPEG OFF` |
| `libjpeg-turbo` | `3.2.1` (upstream tarball) | `SHA256=c27ad72a68da51177929aa969ae773a2da5ac2af9ce946079314fdac8cece7f`; ARM NEON ON, x86 SIMD OFF |
| `libyuv` | `a149f27525784c9f820a2ff0a536a72cec24e73c` (Chromium mirror) | `LIBYUV_DISABLE_JPEG ON` |
| `googletest` | `v1.17.0` (host unit tests only) | Never linked or packaged into Android APKs |

### M3 per-file coverage breakdown

**Host C++ (gcov, overall 97.52% — 197/202 lines across 2 host-testable native units):**

| File | Coverage | Lines |
|---|---|---|
| `apps/gazer/android/app/src/main/cpp/uvc_format_negotiator.cpp` | 97.62% | 123/126 |
| `apps/gazer/android/app/src/main/cpp/uvc_frame_decoder.cpp` | 97.37% | 74/76 |

**Kotlin (JaCoCo LINE counter, overall 98.23% — 1107/1127 lines; R29 narrow exclusions: `MainActivity`, `RootEncoderEngine`, `StreamService`, `UsbAudioSource`, `JniUvcNativeBridge`):**

| File | Coverage | Lines |
|---|---|---|
| `UvcNative.kt` | 100.0% | 55/55 |
| `UsbDeviceOpener.kt` | 100.0% | 17/17 |
| `LibuvcVideoSource.kt` | 100.0% | 123/123 |
| `VideoSourceFactory.kt` | 100.0% | 117/117 |
| `UsbCaptureDeviceNames.kt` | 100.0% | 24/24 |
| `Camera2FormatNegotiator.kt` | 100.0% | 15/15 |
| `PigeonHostApiImpl.kt` | 100.0% | 93/93 |
| `StreamServicePolicies.kt` | 98.9% | 94/95 |
| `UsbHotplugController.kt` | 98.3% | 59/60 |
| `UsbPermissionCoordinator.kt` | 97.3% | 36/37 |
| `GazerPipeline.kt` | 97.1% | 270/278 |
| `GazerFlutterBindings.kt` | 96.9% | 63/65 |
| `AudioSourceFactory.kt` | 96.5% | 55/57 |
| `StatsSampler.kt` | 95.2% | 59/62 |

**Dart (LCOV, non-generated, overall 94.44% — 2003/2121 lines across 47 covered files + 1 R43 allowlisted):**

| File | Coverage | Lines (LH/LF) |
|---|---|---|
| `lib/providers/devices_provider.dart` | 100.0% | 77/77 |
| `lib/services/audio_source_selector.dart` | 100.0% | 9/9 |
| `lib/services/pipeline_controller.dart` | 99.1% | 224/226 |
| `lib/screens/settings_screen.dart` | 98.8% | 241/244 |
| `lib/services/source_selector.dart` | 97.8% | 45/46 |
| `lib/screens/status_panel.dart` | 97.2% | 207/213 |
| `lib/screens/home_screen.dart` | 96.8% | 122/126 |
| `lib/providers/pipeline_provider.dart` | 95.7% | 22/23 |

### Android instrumented tests (`:app:connectedDebugAndroidTest` on `emulator-5554`)

All **8/8** tests passed on `Pixel_10a(AVD) - 17`:

1. `LibuvcInstrumentedTest#nativeLibraryLoadsAndInvalidFdReturnsUvcOpenFailed` (0.017 s)
2. `LibuvcInstrumentedTest#nativeStopStreamingAndCloseWithZeroHandleAreIdempotent` (0.001 s)
3. `StreamServiceTest#startPostsTheForegroundNotificationAndActionStopRemovesItAndStopsTheService` (0.202 s)
4. `UsbHotplugInstrumentedTest#usbHotplugControllerStartsAndStopsAgainstRealContext` (0.001 s)
5. `UsbHotplugInstrumentedTest#videoSourceFactoryListNeverIncludesUvcDeviceOnEmulator` (0.001 s)
6. `UsbHotplugInstrumentedTest#noUsbCaptureDeviceMatchedOnEmulator` (0.001 s)
7. `UsbHotplugInstrumentedTest#emulatorCameraManagerReportsNoExternalCamera` (0.0 s)
8. `UsbHotplugInstrumentedTest#buildUsbPermissionPendingIntentSucceedsOnRealContext` (0.0 s)

## Manual device checklist (M2/M3) — DEFERRED

Copied verbatim from `apps/gazer/README.md` (`Manual device checklist (M2/M3 — cannot be automated)`). No CI/local emulator can attach a real USB device, so every item below remains **DEFERRED, not fabricated**:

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

## Known deferred items

| Item | Status |
|---|---|
| Manual UVC capture-card device checklist (11 items above — Pixel + Galaxy S24/Tab S9 + `Force libuvc`) | Deferred — requires physical hardware + real UVC capture card |
| Manual M1 physical-device phone-camera RTMP stream/reconnect test | Deferred (carried from M1; unaffected by M2/M3) |
| CI workflow run (`ci.yml` / `e2e-android.yml` / `security.yml`) | Pending commit & push of `feature/gazer-m2` |
| `integration_test/go_live_unreachable_test.dart` full pass | Blocked on host API 37 GFXSTREAM emulator; verify on CI API 34 swiftshader emulator |
| Pre-existing `com.google.guava:guava@32.0.0-android` advisory (`GHSA-xxph-c9ww-hj94`) | Pre-existing in unmodified `apps/gazer/android/app/gradle.lockfile`; track in M4 / dependency-pin chore |
| Release pipeline / signing / CMake in Docker / CI wiring / screenshots | M4 scope |
| `rtmps://` targets (R40 TLS hostname verification gap in RootEncoder 2.8.1) | Deferred from M1; unchanged in M2/M3 |
| iOS client | Later project phase |

## Merge gate

All M3 host C++ (`19/19`, `97.52%`), 3-ABI 16KB ELF & JNI symbol, Kotlin (`255/255`, `98.23%`), Dart (`397/397`, `94.44%`), lint, ktlint, telemetry, pin, logging, banned-word, gitleaks, semgrep, debug APK (`214 MB`), and Android instrumented (`8/8`) gates are green locally. Before merging `feature/gazer-m2` into `release/v0.1.X`: (1) commit/push and confirm CI (including the API 34 emulator run for `go_live_unreachable_test.dart`) is green, (2) address or explicitly track the pre-existing Guava `GHSA-xxph-c9ww-hj94` advisory if CI's security gate blocks on `gradle.lockfile`, and (3) complete the deferred manual physical-device UVC checklist above.
