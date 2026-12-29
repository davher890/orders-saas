import 'package:flutter/services.dart';

import '../shared/language.dart';
import 'device.dart';

/// Implemented in MainActivity.kt and AppDelegate.swift.
class PlatformDevice implements Device {
  static const _channel = MethodChannel('orders_app/device');

  @override
  Future<void> alert() => _call('alert');

  @override
  Future<void> keepAwake(bool on) => _call('keepAwake', on);

  @override
  bool get canShare => true;

  @override
  Future<void> share(String text) => _call('share', text);

  @override
  Future<bool> printHtml(String html) => _call('print', html);

  @override
  bool get canPickPhoto => false;

  @override
  Future<Uint8List?> pickPhoto({required VoidCallback onChosen}) async => null;

  @override
  void warnBeforeClosing(bool on) {}

  @override
  set pageLanguage(Language language) {}

  @override
  String? get webAddress => null;

  @override
  String? get tabNote => null;

  @override
  set tabNote(String? note) {}

  // Alerts with the phone locked are only on the web for now.
  @override
  PushSupport get pushSupport => PushSupport.none;

  @override
  bool get isIPhone => false;

  @override
  PushPermission get pushPermission => PushPermission.notAsked;

  @override
  Future<PushPermission> askPushPermission() async => PushPermission.notAsked;

  @override
  Future<PushAddress?> subscribeToPush(String publicKey) async => null;

  @override
  Future<PushAddress?> currentPush() async => null;

  @override
  Future<void> unsubscribeFromPush() async {}

  @override
  set onPushChanged(VoidCallback? callback) {}

  Future<bool> _call(String method, [Object? argument]) async {
    try {
      await _channel.invokeMethod<void>(method, argument);
      return true;
    } on Exception {
      // Without it, new things are still highlighted on screen.
      return false;
    }
  }
}
