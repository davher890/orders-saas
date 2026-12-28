import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../shared/api_client.dart';
import '../../shared/currency.dart';
import 'days.dart';
import 'manager_models.dart';

/// The tables closed on one day, page by page.
class OrderHistory extends ChangeNotifier {
  OrderHistory(this._load, {this.onRefused});

  final Future<HistoryPage> Function(String day, {String? cursor}) _load;
  final void Function(ApiError error)? onRefused;

  DateTime? _day;
  List<OrderSession>? _sessions;
  Currency _currency = Currency.eur;
  String? _cursor;
  bool _loading = false;
  Exception? _problem;
  bool _disposed = false;

  /// Changes with the day, so that a late answer does not mix two of them.
  int _epoch = 0;

  DateTime? get day => _day;

  /// Null until the first page of [day] arrives.
  List<OrderSession>? get sessions => _sessions;

  /// Of all of them: nothing is converted when the venue changes it.
  Currency get currency => _currency;
  bool get hasMore => _cursor != null;
  bool get loading => _loading;

  String _search = '';

  /// Part of the name of a table. The API does not search, so the rest of the day is
  /// loaded: otherwise, one that is there could seem not to be.
  String get search => _search;
  set search(String search) {
    if (search == _search) return;
    _search = search;
    notifyListeners();
    unawaited(_loadRest());
  }

  bool get searching => _search.trim().isNotEmpty;

  /// Those of [sessions] whose table is the one looked for.
  List<OrderSession>? get found {
    final sessions = _sessions;
    if (sessions == null || !searching) return sessions;
    final wanted = _search.trim().toLowerCase();
    return [
      for (final session in sessions)
        if (session.tableLabel.toLowerCase().contains(wanted)) session,
    ];
  }

  Future<void> _loadRest() async {
    while (!_disposed &&
        searching &&
        hasMore &&
        !_loading &&
        _problem == null) {
      await _fetch();
    }
  }

  /// [ApiUnavailable] or [ApiError].
  Exception? get problem => _problem;

  /// Starts again from the first page.
  Future<void> show(DateTime day) {
    if (day != _day) _sessions = null;
    _day = day;
    _cursor = null;
    _epoch++;
    return _fetch().then((_) => _loadRest());
  }

  Future<void> loadMore() async {
    if (_loading || _day == null) return;
    await _fetch();
    await _loadRest();
  }

  /// After a failure: the same page again.
  Future<void> retry() => loadMore();

  Future<void> _fetch() async {
    final epoch = _epoch;
    final cursor = _cursor;
    _loading = true;
    _problem = null;
    notifyListeners();
    try {
      final page = await _load(dayCode(_day!), cursor: cursor);
      if (epoch != _epoch) return;
      final before = cursor == null ? const <OrderSession>[] : _sessions!;
      final known = {for (final session in before) session.id};
      _sessions = [
        ...before,
        ...page.sessions.where((session) => !known.contains(session.id)),
      ];
      _currency = page.currency;
      _cursor = page.nextCursor;
    } on ApiUnavailable catch (error) {
      if (epoch == _epoch) _problem = error;
    } on ApiError catch (error) {
      if (epoch != _epoch) return;
      _problem = error;
      if (!_disposed) onRefused?.call(error);
    } finally {
      if (epoch == _epoch) {
        _loading = false;
        notifyListeners();
      }
    }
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
