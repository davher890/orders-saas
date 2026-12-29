import 'dart:typed_data';
import 'dart:ui' show VoidCallback;

import '../shared/language.dart';
import 'device_native.dart' if (dart.library.js_interop) 'device_web.dart';

/// Whether alerts can arrive with the phone locked.
enum PushSupport {
  available,

  /// An iPhone or iPad only allows it from the Home Screen, not in the browser.
  needsInstall,
  none,
}

enum PushPermission { notAsked, granted, denied }

/// Where to send the alerts of this phone, and the keys to encrypt them.
typedef PushAddress = ({String endpoint, String p256dh, String auth});

/// What the phone, tablet or browser can do beyond showing the app. Everything here
/// is best effort: nothing may depend on it, and it never throws.
abstract interface class Device {
  factory Device() = PlatformDevice;

  /// Short sound and vibration.
  Future<void> alert();

  /// Prevents the screen from turning off on its own.
  Future<void> keepAwake(bool on);

  /// Whether [share] can do something here.
  bool get canShare;

  /// Opens the list of apps to send [text] with.
  Future<void> share(String text);

  /// Opens the print dialog for a page of HTML. Returns whether it could.
  Future<bool> printHtml(String html);

  /// Whether [pickPhoto] can do something here.
  bool get canPickPhoto;

  /// Lets the person choose an image and returns it as a small JPEG, without where it
  /// was taken. Null if none is chosen, and empty if it could not be read. [onChosen]
  /// is called before preparing it.
  Future<Uint8List?> pickPhoto({required VoidCallback onChosen});

  /// Whether closing or reloading the page asks first. Phones do not need it.
  void warnBeforeClosing(bool on);

  /// For screen readers and for the translator of the browser.
  set pageLanguage(Language language);

  /// Where the staff opens the app in a browser. Null if it is not in one.
  String? get webAddress;

  /// A note that only this tab of the browser sees, and keeps when reloaded. Always
  /// null outside a browser.
  String? get tabNote;
  set tabNote(String? note);

  PushSupport get pushSupport;

  /// Also an iPad.
  bool get isIPhone;

  PushPermission get pushPermission;

  /// Shows the question of the browser. Call it straight from a tap, before waiting
  /// for anything: otherwise, an iPhone refuses.
  Future<PushPermission> askPushPermission();

  /// The address of this phone for [publicKey], new only if needed. Null if it
  /// could not be made.
  Future<PushAddress?> subscribeToPush(String publicKey);

  /// The one there is now, if any.
  Future<PushAddress?> currentPush();

  /// No alert reaches this phone from here on, from any venue.
  Future<void> unsubscribeFromPush();

  /// Called when the browser has changed the address on its own.
  set onPushChanged(VoidCallback? callback);
}
