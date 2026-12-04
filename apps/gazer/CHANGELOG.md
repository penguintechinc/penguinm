# Changelog

All notable changes to Gazer (`apps/gazer`) are documented in this file.

## 1.0.0 - 2026-11-29

Initial production release of Gazer Mobile 2.0 (Milestones M1–M4) inside the `penguinm` monorepo.

### Added
- **Phone camera streaming (M1)**: Android Camera2 back/front capture via RootEncoder 2.8.1 (`library` module only), hardware H.264 + AAC encoding, adaptive bitrate (`BitrateAdapter`), configurable resolution (`180p`–`1080p`), FPS (`15`/`30`/`50`/`60`), and bitrate (`500`–`5000` kbps).
- **Foreground service & reconnect resilience (M1)**: User-initiated `StreamService` (`camera|microphone` foreground service types) with persistent Stop notification, partial wake lock for screen-off streaming, and Dart-owned exponential-backoff `ReconnectPolicy` (up to 10 attempts with jitter).
- **Responsive UI & diagnostics (M1)**: Phone (<600dp bottom sheet) and tablet (≥600dp persistent two-pane) layouts, `StatusPanel` with masked stream key, live stats, connectivity indicator, license/flag status, update notice, and OTel telemetry health.
- **Secure storage, licensing & observability (M1)**: `flutter_secure_storage` for RTMP URL/key/credentials, PostHog feature flags with 7-day offline grace (`waddlebot.gazer.*`), and vendor-neutral OTLP/HTTP JSON logs, metrics, histograms, and traces (`GazerTelemetry` + sanitized `GazerLog`).
- **UVC capture cards via Camera2 external & USB Audio Class (M2)**: `LENS_FACING_EXTERNAL` enumeration (`camera:uvc:<id>`), Camera2 stream-configuration negotiation, runtime `UsbManager` permission coordinator, USB hot-plug attach/detach controller (including mid-stream `usbDetached` shutdown), `AudioRecord` USB Audio Class routing (`AudioSourceSelector` audio-follows-video default with explicit override and mic fallback), forced landscape 16:9 for UVC, and `StatusPanel` UVC capture reporting.
- **`libuvc` JNI fallback (M3)**: Unrooted Android UVC backend (`usb:uvc:<usbDeviceId>`) for Galaxy S/Tab and other USB-host devices without an external-camera HAL — built on vetted, pinned `libusb` 1.0.30, `libuvc`, `libjpeg-turbo` 3.2.1 (MJPEG→RGBA), and `libyuv` (YUY2→RGBA) with zero PRC-origin dependencies, 16KB page alignment (`-Wl,-z,max-page-size=16384`) across `arm64-v8a`/`armeabi-v7a`/`x86_64`, `SourceSelector` 3-second Camera2 fallback wait + `(vendorId, productId)` deduplication, Developer **Force libuvc** toggle, and backend-aware `StatusPanel` negotiated format reporting (`Camera2` / `libuvc`, `MJPEG`/`YUY2`).
- **Release hardening & documentation (M4)**: `proguard-rules.pro` JNI keep rules, fail-closed CI + local release signing alignment (`PENGUIN_ANDROID_KEYSTORE_*` and `key.properties`), `UpdateChecker` aligned to `penguintechinc/penguinm` (`gazer/vX.Y.Z` tags), `docs/APP_STANDARDS.md` native-module justification and approved exceptions, updated `docs/RELEASE.md`, refreshed marketing screenshots (`docs/screenshots/gazer/`), and patched Guava dependency lockfile.

### Notes
- `rtmps://` targets remain disabled in 1.0.0 until TLS hostname verification is available in the RTMP transport; use `rtmp://`.
- iOS/iPadOS support and live on-screen camera preview are deferred to post-1.0 phases.
