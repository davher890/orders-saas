import 'dart:async';

import 'package:flutter/foundation.dart';

import '../shared/api_client.dart';
import '../shared/key_value_store.dart';
import '../shared/language.dart';
import 'device.dart';
import 'staff_api.dart';

enum PushState {
  /// Not possible here, or the server does not send them: nothing is shown.
  hidden,

  /// An iPhone that has to open the app from the Home Screen.
  needsInstall,
  off,

  /// The person, or the phone, does not allow notifications.
  blocked,

  /// Wanted, but the server does not have this phone yet.
  pending,
  on,
}

enum PushProblem { offline, server, unsupported, failed }

enum PushTest {
  sent,
  notSent,
  tooMany,
  unavailable,

  /// The answer was lost, usually because the phone was locked, as it was asked to.
  /// Only the person knows whether it arrived.
  unknown,
}

/// Alerts with the phone locked, at one venue. The list of tasks never depends on
/// them. Enabled once, they stay so on this phone until it is turned off here or the
/// person signs out.
class PushAlerts extends ChangeNotifier {
  PushAlerts({
    required this._api,
    required this._device,
    required this._preferences,
    required this._now,
  }) {
    _device.onPushChanged = () => unawaited(_sync());
    language.addListener(_onLanguage);
  }

  /// Whether the person wants them on this phone.
  static const wantedKey = 'staff.push';

  /// Whether the card that offers them has been closed.
  static const closedKey = 'staff.push.closed';

  static const _yes = 'yes';

  /// Leaving never waits longer than this for the server.
  static const _patience = Duration(seconds: 3);
  static const _retryDelay = Duration(seconds: 30);

  /// The server waits this long before the test, to give time to lock the phone.
  static const testDelay = Duration(seconds: 5);

  /// On the way back, an answer that was waiting comes in this time.
  static const _answerPatience = Duration(seconds: 1);

  final StaffApi _api;
  final Device _device;
  final KeyValueStore _preferences;
  final DateTime Function() _now;

  String? _publicKey;
  PushPermission _permission = PushPermission.notAsked;
  bool _wanted = false;
  bool _closed = false;

  /// The one that the server has.
  PushAddress? _registered;
  PushProblem? _problem;
  PushTest? _tested;
  bool _enabling = false;
  bool _testing = false;

  /// To ignore the answer of an earlier test.
  int _testNumber = 0;
  DateTime? _testStarted;
  bool _leftDuringTest = false;
  Timer? _testPatience;
  bool _disposed = false;

  Future<void>? _syncing;
  bool _syncAgain = false;

  /// The server has not answered: trying again later may get it.
  bool _unfinished = false;
  DateTime? _triedAt;

  PushState get state {
    if (_publicKey == null) return PushState.hidden;
    return switch (_device.pushSupport) {
      PushSupport.none => PushState.hidden,
      PushSupport.needsInstall => PushState.needsInstall,
      PushSupport.available => switch (_permission) {
        PushPermission.denied => PushState.blocked,
        PushPermission.granted when _wanted =>
          _registered == null ? PushState.pending : PushState.on,
        _ => PushState.off,
      },
    };
  }

  /// Whether to offer them among the tasks.
  bool get showsCard => switch (state) {
    PushState.needsInstall || PushState.off || PushState.blocked => !_closed,
    // Only when the person is waiting for it.
    PushState.pending => _enabling || _problem != null,
    PushState.hidden || PushState.on => false,
  };

  bool get isIPhone => _device.isIPhone;

  /// Why they could not be enabled.
  PushProblem? get problem => _problem;
  bool get enabling => _enabling;
  bool get syncing => _syncing != null;
  bool get testing => _testing;

  /// How the last test went.
  PushTest? get tested => _tested;

  /// The server writes the alerts in the language that it was last told.
  void _onLanguage() {
    if (state case PushState.on || PushState.pending) unawaited(_sync());
  }

  Future<void> start() async {
    if (_device.pushSupport == PushSupport.none) return;
    _permission = _device.pushPermission;
    _wanted = await _read(wantedKey);
    _closed = await _read(closedKey);
    await _sync();
  }

  /// The app is no longer on the screen. A locked phone may stop everything here.
  void leave() {
    _testPatience?.cancel();
    if (_testing) _leftDuringTest = true;
  }

  /// The person is back: the permission may have changed in the settings.
  Future<void> check() async {
    _waitLessForTest();
    if (_disposed || _device.pushSupport == PushSupport.none) return;
    final before = _permission;
    _permission = _device.pushPermission;
    if (_permission != before) notifyListeners();
    if (_registered case final registered?) {
      final current = await _device.currentPush();
      if (_disposed || current == registered) return;
      _registered = null;
    }
    if (_wanted || _unfinished) await _sync();
  }

  /// To be called whenever the server answers something.
  void retry() {
    final triedAt = _triedAt;
    if (!_unfinished ||
        _enabling ||
        triedAt != null && _now().difference(triedAt) < _retryDelay) {
      return;
    }
    unawaited(_sync());
  }

  /// Asks for the permission and registers this phone. Call it straight from a tap.
  Future<void> enable() async {
    if (_enabling || state == PushState.hidden) return;
    // First of all: an iPhone only allows it as part of the tap.
    final asked = _device.askPushPermission();
    _enabling = true;
    _problem = null;
    _tested = null;
    notifyListeners();
    _permission = await asked;
    if (_disposed) return;
    if (_permission != PushPermission.notAsked) {
      // Also if refused: once allowed in the settings, there is nothing else to do.
      _wanted = true;
      await _write(wantedKey, true);
      if (_disposed) return;
      if (_permission == PushPermission.granted) {
        await _sync(fromTap: true);
        if (_disposed) return;
        if (_registered != null) {
          _closed = false;
          unawaited(_write(closedKey, false));
        }
      }
    }
    _enabling = false;
    notifyListeners();
  }

  /// On this phone, from every venue.
  Future<void> disable() async {
    _wanted = false;
    _problem = null;
    _tested = null;
    // They have just said no: there is no need to offer them again.
    _closed = true;
    notifyListeners();
    await remove();
    await _device.unsubscribeFromPush();
    await _write(wantedKey, false);
    await _write(closedKey, true);
  }

  void closeCard() {
    _closed = true;
    _problem = null;
    notifyListeners();
    unawaited(_write(closedKey, true));
  }

  /// What it says is about a moment ago, not about the next time it is opened.
  void dropTest() {
    if (_testing) return;
    _testNumber++;
    _tested = null;
  }

  Future<void> test() async {
    final registered = _registered;
    if (_testing || registered == null) return;
    final number = ++_testNumber;
    _testing = true;
    _tested = null;
    _testStarted = _now();
    _leftDuringTest = false;
    notifyListeners();
    PushTest result;
    try {
      result = await _api.testPush(registered.endpoint)
          ? PushTest.sent
          : PushTest.notSent;
    } on ApiUnavailable catch (error) {
      result = error.status == 429
          ? PushTest.tooMany
          : !error.reached && (_leftDuringTest || _untilTest <= Duration.zero)
          ? PushTest.unknown
          : PushTest.unavailable;
    } on ApiError {
      result = PushTest.notSent;
    }
    if (_disposed || number != _testNumber) return;
    _testPatience?.cancel();
    _testing = false;
    _tested = result;
    notifyListeners();
  }

  Duration get _untilTest => testDelay - _now().difference(_testStarted!);

  /// They come back because it has rung, or because it has not: the answer may take
  /// long, or never come. If it does, it still replaces this.
  void _waitLessForTest() {
    if (!_testing || !_leftDuringTest) return;
    final left = _untilTest;
    _testPatience?.cancel();
    _testPatience = Timer(
      (left.isNegative ? Duration.zero : left) + _answerPatience,
      () {
        if (!_testing) return;
        _testing = false;
        _tested = PushTest.unknown;
        notifyListeners();
      },
    );
  }

  /// Tells the server that this phone gets no more alerts of this venue. Never
  /// throws, and never takes long.
  Future<void> remove() async {
    try {
      await _remove().timeout(_patience);
    } catch (_) {
      // Without the address, the server finds out when it sends the next one.
    }
  }

  Future<void> _remove() async {
    if (_device.pushSupport != PushSupport.available) return;
    final address = _registered ?? await _device.currentPush();
    _registered = null;
    if (address != null) await _api.removePush(address.endpoint);
  }

  /// For whoever uses this phone next: nothing of the previous person stays.
  static Future<void> forget(Device device, KeyValueStore preferences) async {
    if (device.pushSupport == PushSupport.none) return;
    try {
      await device.unsubscribeFromPush().timeout(_patience);
    } catch (_) {
      // The server also drops the address when somebody else registers it.
    }
    for (final key in const [wantedKey, closedKey]) {
      try {
        await preferences.write(key, '');
      } catch (_) {}
    }
  }

  // ----------------------------------------------------------------------------

  /// Gets what is missing: the key, the address of this phone, and that the server
  /// knows it. One at a time.
  Future<void> _sync({bool fromTap = false}) async {
    if (_disposed) return;
    if (_syncing case final syncing?) {
      _syncAgain = true;
      await syncing;
      return;
    }
    _triedAt = _now();
    final syncing = _syncing = _runSync(fromTap);
    notifyListeners();
    await syncing;
  }

  Future<void> _runSync(bool fromTap) async {
    do {
      _syncAgain = false;
      final problem = await _register();
      if (_disposed) return;
      _unfinished =
          problem == PushProblem.offline || problem == PushProblem.server;
      // On its own, it tries again without bothering anybody.
      if (problem == null || fromTap || _enabling) _problem = problem;
    } while (_syncAgain);
    _syncing = null;
    notifyListeners();
  }

  Future<PushProblem?> _register() async {
    try {
      final key = _publicKey = await _api.pushKey();
      if (key == null || _device.pushSupport != PushSupport.available) {
        return null;
      }
      if (!_wanted) {
        // Left by somebody who did not sign out.
        await _device.unsubscribeFromPush();
        return null;
      }
      if (_permission != PushPermission.granted) return null;
      final address = await _device.subscribeToPush(key);
      if (_disposed || !_wanted) return null;
      if (address == null) return PushProblem.failed;
      await _api.registerPush(address, language.value);
      if (!_disposed && _wanted) _registered = address;
      return null;
    } on ApiUnavailable catch (error) {
      return error.reached ? PushProblem.server : PushProblem.offline;
    } on ApiError catch (error) {
      return error.code == 'invalid_request'
          ? PushProblem.unsupported
          : PushProblem.failed;
    }
  }

  Future<bool> _read(String key) async {
    try {
      return await _preferences.read(key) == _yes;
    } catch (_) {
      return false;
    }
  }

  Future<void> _write(String key, bool value) async {
    try {
      await _preferences.write(key, value ? _yes : '');
    } catch (_) {
      // It works until the app is closed.
    }
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _testPatience?.cancel();
    language.removeListener(_onLanguage);
    _device.onPushChanged = null;
    super.dispose();
  }
}
