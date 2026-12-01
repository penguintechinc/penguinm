import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The video device id the user is currently streaming from, lifted out of
/// `HomeScreen`'s widget state so both the source picker and `StatusPanel`
/// read one selection instead of each guessing (the panel previously
/// reported `devices.first`, which is wrong whenever the front camera is
/// picked).
///
/// Not autoDispose: the selection must survive navigating to Settings and
/// back, where nothing in the tree watches this provider.
class SelectedDevice extends Notifier<String?> {
  @override
  String? build() => null;

  /// Records an explicit pick from the source picker.
  void select(String id) {
    state = id;
  }

  /// Latches [id] as the initial selection the first time the device list
  /// enumerates; a no-op once anything is selected.
  ///
  /// Deliberately sticky: M1 has no hot-plug refresh, so a device list that
  /// later empties must not silently clear the selection —
  /// `PipelineController.goLive`'s own `devices.any(...)` check is what
  /// surfaces a vanished device, with a message, rather than a Go Live
  /// button that quietly greys out.
  void selectDefaultIfUnset(String id) {
    if (state == null) {
      state = id;
    }
  }
}

/// Riverpod entry point for [SelectedDevice].
final selectedDeviceProvider = NotifierProvider<SelectedDevice, String?>(
  SelectedDevice.new,
);

/// Optional built-in camera overlay (`'camera:front'` or `'camera:back'`)
/// composited as a bottom-left PiP over a primary UVC capture feed, or `null`
/// when PiP is off.
///
/// Mutually exclusive by construction: only `null`, `'camera:front'`, or
/// `'camera:back'` can ever be stored, so front and back can never both be
/// active simultaneously. Not autoDispose so the pick survives navigating to
/// Settings and back.
class SelectedPipCameraNotifier extends Notifier<String?> {
  static const String frontCameraId = 'camera:front';
  static const String backCameraId = 'camera:back';

  @override
  String? build() => null;

  /// Selects `'camera:front'`, `'camera:back'`, or `null` (Off); ignores any
  /// other value so invalid or multi-camera combinations cannot enter state.
  void select(String? id) {
    if (id == null || id == frontCameraId || id == backCameraId) {
      state = id;
    }
  }
}

/// Riverpod entry point for [SelectedPipCameraNotifier].
final selectedPipCameraProvider =
    NotifierProvider<SelectedPipCameraNotifier, String?>(
      SelectedPipCameraNotifier.new,
    );
