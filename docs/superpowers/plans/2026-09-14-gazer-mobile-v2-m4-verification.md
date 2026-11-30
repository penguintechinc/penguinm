# Gazer Mobile 2.0 M4 — Verification Results

**Date:** 2026-11-30 | **Branch:** `feature/gazer-m2` (`PR #7` → `release/v0.1.X`, https://github.com/penguintechinc/penguinm/pull/7) | **Target Version:** `1.0.0+1795996475` (`apps/gazer/VERSION` = `1.0.0`) | **Toolchain Image Run:** https://github.com/penguintechinc/penguinm/actions/runs/46429887213 (`sha256:e72474ff70f96019e0132fd0a183926a8f9650220c582de7367d8ab954943691`)

Final end-to-end verification of the complete Gazer Mobile 2.0 M1–M4 + Samsung Galaxy S26 adversarial hardware-audit + CI toolchain-image digest-pin update in `penguinm` (`apps/gazer/`, `.github/workflows/`, `tooling/docker/`, `docs/`). Every local automated gate — Dart, Host C++, Kotlin/Gradle, Android instrumented tests on 16KB Android 17, fail-closed release signing, signed obfuscated AAB + split-per-ABI release APKs, 3-ABI 16KB ELF alignment & JNI symbol preservation under R8, `osv-scanner` (0 vulnerabilities on **both** lockfiles after the Guava `33.8.0-android` bump), `gitleaks`, `semgrep`, `hadolint`, `actionlint`, `zizmor`, `check-pins.sh`, `check-logging.sh`, banned-word checks, live 16KB cold-launch smoke test, published `cmake;3.22.1` toolchain image pinned across `ci.yml` + `release-android.yml` (`gazer-android` CI job activated), and visual inspection of all 5 freshly recaptured marketing screenshots — is **PASS** with zero findings. Unrun external/hardware prerequisites (legacy `mobile/flutter_gazer` retirement in `waddlebot`, host API 37 emulator block on unmodified M1 `go_live_unreachable_test.dart`, physical-device UVC checklist, and Play Store signing/tag release gate) are recorded transparently below rather than masked or fabricated.

## Gate results

Harmonized `penguinm` commands (host toolchain Flutter `3.44.8` / Dart `3.12.2`, JDK `JAVA_HOME=/snap/android-studio/254/jbr` OpenJDK `25.0.4.1`, Android NDK `28.2.13676358`, SDK CMake `3.22.1`, Build-Tools `36.0.0`, host GCC `13.3.0`):

| Gate | Result |
|---|---|
| Dart lint & format (`flutter analyze --fatal-infos`, `dart format --output=none --set-exit-if-changed lib/ test/`) | **PASS** — `flutter analyze --fatal-infos`: 0 issues; `dart format`: **109 files, 0 changed** |
| Dart unit/widget/golden tests + LCOV (`flutter test --coverage`, `scripts/coverage_gate.sh 90 coverage/lcov.info lcov lib`) | **PASS** — **399/399** Dart tests passed (+2 over M3's 397; +72 over M1's 327; includes 4/4 `status_panel_golden_test.dart`); lcov **94.49%** (2008/2125 lines), **47 of 48** hand-written `lib/` files covered, **1 allowlisted** (`lib/config/constants.dart`, R43), 3 generated excluded; `lib/services/update_checker.dart` **100.0% (31/31)** |
| Telemetry emission (`test/telemetry/otlp_sink_test.dart`) | **PASS** — `telemetry sink received: logs=1 metrics=2 histograms=1 spans=2` (all four counts ≥1) |
| Host C++ native tests + coverage (`bash apps/gazer/scripts/test_cpp_native.sh`) | **PASS** — **20/20** googletest passed (12 `UvcFormatNegotiatorTest` + 8 `UvcFrameDecoderTest`); gcov line coverage **97.22%** (210/216: `uvc_format_negotiator.cpp` **97.67%** [126/129], `uvc_frame_decoder.cpp` **96.55%** [84/87]) |
| Kotlin unit tests + JaCoCo + ktlint + Android Lint (`./gradlew :app:testDebugUnitTest :app:jacocoTestReport :app:ktlintCheck :app:lint :app:connectedDebugAndroidTest --rerun-tasks`) | **PASS** — **546/546** tasks executed; **258/258** JUnit 5 tests across **28** suites (0 failures/errors/skipped); JaCoCo LINE **98.25%** (1126/1146, threshold 90% met); `:app:ktlintCheck` 0 issues; `:app:lint` **0 errors** (22 warnings, 0 new in `src/main/kotlin/`) |
| Android instrumented tests (`./gradlew :app:connectedDebugAndroidTest --rerun-tasks` on `emulator-5554`, `PAGE_SIZE=16384`) | **PASS** — **9/9** passed on `Pixel_10a(AVD) - 17` (`UsbHotplugInstrumentedTest` 6 incl. live `ACTION_USB_PERMISSION` `PendingIntent` delivery to `RECEIVER_NOT_EXPORTED`, `LibuvcInstrumentedTest` 2, `StreamServiceTest` 1; 0 failures/errors/skipped) |
| Live 16KB cold-launch smoke test (`emulator-5554`, `sdk_gphone16k_x86_64`, API 37, `PAGE_SIZE=16384`) | **PASS** — both `app-debug.apk` (`2697ms`) and R8-minified signed `app-x86_64-release.apk` (`686ms`) cold-launched cleanly with **0** `FATAL`, `UnsatisfiedLinkError`, `SecurityException`, `NoSuchMethodError`, or `ANR`; note: `https://license.penguintech.io/api/v2/*` currently returns HTTP `403` Cloudflare WAF challenge, so unoverridden release sideloads fail closed cleanly (`Could not fetch features — streaming stays disabled`) until WAF allowlists `/api/v2/*` (debug alpha sideload uses bare comma-separated `GAZER_FLAGS_OVERRIDE`) |
| Release signing fail-closed checks | **PASS** — `GAZER_REQUIRE_SIGNING=1` without credentials fails closed (`GradleException`); partial `PENGUIN_ANDROID_KEYSTORE_PATH` without remaining vars fails closed (`GradleException`) |
| Signed release AAB + split-per-ABI release APKs (`GAZER_REQUIRE_SIGNING=1`, `--obfuscate --split-debug-info=build/symbols`, ephemeral verification keystore deleted on exit) | **PASS** — `app-release.aab` (**54,870,530 B / 54.9 MB**); `app-arm64-v8a-release.apk` (**20,925,815 B / 20.9 MB**); `app-armeabi-v7a-release.apk` (**17,709,603 B / 17.7 MB**); `app-x86_64-release.apk` (**22,400,941 B / 22.4 MB**) |
| 3-ABI Release & Post-Audit ELF 16KB alignment, JNI visibility & R8 preservation (`llvm-readelf -l`, `llvm-nm -D`, `dexdump`) | **PASS** — all 3 ABIs (`arm64-v8a`, `armeabi-v7a`, `x86_64`) package `libgazer_uvc.so` + `libc++_shared.so`, **3/3 `LOAD` segments `Align 0x4000`**, **4/4 exact JNI exports** (`nativeOpen`, `nativeStartStreaming`, `nativeStopStreaming`, `nativeClose`) in both release artifacts and post-audit debug builds (`arm64-v8a` 1,794,576 B, `armeabi-v7a` 1,059,888 B, `x86_64` 1,974,864 B); `dexdump` confirms `Lio/waddlebot/gazer/pipeline/sources/JniUvcNativeBridge;` + all 4 native methods survived R8 minification |
| Dependency vulnerability scan (`osv-scanner` via `apps/gazer/scripts/osv_scan_assert.sh`) | **PASS — 0 vulnerabilities on BOTH lockfiles**: `apps/gazer/android/app/gradle.lockfile` (**178 packages examined, 0 vulnerabilities** — Guava bumped to `33.8.0-android`, eliminating `GHSA-xxph-c9ww-hj94`); root `pubspec.lock` (**151 packages examined, 0 vulnerabilities**) |
| Secrets & SAST (`gitleaks`, `semgrep@1.177.0`) | **PASS** — `gitleaks --no-git` across Gazer source, docs, workflows, and Dockerfile (~1.33 MB scanned): **0 leaks**; `semgrep@1.177.0` (`p/security-audit`, `p/kotlin`, `p/secrets`, `--no-git-ignore`): **185 rules on 105 files, 0 findings** |
| CI workflows, Dockerfile, pins, logging & banned words | **PASS** — `hadolint` PASS (0 findings); `actionlint` PASS (2 workflows, 0 findings); `zizmor --offline` PASS (2 workflows, 0 findings); PyYAML PASS (`ci.yml` jobs `['dart', 'android', 'gazer-cpp-unit', 'gazer-android']`, `release-android.yml` jobs `['release']` incl. R21 `JAVA_TOOL_OPTIONS`); `tooling/scripts/check-pins.sh` PASS (20 pubspecs, 5 workflows, Dockerfile, `.fvmrc`, `.flutter-version`); `tooling/scripts/check-logging.sh` PASS (258 files, 0 hand-rolled calls); Kotlin `src/main/kotlin/` `println`/`print` 0; banned-word (`\bre[[:space:]_-]*stream`): **0 hits**; stale `repos/penguintechinc/waddlebot` release URLs: **0 matches**; PRC-origin native dependencies: **0** |
| Marketing screenshots (`docs/screenshots/gazer/*.png`) | **PASS** — all 5 PNGs freshly recaptured against seeded 1.0.0 UI via `apps/gazer/scripts/collect_screenshots.sh` and visually inspected via `read_file` (zero errors, zero clipping, emulator restored to `1080x2424` / `420dpi`) |
| Dart integration test (`integration_test/go_live_unreachable_test.dart`) | **ENV-BLOCKED (carried from M2; unmodified in M3/M4)** — host API 37 GFXSTREAM emulator renderer/timing issue; verify on CI API 34/35 swiftshader emulator |
| Toolchain image (`toolchain-image.yml`) & PR #7 CI | **TOOLCHAIN PUBLISHED & PINNED** — `toolchain-image.yml` run https://github.com/penguintechinc/penguinm/actions/runs/46429887213 (commit `2755bc9`) **SUCCESS** (`publish` + `scan-workflow`), publishing `ghcr.io/penguintechinc/penguinm/flutter-android:3.44.8@sha256:e72474ff70f96019e0132fd0a183926a8f9650220c582de7367d8ab954943691` (tags `3.44.8`, `3.44.8-6`) with SDK `cmake;3.22.1`; digest pinned in `.github/workflows/ci.yml` (`android` + newly activated `gazer-android`) and `.github/workflows/release-android.yml`; PR #7 final full CI verification follows this commit |
| Manual UVC device checklist (M2/M3 — 11 items) | **DEFERRED** — see below, not fabricated |

## Per-gate detail notes

### Signed release artifacts — 3-ABI ELF 16KB alignment, JNI symbols & R8 DEX inspection

Verified directly on stripped `.so` and `classes*.dex` extracted from `apps/gazer/build/app/outputs/bundle/release/app-release.aab` (54,870,530 B) and all three split release APKs:

| ABI | Split Release APK | Stripped `libgazer_uvc.so` | `libc++_shared.so` | ELF `LOAD` alignment | JNI exports (`llvm-nm -D`) |
|---|---|---|---|---|---|
| `arm64-v8a` | 20,925,815 B (20.9 MB) | 467,856 B | 1,253,544 B | 3/3 `Align 0x4000` (16KB) | 4/4 exact (`nativeOpen`, `nativeStartStreaming`, `nativeStopStreaming`, `nativeClose`) |
| `armeabi-v7a` | 17,709,603 B (17.7 MB) | 348,208 B | 850,380 B | 3/3 `Align 0x4000` (16KB) | 4/4 exact (`nativeOpen`, `nativeStartStreaming`, `nativeStopStreaming`, `nativeClose`) |
| `x86_64` | 22,400,941 B (22.4 MB) | 501,208 B | 1,229,808 B | 3/3 `Align 0x4000` (16KB) | 4/4 exact (`nativeOpen`, `nativeStartStreaming`, `nativeStopStreaming`, `nativeClose`) |

`dexdump` on `app-release.aab`'s R8-minified DEX confirmed `apps/gazer/android/app/proguard-rules.pro` preserved `Lio/waddlebot/gazer/pipeline/sources/JniUvcNativeBridge;` and all four native methods (`nativeOpen`, `nativeStartStreaming`, `nativeStopStreaming`, `nativeClose`). Ephemeral signing keystores used for verification were verified deleted afterward.

### Marketing screenshot visual inspection (`docs/screenshots/gazer/`)

All five PNGs were independently inspected via `read_file` (seeded 1.0.0 UI, clean Android Demo Mode `12:00` status bar, zero error banners, zero layout overflow or clipping):

| File | Dimensions & Size | Visual Inspection Verdict |
|---|---|---|
| `home-idle-phone.png` | `1080x2424`, 60,510 B | **PASS** — `Gazer` app bar, `Idle` badge, `Select camera` (`Back camera` selected in amber, `Front camera`), enabled amber `Go Live` button; crisp contrast, zero error states |
| `status-panel-phone.png` | `1080x2424`, 186,338 B | **PASS** — bottom sheet with close `X`, `Camera: Off`, `UVC Capture: No capture card connected`, `Stream: Idle`, seeded `rtmp` / `ingest-a.example.com` / `/live`, masked `•••••••••0001` key + toggle, `Auth: No`, zeroed Live Stats, `Online`, `License: Valid` (`Last fetched: Nov 29, 2026 18:07`), `Up to date`, `Foreground Service: Inactive`, `Telemetry: Disabled (no endpoint)` |
| `settings-phone.png` | `1080x2424`, 153,005 B | **PASS** — seeded `rtmp://ingest-a.example.com/live`, masked Stream Key, `540p`, `30 fps` segmented bar, `2000 kbps` slider, `Adaptive Bitrate` ON, `Audio Source: Automatic`, **`Version 1.0.0`**, enabled amber `Save` button |
| `home-tablet.png` | `2560x1600`, 159,989 B | **PASS** — two-pane landscape layout with left controls (`Idle`, `Back camera`/`Front camera`, enabled amber `Go Live`) and right persistent `Status` pane (`UVC Capture: No capture card connected`, `ingest-a.example.com`, masked key, `Online`, `Valid`, `Up to date`) |
| `settings-tablet.png` | `2560x1600`, 121,733 B | **PASS** — landscape `Settings` form with seeded `rtmp://ingest-a.example.com/live`, masked Stream Key, `540p`, `30 fps`, `2000 kbps`, `Adaptive Bitrate` ON, `Audio Source: Automatic`; zero clipping |

### Samsung Galaxy S26 Adversarial Hardware Audit (12 fixes verified)

Before shipping for physical Samsung Galaxy S26 (`libuvc` JNI + 16KB page size + Android 15–17 One UI) sideloading, a four-track adversarial audit caught and fixed 12 hardware/runtime bugs:

- **Native C++ / CMake (`apps/gazer/android/app/src/main/cpp/`):**
  1. `uvc_frame_decoder.cpp`: relaxed `TJPARAM_STOPONWARNING` to `0` with a strict benign-warning allowlist (`extraneous bytes`, `JFIF`, `Adobe`, `ICC` on `TJERR_WARNING`) so MacroSilicon MS2109/MS2130 capture cards emitting benign marker padding do not drop 100% of frames while truncated/corrupt JPEGs still fail closed (+1 regression test).
  2. `CMakeLists.txt`: pinned `LIBUVC_NUM_TRANSFER_BUFS=16` on `uvc_static` (down from upstream default `100`) to prevent USB 3.0 cards (e.g., UGREEN MS2130) from exhausting Android's 16 MB kernel `usbfs_memory_mb` cap.
  3. `libuvc_bridge.cpp` & `uvc_format_negotiator.cpp`: replaced unchecked `uvc_get_format_descs(devh)` with safe iteration across all `stream_ifs`; guarded `step_interval == 0` against `SIGFPE`; added `frame->width`/`height` mismatch & `<= 16384` bounds checks and `ANativeWindow` `RGBA_8888`/`RGBX_8888` + `stride` guards.
  4. `libuvc_bridge.cpp`: pre-allocated `NewLongArray(6)` and checked `ExceptionCheck()` in `nativeOpen` before spawning `event_thread` or inserting into `g_sessions` (prevents leaked sessions/threads on JNI OOM).
- **Kotlin Video Pipeline (`LibuvcVideoSource.kt`, `GazerPipeline.kt`):**
  5. Overrode `LibuvcVideoSource.getOrientationConfig()` to `OrientationConfig(forced = OrientationForced.LANDSCAPE)` so RootEncoder 2.8.1's `GlStreamInterface` does not rotate upright HDMI RGBA frames sideways on physical phones.
  6. Changed `LibuvcVideoSource.start()` to release the `Surface` and throw `UvcStreamStartException` when `nativeStartStreaming` fails (`GazerPipeline` maps it to `UVC_OPEN_FAILED` + cleans up handles/fds instead of streaming a silent black screen).
  7. Released `engine` in `GazerPipeline.onDisconnect()`'s early `CONNECTING` branch so `LibuvcVideoSource` handles and `UsbDeviceConnection` fds never leak on early RTMP disconnects.
- **Kotlin USB / Audio / FGS (`AudioSourceFactory.kt`, `UsbPermissionCoordinator.kt`, `UsbHotplugInstrumentedTest.kt`):**
  8. Added live Android 17 instrumented test (`usbPermissionPendingIntentDeliversFillInExtraToNotExportedReceiver`) empirically proving `ACTION_USB_PERMISSION` `PendingIntent` delivery to `RECEIVER_NOT_EXPORTED`, plus `gateway.hasPermission(device)` fallback in `UsbPermissionCoordinator.onReceive`.
  9. Fixed `UsbAudioSource.stop()` to stop `AudioRecord` (only when `RECORDSTATE_RECORDING`, guarded) BEFORE joining the capture thread.
  10. Fixed `UsbAudioSource.start()` to guard `startRecording()` and break out of the capture loop on `read < 0` (`ERROR_DEAD_OBJECT` on mid-stream USB audio unplug instead of 100% CPU spin) and hardened `UsbAudioSource.release()` to stop before guarded `release()`.
- **Dart Core (`devices_provider.dart`, `license_client.dart`):**
  11. Updated `_UsbCamera2WaitNotifier`'s 3 s fallback timer to invalidate BOTH `videoDevicesProvider` and `audioDevicesProvider` so UAC HDMI audio that registers after USB attach is visible for `auto` audio selection.
  12. Hardened `LicenseClient.validateAndFetchFlags()` to retain boolean flags and ignore non-bool/multivariate entries instead of throwing `TypeError` into `LicenseStatus.unknown`.

## External & release prerequisites (explicitly tracked)

1. **Legacy `mobile/flutter_gazer` retirement (`penguintechinc/waddlebot` repo):** Gazer 1.0 (`mobile/flutter_gazer/`) lives in the separate `penguintechinc/waddlebot` repository, not inside `penguinm`. Removing `mobile/flutter_gazer/` and pointing `waddlebot` docs to `penguinm/apps/gazer` is out of `penguinm` scope and must be completed in a follow-up PR on `waddlebot` once `gazer/v1.0.0` ships.
2. **CI toolchain-image rebuild (`cmake;3.22.1`) — COMPLETED & PINNED:** `toolchain-image.yml` run https://github.com/penguintechinc/penguinm/actions/runs/46429887213 (commit `2755bc9`) built and published `ghcr.io/penguintechinc/penguinm/flutter-android:3.44.8@sha256:e72474ff70f96019e0132fd0a183926a8f9650220c582de7367d8ab954943691` (tags `3.44.8` and `3.44.8-6`) containing Android SDK `cmake;3.22.1` and updated Debian bookworm apt pins. All three container refs in `.github/workflows/ci.yml` (`android`, newly activated `gazer-android`) and `.github/workflows/release-android.yml` (`release`) now pin this exact digest.
3. **Play Store signing & tag release gate:** Before creating the `gazer/v1.0.0` GitHub pre-release / release:
   - Confirm all five GitHub Actions secrets are populated for `io.waddlebot.gazer`: `PENGUIN_ANDROID_KEYSTORE_B64`, `PENGUIN_ANDROID_KEYSTORE_PASSWORD`, `PENGUIN_ANDROID_KEY_ALIAS`, `PENGUIN_ANDROID_KEY_PASSWORD`, and `PENGUIN_PLAY_SERVICE_ACCOUNT_JSON`.
   - `release-android.yml` will build `GAZER_REQUIRE_SIGNING=1 flutter build appbundle --release --obfuscate --split-debug-info=build/symbols` (with `JAVA_TOOL_OPTIONS="-Duser.home=$RUNNER_TEMP"`), fail closed if any signing secret is missing, attach `apps/gazer/build/app/outputs/bundle/release/app-release.aab` to the GitHub release, and upload to Google Play (`packageName: io.waddlebot.gazer` → `internal` track on `prereleased`, `production` track on `released`).
   - Any `release/v0.1.X` → `main` merge and final `gazer/v1.0.0` tag/release remain strictly human-gated per org release policy.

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
| Manual M1 physical-device phone-camera RTMP stream/reconnect test | Deferred (carried from M1; unaffected by M2–M4) |
| PR #7 final CI watch (`ci.yml` incl. `gazer-android` + `gazer-cpp-unit`, `security.yml`) | Triggered upon pushing digest-pin commit to `feature/gazer-m2` |
| `integration_test/go_live_unreachable_test.dart` full pass | Blocked on host API 37 GFXSTREAM emulator; verify on CI API 34/35 swiftshader emulator |
| Legacy `mobile/flutter_gazer` deletion in `penguintechinc/waddlebot` | Separate repo; retire after `gazer/v1.0.0` release |
| Play Store upload signing secrets + `gazer/v1.0.0` pre-release / release tag | Human-gated release step |
| `rtmps://` targets (R40 TLS hostname verification gap in RootEncoder 2.8.1) | Deferred post-1.0 |
| iOS/iPadOS client & live on-screen camera preview | Deferred post-1.0 |

## Release readiness verdict

**M4 + SAMSUNG S26 AUDIT + TOOLCHAIN DIGEST PIN VERIFICATION: PASS (0 findings).** All automated quality, coverage (`94.49%` Dart [399/399], `97.22%` Host C++ [20/20], `98.25%` Kotlin JaCoCo [258/258]), instrumented (`9/9` on 16KB Android 17), live 16KB cold-launch smoke test, signed release AAB/split-APK, 3-ABI 16KB ELF/JNI/R8, zero-CVE (`osv-scanner` 0 on both lockfiles), SAST/secrets (`gitleaks`, `semgrep`, `zizmor`, `hadolint`, `actionlint`), pin/logging/banned-word, published `cmake;3.22.1` toolchain image (`sha256:e72474ff70f96019e0132fd0a183926a8f9650220c582de7367d8ab954943691`) + `gazer-android` CI activation, and marketing screenshot gates are green. Ready for final PR #7 CI watch, physical-device Samsung S26 UVC sign-off, and human-gated `gazer/v1.0.0` release.
