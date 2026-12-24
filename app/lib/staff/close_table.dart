import 'package:flutter/foundation.dart';

import '../shared/api_client.dart';
import 'models.dart';

/// Closing a table. Only what the person has seen is ever sent to be cancelled. If
/// there is something else unserved, the API refuses and says what, and the new
/// list has to be accepted too.
class CloseTableFlow extends ChangeNotifier {
  /// [unserved] is what is known when it starts, and does not change by itself.
  CloseTableFlow(this._close, {required this._unserved});

  final Future<void> Function(List<String> cancelItemIds) _close;

  List<UnservedItem> _unserved;
  bool _listChanged = false;
  bool _sending = false;
  bool _done = false;
  bool _disposed = false;
  Exception? _problem;

  /// What will be cancelled: always what is on screen.
  List<UnservedItem> get unserved => _unserved;

  /// It is not the list that was accepted.
  bool get listChanged => _listChanged;
  bool get sending => _sending;
  bool get done => _done;

  /// [ApiUnavailable] or [ApiError].
  Exception? get problem => _problem;

  Future<void> submit() async {
    if (_sending || _done) return;
    _sending = true;
    _problem = null;
    notifyListeners();
    final accepted = [for (final item in _unserved) item.id];
    try {
      await _close(accepted);
      _done = true;
    } on ApiUnavailable catch (error) {
      _problem = error;
    } on ApiError catch (error) {
      final unserved = _parseUnserved(error);
      if (unserved == null) {
        _problem = error;
      } else {
        _listChanged = accepted.isNotEmpty;
        _unserved = unserved;
      }
    }
    _sending = false;
    if (!_disposed) notifyListeners();
  }

  List<UnservedItem>? _parseUnserved(ApiError error) {
    if (error.code != 'unserved_items') return null;
    try {
      final items = [
        for (final item in error.body['items'] as List)
          UnservedItem.fromJson(item as Json),
      ];
      return items.isEmpty ? null : items;
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
