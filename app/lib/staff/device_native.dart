import 'package:flutter/services.dart';

import 'device.dart';

/// Implemented in MainActivity.kt and AppDelegate.swift.
class PlatformDevice implements Device {
  static const _channel = MethodChannel('orders_app/device');

  @override
  Future<void> alert() => _call('alert');

  @override
  Future<void> keepAwake(bool on) => _call('keepAwake', on);

  Future<void> _call(String method, [Object? argument]) async {
    try {
      await _channel.invokeMethod<void>(method, argument);
    } on Exception {
      // Without it, new things are still highlighted on screen.
    }
  }
}
