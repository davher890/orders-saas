import 'device_native.dart' if (dart.library.js_interop) 'device_web.dart';

/// What the phone, tablet or browser can do to be noticed. Everything here is
/// best effort: nothing may depend on it, and it never throws.
abstract interface class Device {
  factory Device() = PlatformDevice;

  /// Short sound and vibration.
  Future<void> alert();

  /// Prevents the screen from turning off on its own.
  Future<void> keepAwake(bool on);
}
