import 'package:flutter/foundation.dart';

import '../../shared/api_client.dart';

/// Something of the panel that is loaded when it is shown and after each change,
/// but not every few seconds like a `Feed`.
class Loader<T> extends ChangeNotifier {
  Loader(this._load, {this.onRefused});

  final Future<T> Function() _load;
  final void Function(ApiError error)? onRefused;

  T? _data;
  ApiUnavailable? _failure;
  ApiError? _refusal;
  Future<void>? _loading;
  bool _again = false;
  bool _disposed = false;

  /// The last known, even if the last attempt failed.
  T? get data => _data;
  ApiUnavailable? get failure => _failure;
  ApiError? get refusal => _refusal;
  bool get loading => _loading != null;

  /// Completes, without errors, with something asked for from now on: an answer
  /// that was already on its way may not include the last change.
  Future<void> load() {
    if (_disposed) return Future.value();
    if (_loading case final loading?) {
      _again = true;
      return loading;
    }
    final loading = _loading = _run();
    notifyListeners();
    return loading;
  }

  Future<void> _run() async {
    do {
      _again = false;
      try {
        final data = await _load();
        if (_again) continue;
        _data = data;
        _failure = null;
        _refusal = null;
      } on ApiUnavailable catch (error) {
        _failure = error;
      } on ApiError catch (error) {
        _failure = null;
        _refusal = error;
        if (!_disposed) onRefused?.call(error);
      }
    } while (_again && !_disposed);
    _loading = null;
    notifyListeners();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
