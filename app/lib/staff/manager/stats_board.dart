import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../shared/api_client.dart';
import '../models.dart';
import 'day_stats.dart';
import 'days.dart';

/// One day at every venue that somebody manages. Each one is asked for on its own, so
/// that the API checks them all and one that fails does not hide the rest.
class StatsBoard extends ChangeNotifier {
  StatsBoard(
    this._load, {
    required this.home,
    required this._managed,
    this.onRefused,
  }) : _selected = home;

  static const refreshEvery = Duration(minutes: 1);

  final Future<DayStats> Function(String merchantId, String day) _load;

  /// The venue whose panel is open.
  final String home;
  final List<Merchant> Function() _managed;

  /// The one of [home] was refused.
  final void Function(ApiError error)? onRefused;

  DateTime? _day;
  String _selected;
  final _stats = <String, DayStats>{};
  final _problems = <String, Exception>{};
  Timer? _timer;
  bool _loading = false;
  bool _disposed = false;

  /// Changes with the day, so that a late answer does not mix two of them.
  int _epoch = 0;

  bool get loading => _loading;

  /// Those still managed, in the order of the account.
  List<Merchant> get merchants => [
    for (final merchant in _managed())
      // The role changed after the list was loaded.
      if (_problems[merchant.id] is! ApiError || merchant.id == home) merchant,
  ];

  DayStats? of(String merchantId) => _stats[merchantId];
  Exception? problemOf(String merchantId) => _problems[merchantId];

  /// The one shown in detail.
  Merchant? get selected {
    final all = merchants;
    return all.where((merchant) => merchant.id == _selected).firstOrNull ??
        all.firstOrNull;
  }

  void select(String merchantId) {
    _selected = merchantId;
    notifyListeners();
  }

  /// Loads [day], and again every minute if [live].
  Future<void> show(DateTime day, {required bool live}) {
    if (day != _day) {
      _stats.clear();
      _problems.clear();
    }
    _day = day;
    _timer?.cancel();
    _timer = live ? Timer.periodic(refreshEvery, (_) => reload()) : null;
    return reload();
  }

  void pause() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> reload() async {
    final day = _day;
    if (day == null || _disposed) return;
    final epoch = ++_epoch;
    _loading = true;
    notifyListeners();
    await Future.wait([
      for (final merchant in _managed()) _loadOne(merchant.id, day, epoch),
    ]);
    if (epoch != _epoch) return;
    _loading = false;
    notifyListeners();
  }

  Future<void> _loadOne(String id, DateTime day, int epoch) async {
    try {
      final stats = await _load(id, dayCode(day));
      if (epoch != _epoch) return;
      _stats[id] = stats;
      _problems.remove(id);
    } on ApiUnavailable catch (error) {
      if (epoch != _epoch) return;
      _problems[id] = error;
    } on ApiError catch (error) {
      if (epoch != _epoch) return;
      _stats.remove(id);
      _problems[id] = error;
      if (id == home && !_disposed) onRefused?.call(error);
    }
    // One by one: the slowest does not hold up the others.
    notifyListeners();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    _timer?.cancel();
    super.dispose();
  }
}
