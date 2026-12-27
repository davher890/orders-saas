import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show VoidCallback;

import 'package:web/web.dart' hide Device;

import 'device.dart';

class PlatformDevice implements Device {
  PlatformDevice() {
    // Browsers only allow sound after the person has touched the page.
    document.addEventListener('pointerdown', _unlock.toJS);
    // They also drop the wake lock when the page is hidden.
    document.addEventListener('visibilitychange', _onVisibility.toJS);
  }

  AudioContext? _audio;
  WakeLockSentinel? _wakeLock;
  bool _awake = false;

  void _unlock(Event _) {
    try {
      (_audio ??= AudioContext()).resume();
    } catch (_) {}
  }

  void _onVisibility(Event _) {
    if (document.visibilityState == 'visible') keepAwake(_awake);
  }

  @override
  Future<void> alert() async {
    try {
      // Android only: Safari and desktop browsers do not have it.
      window.navigator.vibrate([200.toJS, 100.toJS, 200.toJS].toJS);
    } catch (_) {}
    final audio = _audio;
    if (audio == null || audio.state != 'running') return;
    try {
      _beep(audio, 880, 0);
      _beep(audio, 1175, 0.18);
    } catch (_) {}
  }

  void _beep(AudioContext audio, double hertz, double delay) {
    final start = audio.currentTime + delay;
    final volume = audio.createGain();
    volume.gain.setValueAtTime(0.0001, start);
    volume.gain.exponentialRampToValueAtTime(0.4, start + 0.02);
    volume.gain.exponentialRampToValueAtTime(0.0001, start + 0.16);
    volume.connect(audio.destination);
    final tone = audio.createOscillator();
    tone.frequency.value = hertz;
    tone.connect(volume);
    tone.start(start);
    tone.stop(start + 0.17);
  }

  @override
  Future<void> keepAwake(bool on) async {
    _awake = on;
    try {
      if (!on) {
        await _wakeLock?.release().toDart;
        _wakeLock = null;
      } else if (_wakeLock?.released ?? true) {
        final lock = await window.navigator.wakeLock.request('screen').toDart;
        _wakeLock = lock;
        // It may have been switched off while the browser was answering.
        if (!_awake) await lock.release().toDart;
      }
    } catch (_) {
      // Not supported, without HTTPS, or low battery.
    }
  }

  @override
  bool get canShare => window.navigator.has('share');

  @override
  Future<void> share(String text) async {
    try {
      await window.navigator.share(ShareData(text: text)).toDart;
    } catch (_) {
      // Closed without choosing an app, or not allowed.
    }
  }

  HTMLIFrameElement? _printing;

  /// In a frame of its own, so that only the sheet is printed.
  @override
  Future<bool> printHtml(String html) async {
    try {
      _printing?.remove();
      final frame = _printing = HTMLIFrameElement();
      // Out of sight, but with a size: a hidden frame prints blank.
      frame
        ..tabIndex = -1
        ..ariaHidden = 'true'
        ..style.cssText =
            'position:fixed;left:-10000px;width:210mm;height:297mm;border:0'
        ..srcdoc = html.toJS;
      final loaded = Completer<void>();
      frame.addEventListener(
        'load',
        ((Event _) {
          if (!loaded.isCompleted) loaded.complete();
        }).toJS,
      );
      document.body!.append(frame);
      await loaded.future.timeout(const Duration(seconds: 10));
      final page = frame.contentWindow!;
      page.focus();
      page.print();
      window.focus();
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  bool get canPickPhoto => true;

  /// On the longest side. Enough for the width of a phone.
  static const _photoSide = 720;

  /// The limit of the API.
  static const _photoBytes = 150 * 1024;

  @override
  Future<Uint8List?> pickPhoto({required VoidCallback onChosen}) async {
    final input = HTMLInputElement()
      ..type = 'file'
      ..accept = 'image/*'
      ..style.display = 'none';
    try {
      final chosen = Completer<File?>();
      void finish(Event _) {
        if (!chosen.isCompleted) chosen.complete(input.files?.item(0));
      }

      input
        ..addEventListener('change', finish.toJS)
        ..addEventListener('cancel', finish.toJS);
      // Safari forgets an input that is not in the page.
      document.body!.append(input);
      input.click();
      final file = await chosen.future;
      if (file == null) return null;
      onChosen();
      return await _smallJpeg(file);
    } catch (_) {
      return Uint8List(0);
    } finally {
      input.remove();
    }
  }

  /// Drawing it again also leaves out the place and date that cameras write in it.
  Future<Uint8List> _smallJpeg(File file) async {
    final image = await window.createImageBitmap(file).toDart;
    final longest = max(image.width, image.height);
    final scale = min(1.0, _photoSide / longest);
    final canvas = HTMLCanvasElement()
      ..width = max(1, (image.width * scale).round())
      ..height = max(1, (image.height * scale).round());
    final context = canvas.getContext('2d')! as CanvasRenderingContext2D
      ..imageSmoothingQuality = 'high'
      // Instead of black where it is transparent.
      ..fillStyle = '#ffffff'.toJS
      ..fillRect(0, 0, canvas.width, canvas.height);
    context.drawImage(image, 0, 0, canvas.width, canvas.height);
    image.close();
    for (final quality in const [0.8, 0.65, 0.5, 0.3]) {
      final done = Completer<Blob?>();
      canvas.toBlob(
        ((Blob? blob) => done.complete(blob)).toJS,
        'image/jpeg',
        quality.toJS,
      );
      final blob = await done.future;
      if (blob != null && blob.size <= _photoBytes) {
        return (await blob.arrayBuffer().toDart).toDart.asUint8List();
      }
    }
    return Uint8List(0);
  }

  late final _onClosing = ((Event event) => event.preventDefault()).toJS;

  @override
  void warnBeforeClosing(bool on) => on
      ? window.addEventListener('beforeunload', _onClosing)
      : window.removeEventListener('beforeunload', _onClosing);

  @override
  String? get webAddress => window.location.origin;

  static const _tabKey = 'staff.tab';

  @override
  String? get tabNote {
    try {
      return window.sessionStorage.getItem(_tabKey);
    } catch (_) {
      return null;
    }
  }

  @override
  set tabNote(String? note) {
    try {
      note == null
          ? window.sessionStorage.removeItem(_tabKey)
          : window.sessionStorage.setItem(_tabKey, note);
    } catch (_) {
      // Storage may be full or blocked.
    }
  }
}
