import '../config/flag_keys.dart';
import '../pigeon/pipeline.g.dart';
import 'feature_flags.dart';

/// Result of [SourceSelector.select]: the filtered and deduplicated video
/// devices ready for `SourcePicker`, plus whether any attached `uvcLibuvc`
/// device is still held back inside the Camera2 external wait window.
class SourceSelection {
  const SourceSelection({
    required this.devices,
    required this.waitingForCamera2,
    this.remainingWait = Duration.zero,
  });

  /// Visible video devices in stable order (built-in cameras followed by
  /// selected UVC sources).
  final List<VideoDevice> devices;

  /// True while at least one unmatched `uvcLibuvc` device is held back waiting
  /// for Android's Camera2 external HAL (`uvcCamera2`) to enumerate.
  final bool waitingForCamera2;

  /// Time remaining in the Camera2 wait window (`Duration.zero` when
  /// [waitingForCamera2] is false).
  final Duration remainingWait;
}

/// Pure Dart selection policy for enumerable [VideoDevice]s.
///
/// Implements the design spec's SourceSelector logic:
/// - Built-in cameras (`backCamera`, `frontCamera`) are always preserved.
/// - Both `uvcCamera2` and `uvcLibuvc` are gated behind [FlagKeys.uvcCapture].
/// - After a USB attach ([lastUsbAttachAt]), waits up to [camera2WaitDuration]
///   (3 seconds) for `uvcCamera2` to appear before falling back to `uvcLibuvc`.
/// - Developer override `forceLibuvc` skips the 3-second wait and selects
///   `uvcLibuvc` immediately, suppressing `uvcCamera2`.
/// - Deduplicates UVC entries sharing the same non-null `(vendorId, productId)`
///   so `SourcePicker` never displays duplicates for one physical card.
class SourceSelector {
  const SourceSelector({this.camera2WaitDuration = defaultCamera2WaitDuration});

  /// Spec-mandated grace window after USB attach for `LENS_FACING_EXTERNAL`
  /// (`uvcCamera2`) to appear before falling back to `uvcLibuvc`.
  static const Duration defaultCamera2WaitDuration = Duration(seconds: 3);

  /// Configured wait window (defaults to [defaultCamera2WaitDuration]).
  final Duration camera2WaitDuration;

  /// True when [kind] represents a USB UVC capture-card video source
  /// (either Camera2 external or `libuvc` fallback).
  static bool isUvcKind(VideoDeviceKind? kind) =>
      kind == VideoDeviceKind.uvcCamera2 || kind == VideoDeviceKind.uvcLibuvc;

  /// Computes the visible [VideoDevice] list and wait state from raw [devices].
  SourceSelection select({
    required List<VideoDevice> devices,
    required FeatureFlags flags,
    required bool forceLibuvc,
    DateTime? lastUsbAttachAt,
    DateTime? now,
  }) {
    final bool uvcEnabled = flags.isEnabled(FlagKeys.uvcCapture);
    final List<VideoDevice> builtIn = <VideoDevice>[];
    final List<VideoDevice> camera2Uvc = <VideoDevice>[];
    final List<VideoDevice> libuvc = <VideoDevice>[];

    for (final VideoDevice d in devices) {
      switch (d.kind) {
        case VideoDeviceKind.backCamera:
        case VideoDeviceKind.frontCamera:
          builtIn.add(d);
        case VideoDeviceKind.uvcCamera2:
          camera2Uvc.add(d);
        case VideoDeviceKind.uvcLibuvc:
          libuvc.add(d);
      }
    }

    if (!uvcEnabled) {
      return SourceSelection(devices: builtIn, waitingForCamera2: false);
    }

    final Set<(int, int)> seenVidPid = <(int, int)>{};
    final List<VideoDevice> selected = <VideoDevice>[...builtIn];

    bool claimVidPid(VideoDevice device) {
      final int? vid = device.vendorId;
      final int? pid = device.productId;
      if (vid == null || pid == null) return true;
      return seenVidPid.add((vid, pid));
    }

    if (forceLibuvc) {
      for (final VideoDevice d in libuvc) {
        if (claimVidPid(d)) selected.add(d);
      }
      return SourceSelection(devices: selected, waitingForCamera2: false);
    }

    for (final VideoDevice d in camera2Uvc) {
      if (claimVidPid(d)) selected.add(d);
    }

    final List<VideoDevice> unmatchedLibuvc = <VideoDevice>[];
    for (final VideoDevice d in libuvc) {
      final int? vid = d.vendorId;
      final int? pid = d.productId;
      final bool duplicateOfCamera2 =
          vid != null && pid != null && seenVidPid.contains((vid, pid));
      if (!duplicateOfCamera2) {
        unmatchedLibuvc.add(d);
      }
    }

    if (unmatchedLibuvc.isEmpty) {
      return SourceSelection(devices: selected, waitingForCamera2: false);
    }

    if (lastUsbAttachAt != null) {
      final DateTime effectiveNow = now ?? DateTime.now();
      final Duration rawElapsed = effectiveNow.difference(lastUsbAttachAt);
      final Duration elapsed = rawElapsed.isNegative
          ? Duration.zero
          : rawElapsed;
      if (elapsed < camera2WaitDuration) {
        return SourceSelection(
          devices: selected,
          waitingForCamera2: true,
          remainingWait: camera2WaitDuration - elapsed,
        );
      }
    }

    for (final VideoDevice d in unmatchedLibuvc) {
      if (claimVidPid(d)) selected.add(d);
    }

    return SourceSelection(devices: selected, waitingForCamera2: false);
  }
}
