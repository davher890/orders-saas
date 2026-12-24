import 'dart:js_interop';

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
}
