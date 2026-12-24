import 'dart:async';

import 'package:flutter/foundation.dart';

import '../shared/api_client.dart';
import 'models.dart';

/// Something of the API that is loaded again every few seconds while it is on
/// screen. One request at a time, and slower while it fails.
class Feed<T extends Snapshot> extends ChangeNotifier {
  Feed(this._load, {required this._now, this.onLoaded, this.onRefused});

  static const interval = Duration(seconds: 5);
  static const retryDelays = [
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 20),
    Duration(seconds: 30),
  ];

  /// Data older than this is not shown as current.
  static const maxAge = Duration(seconds: 15);

  final Future<T> Function() _load;
  final DateTime Function() _now;
  final void Function(T data)? onLoaded;
  final void Function(ApiError error)? onRefused;

  T? _data;
  DateTime? _loadedAt;
  ApiUnavailable? _failure;
  ApiError? _refusal;
  bool _active = false;
  bool _loading = false;
  bool _disposed = false;
  int _failures = 0;
  int _version = 0;
  Timer? _timer;

  T? get data => _data;

  /// When [data] arrived, by the clock of this device.
  DateTime? get loadedAt => _loadedAt;

  /// Why the last attempt gave nothing. [data] is then the last known.
  ApiUnavailable? get failure => _failure;
  ApiError? get refusal => _refusal;
  bool get active => _active;
  bool get loading => _loading;

  bool get outdated {
    final loadedAt = _loadedAt;
    return loadedAt == null || _now().difference(loadedAt) > maxAge;
  }

  /// Time since [moment], by the clock of the server.
  Duration ageOf(DateTime moment) {
    final data = _data;
    final loadedAt = _loadedAt;
    if (data == null || loadedAt == null) return Duration.zero;
    final age =
        data.serverTime.difference(moment) + _now().difference(loadedAt);
    return age.isNegative ? Duration.zero : age;
  }

  set active(bool active) {
    if (active == _active || _disposed) return;
    _active = active;
    _timer?.cancel();
    _failures = 0;
    if (active) unawaited(refresh());
  }

  /// Loads now. If a request is already in progress, waits for that one.
  Future<void> refresh() async {
    if (_disposed || _loading) return;
    _timer?.cancel();
    _loading = true;
    notifyListeners();
    final version = _version;
    try {
      final data = await _load();
      // Asked before the last action finished: it may not include it.
      if (version == _version && !_disposed) {
        _data = data;
        _loadedAt = _now();
        _refusal = null;
        onLoaded?.call(data);
      }
      _failure = null;
      _failures = 0;
    } on ApiUnavailable catch (error) {
      _failure = error;
      _failures++;
    } on ApiError catch (error) {
      if (version == _version && !_disposed) {
        _refusal = error;
        _failure = null;
        onRefused?.call(error);
      }
    } finally {
      _loading = false;
    }
    if (_disposed) return;
    if (_active) {
      if (version != _version) {
        unawaited(refresh());
        return;
      }
      _timer = Timer(
        _failures == 0
            ? interval
            : retryDelays[(_failures - 1).clamp(0, retryDelays.length - 1)],
        () => unawaited(refresh()),
      );
    }
    notifyListeners();
  }

  /// Shows at once the result of an action.
  void update(T Function(T data) change) {
    final data = _data;
    if (data == null || _disposed) return;
    _version++;
    _data = change(data);
    notifyListeners();
  }

  /// An action has changed something: what is on its way may be older.
  void invalidate() {
    _version++;
    if (_active) unawaited(refresh());
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
