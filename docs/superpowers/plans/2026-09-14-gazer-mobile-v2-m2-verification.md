# Gazer Mobile 2.0 M2 — Verification Results

**Date:** 2026-11-29 | **Base HEAD:** `b491cb5afc11c4a9375997a122acacc43e23c094` (uncommitted M2 working tree) | **Branch:** `feature/gazer-m2` | **CI run:** pending push (local verification run before commit/push)

Verification run against the M2 working tree (`apps/gazer/` in `penguinm`, Tasks 1–16 complete), per Task 17. All Dart and Kotlin unit/widget/instrumented/lint/coverage/pin/logging gates are green. Two pre-existing / environment-scoped exceptions are recorded transparently rather than masked: (1) `osv-scanner` flags 1 pre-existing advisory on `com.google.guava:guava@32.0.0-android` in the unmodified `apps/gazer/android/app/gradle.lockfile`, and (2) the unmodified M1 Dart integration test (`integration_test/go_live_unreachable_test.dart`) exercised the real native pipeline on the host's Android 17 (`Pixel_10a(AVD) - 17`) emulator through repeated `ConnectingState` → `ReconnectingState` cycles, but hit host-emulator renderer/timing issues (detailed below) and requires CI's API 34 swiftshader emulator. UVC capture-card manual device items (Task 16 checklist) could not be performed in this automated agent environment (no physical Pixel hardware or attached UVC capture card) and are recorded as **deferred**, not fabricated.

## Gate results

Harmonized `penguinm` commands (app root `apps/gazer/`, host toolchain Flutter `3.44.8` / Dart `3.12.2`, JDK `JAVA_HOME=/snap/android-studio/254/jbr` OpenJDK `25.0.4.1`):

| Gate | Result |
|---|---|
| Dart lint (`flutter analyze --fatal-infos`, `dart format --output=none --set-exit-if-changed lib/ test/`) | **PASS** — `flutter analyze --fatal-infos`: 0 issues; `dart format`: **107 files, 0 changed** |
| Android lint (`./gradlew :app:ktlintCheck :app:lint --rerun-tasks`) | **PASS** — `:app:ktlintCheck`: 0 issues; `:app:lint`: **0 errors** (22 warnings: 0 new in `src/main/kotlin/`, 2 benign test-stub `UnspecifiedRegisterReceiverFlag` warnings on pre-API-33 MockK assertions) |
| Dart tests + coverage (`flutter test --coverage` + `scripts/coverage_gate.sh 90 coverage/lcov.info lcov lib`) | **PASS** — **360/360** Dart tests passed (+33 over 327 M1 baseline; includes 4/4 `status_panel_golden_test.dart`); lcov **94.23%** (1911/2028 lines), **46 of 47** hand-written `lib/` files covered, **1 allowlisted** (`lib/config/constants.dart`, R43), 3 generated files excluded — threshold 90% met |
| Telemetry emission (`test/telemetry/otlp_sink_test.dart`) | **PASS** — `telemetry sink received: logs=1 metrics=2 histograms=1 spans=2` (all four counts ≥1); M2 `gazer.uvc.attach` counter and `videoSource` state-change attribute verified in `devices_provider_test.dart` / `pipeline_controller_test.dart` |
| Kotlin unit tests + JaCoCo (`./gradlew :app:testDebugUnitTest :app:jacocoTestReport --rerun-tasks` + `scripts/coverage_gate.sh 90 ... jacoco`) | **PASS** — **221/221** JUnit 5 tests across **26** test suites (+79 over 142 M1 baseline; 0 failures/errors/skips); JaCoCo **97.73%** LINE (817/836), **92.73%** INSTRUCTION (4591/4951), **84.10%** BRANCH (291/346) — threshold 90% met (`:app:jacocoTestReport` executed fresh, not skipped) |
| Coverage-gate self-test (`apps/gazer/scripts/coverage_gate_selftest.sh`) | **PASS** — all **6** synthetic fixtures (`a`, `b`, `c1`, `c2`, `d1`, `d2`) passed, exit 0 |
| Pins, logging & banned-word checks (`tooling/scripts/check-pins.sh`, `tooling/scripts/check-logging.sh`, `grep`) | **PASS** — `check-pins.sh`: **20 pubspecs, 5 workflows** clean; `check-logging.sh`: **257 files**, 0 hand-rolled calls; Kotlin `src/main/kotlin/`: 0 `println`/`print` calls; banned-word (`\bre[[:space:]_-]*stream`): **0 matches** across all Dart, Kotlin, XML, and `README.md`; zero diff in `pubspec.yaml`, `pubspec.lock`, `libs.versions.toml`, `gradle.lockfile`, or `pigeons/` |
| Security scans (`gitleaks`, `semgrep@1.177.0`, `osv-scanner`) | **PARTIAL (1 pre-existing Gradle advisory)** — `gitleaks --no-git` across `apps/gazer/{lib,test,android/app/src,README.md}`: **0 leaks** (1,001 KB scanned); `semgrep@1.177.0` (`p/security-audit`, `p/kotlin`, `p/secrets`): **47 rules on 92 files** (80 tracked + 12 new untracked), **0 findings**; `osv-scanner` on `pubspec.lock`: **151 packages, 0 vulnerabilities**; `osv-scanner` on `apps/gazer/android/app/gradle.lockfile`: **168 packages, 1 pre-existing advisory** (`GHSA-xxph-c9ww-hj94`, CVSS 8.2, `com.google.guava:guava@32.0.0-android` — lockfile untouched by M2) |
| Debug APK build (`flutter build apk --debug`) | **PASS** — `apps/gazer/build/app/outputs/flutter-apk/app-debug.apk` built cleanly (**189,276,383 bytes / 181 MB** on initial clean debug build; **216,079,033 bytes / 207 MB** after post-drive rebuild; universal 3-ABI debug APK) |
| Android instrumented tests (`./gradlew :app:connectedDebugAndroidTest --rerun-tasks` on `emulator-5554`) | **PASS** — **6/6** tests passed on `Pixel_10a(AVD) - 17` (0 failed/errors/skipped): all **5** new `UsbHotplugInstrumentedTest` cases (real `ContextReceiverRegistrar`, Android 14+ explicit-package mutable `PendingIntent`, emulator `CameraManager`/`UsbManager`/`VideoSourceFactory` empty-UVC checks) + **1** `StreamServiceTest` |
| Dart integration test (`integration_test/go_live_unreachable_test.dart` on `emulator-5554`) | **FAIL / ENV-BLOCKED (host API 37 emulator)** — see detail note below; unmodified M1 test exercised the real native pipeline through `ConnectingState` → `ReconnectingState` cycles, but hit API 37 GFXSTREAM `ImageReader` hang / fast-loopback timing; verify on CI API 34 swiftshader emulator |
| CI (`ci.yml` / `e2e-android.yml` / `security.yml`) | **PENDING PUSH** — branch `feature/gazer-m2` is uncommitted/unpushed pending explicit commit/push approval |
| Manual UVC device checklist (Task 16) | **DEFERRED** — see below, not fabricated |

## Per-gate detail notes

### M2 per-file coverage breakdown

**Dart (LCOV, non-generated, overall 94.23% — 1911/2028 lines across 46 files):**

| File | Coverage | Lines (LH/LF) |
|---|---|---|
| `lib/providers/devices_provider.dart` | 100.0% | 38/38 |
| `lib/services/audio_source_selector.dart` | 100.0% | 9/9 |
| `lib/services/pipeline_controller.dart` | 99.1% | 223/225 |
| `lib/screens/status_panel.dart` | 97.1% | 201/207 |
| `lib/screens/home_screen.dart` | 96.8% | 122/126 |
| `lib/providers/pipeline_provider.dart` | 95.7% | 22/23 |

**Kotlin (JaCoCo LINE counter, overall 97.73% — 817/836 lines; R29 narrow exclusions: `MainActivity`, `RootEncoderEngine`, `StreamService`, `UsbAudioSource`):**

| File | Coverage | Lines |
|---|---|---|
| `Camera2FormatNegotiator.kt` | 100.0% | 15/15 |
| `UsbCaptureDeviceNames.kt` | 100.0% | 21/21 |
| `VideoSourceFactory.kt` | 100.0% | 73/73 |
| `UsbPermissionCoordinator.kt` | 100.0% | 29/29 |
| `PigeonHostApiImpl.kt` | 100.0% | 93/93 |
| `StreamServicePolicies.kt` | 98.9% | 89/90 |
| `UsbHotplugController.kt` | 98.1% | 52/53 |
| `GazerPipeline.kt` | 96.9% | 247/255 |
| `GazerFlutterBindings.kt` | 96.6% | 57/59 |
| `AudioSourceFactory.kt` | 96.5% | 55/57 |

### JaCoCo build fix (post-harmonization)

In `apps/gazer/android/build.gradle.kts`, `project.evaluationDependsOn(":app")` previously shared a single `subprojects {}` block with `project.layout.buildDirectory.value(...)`. After harmonization added `:android_file_picker` (which sorts alphabetically ahead of `:app`), `:app` was eagerly evaluated before its `buildDirectory` was redirected, causing AGP to write `testDebugUnitTest.exec` under `android/app/build/` while `:app:jacocoTestReport` searched `build/app/` and silently skipped. Splitting `evaluationDependsOn(":app")` into a second `subprojects {}` block and scoping `jacocoTestReport.executionData` to `layout.buildDirectory.dir("outputs/unit_test_code_coverage")` restored real, non-skipped JaCoCo execution under Gradle 9.3.1 / AGP 9.1.0. `apps/gazer/android/.gitignore` also gained `/.kotlin/` so Kotlin 2.x Gradle caches remain untracked-clean in `git status`.

### Dart integration test (`integration_test/go_live_unreachable_test.dart`) detail

1. Direct `flutter test integration_test/go_live_unreachable_test.dart -d emulator-5554` fails at `:app:mergeDebugAssets` because Flutter passes `-Ptarget-platform=android-x64` for the x86_64 emulator, dropping `io.flutter:{arm64_v8a,armeabi_v7a}_debug` against strict Gradle dependency locking (`apps/gazer/android/app/gradle.lockfile`) — the pre-existing R23 constraint documented in `apps/gazer/scripts/run_integration_test.sh:84-92`.
2. Running via the sanctioned `run_integration_test.sh` flow (`flutter build apk --debug --target=integration_test/go_live_unreachable_test.dart --dart-define=GAZER_FLAGS_OVERRIDE=...` + `adb install -r` + `pm grant CAMERA/RECORD_AUDIO/POST_NOTIFICATIONS` + `flutter drive --use-application-binary=... -d emulator-5554`) proved end-to-end on `Pixel_10a(AVD) - 17` that the real M2 Flutter/Pigeon/`GazerPipeline`/`StreamService`/`RootEncoder` stack saves settings, prepares Camera2 + AudioRecord + MediaCodec (`540x960` H.264/AAC), hits `ConnectException` against `10.0.2.2:1935`, and cycles cleanly through `[PreparingState, ReadyState, ConnectingState, ReconnectingState, ...]`:
   - **Default renderer (Impeller + GFXSTREAM on Android 17):** passed the `Connecting`/`Reconnecting` assertions and entered `binding.convertFlutterSurfaceToImage()` (`ImageReader-1080x2424f1m3`), where Android 17 GFXSTREAM hung >4 min (cancelled cleanly without disturbing `emulator-5554`).
   - **`--no-enable-impeller`:** completed without hanging in `01:42`, recorded 8 full `ConnectingState` → `ReconnectingState` cycles in `seenStates`, and failed line 207 only because `10.0.2.2:1935` returns `ECONNREFUSED` in <5 ms on host KVM so the 250 ms chip poll only sampled `{Reconnecting}` and missed the sub-frame `"Connecting"` text.
3. M2 did not modify `integration_test/go_live_unreachable_test.dart`, `RootEncoderEngine`, `StreamService`, or `TargetValidator`. Confirm green on CI's API 34 swiftshader emulator once pushed.

### Security scan detail

- M2 adds **zero** new Dart or Gradle dependencies (`pubspec.yaml`, `pubspec.lock`, `libs.versions.toml`, `gradle.lockfile` all unmodified).
- `osv-scanner` on `apps/gazer/android/app/gradle.lockfile` reports 1 pre-existing advisory on `com.google.guava:guava@32.0.0-android` (`GHSA-xxph-c9ww-hj94`, CVSS 8.2 — `CompactHashMap`/`CompactHashSet`/`MapMakerInternalMap` deserialization memory allocation). Because M2 did not modify dependencies or the lockfile, this is flagged as a pre-existing item for a dedicated dependency-pin chore rather than silently waived.
- Running `gitleaks --no-git` on the untracked `build/` directory triggers the known M1 false positive inside `build/app/intermediates/incremental/debug-mergeJavaRes/zip-cache/` (BouncyCastle class-path strings, gitignored); scanning all tracked and newly created Gazer source trees (`apps/gazer/{lib,test,android/app/src,README.md}`) reports **0 leaks**.

### M1 non-regression confirmation (Task 17 Step 3)

All M1 automated gates were re-run on the full M2 tree above (`360/360` Dart tests incl. all 327 M1 tests, `221/221` Kotlin unit tests incl. all 142 M1 tests, `StreamServiceTest` on emulator, OTLP sink check, golden tests). M1's manual physical-device phone-camera RTMP test is unaffected by M2 — no M2 task modifies `RootEncoderEngine`, `StreamService`'s foreground/teardown lifecycle, or `TargetValidator`.

## Manual device checklist — DEFERRED

No CI/local emulator can attach a real USB device, so the following Task 16 checklist items could not be executed in this automated environment and remain **DEFERRED, not fabricated** — every item requires a physical Pixel 8/9/Tablet-class device and a real UVC capture card (UGREEN, AVerMedia, or similar):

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
      even while attached.
- [ ] Confirm StatusPanel's UVC row shows the card's negotiated resolution
      (e.g. `1920x1080@30`) once actually streaming, not just once
      selected.
- [ ] Confirm the capture card's video is landscape-oriented regardless of
      how the phone/tablet itself is held.

## Known deferred items

| Item | Status |
|---|---|
| Manual UVC capture-card device checklist (9 items above) | Deferred — requires physical Pixel 8/9/Tablet + real UVC capture card |
| Manual M1 physical-device phone-camera RTMP stream/reconnect test | Deferred (carried from M1; unaffected by M2) |
| CI workflow run (`ci.yml` / `e2e-android.yml` / `security.yml`) | Pending commit & push of `feature/gazer-m2` |
| `integration_test/go_live_unreachable_test.dart` full pass | Blocked on host API 37 GFXSTREAM emulator; verify on CI API 34 swiftshader emulator |
| Pre-existing `com.google.guava:guava@32.0.0-android` advisory (`GHSA-xxph-c9ww-hj94`) | Pre-existing in unmodified `apps/gazer/android/app/gradle.lockfile`; track in a dedicated dependency-pin chore |
| Release signing (real upload keystore in `gazer-release` GitHub Environment) | Deferred from M1 |
| `rtmps://` targets (R40 TLS hostname verification gap in RootEncoder 2.8.1) | Deferred from M1; unchanged in M2 |
| UVC via `libusb`/`libuvc` (non-Camera2-external hardware, e.g. Galaxy phones) | M3 scope |
| iOS client | Later project phase |

## Merge gate

All M2 Dart, Kotlin, coverage (94.23% Dart / 97.73% Kotlin), lint, ktlint, telemetry, pin, logging, banned-word, debug APK build, and Android instrumented (`6/6`) gates are green locally. Before merging `feature/gazer-m2` into `release/v0.1.X`: (1) commit/push and confirm CI (including the API 34 emulator run for `go_live_unreachable_test.dart`) is green, (2) address or explicitly track the pre-existing Guava `GHSA-xxph-c9ww-hj94` advisory if CI's security gate blocks on `gradle.lockfile`, and (3) complete the deferred manual physical-device UVC checklist above.
