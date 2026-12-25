import 'dart:async';

import 'package:flutter/foundation.dart';

import '../shared/api_client.dart';
import '../shared/item_status.dart';
import 'actions.dart';
import 'arrivals.dart';
import 'feed.dart';
import 'models.dart';
import 'staff_api.dart';
import 'undo_window.dart';

enum ItemPhase {
  pending,
  starting,
  preparing,

  /// Marked as ready here, and still possible to undo: the API does not know.
  undoable,
  sendingReady,
  ready,
}

/// The items of one order for one station.
class Ticket {
  const Ticket(this.orderId, this.items);

  final String orderId;
  final List<StationItem> items;

  String get tableLabel => items.first.tableLabel;
  DateTime get arrivedAt => items.first.arrivedAt;
  List<String> get itemIds => [for (final item in items) item.id];
}

/// What the kitchen or the bar has to prepare.
class StationQueue extends ChangeNotifier {
  StationQueue({
    required this.station,
    required this._api,
    required this._actions,
    required this._now,
    required void Function(ApiError error) onRefused,
    required this._onArrival,
  }) {
    feed = Feed(
      () => _api.stationItems(station),
      now: _now,
      onLoaded: _onLoaded,
      onRefused: onRefused,
    )..addListener(notifyListeners);
  }

  final Station station;
  final StaffApi _api;
  final StaffActions _actions;
  final DateTime Function() _now;
  final VoidCallback _onArrival;
  late final Feed<StationItems> feed;
  late final _arrivals = Arrivals(_now);

  /// "Ready" sends a waiter to the bar, and the API cannot take it back.
  late final _undo = UndoWindow(
    now: _now,
    send: _sendReady,
    onChanged: notifyListeners,
  );
  final _starting = <String>{};
  final _sending = <String>{};

  /// Those whose last attempt had no answer.
  final _unsent = <String>{};
  bool get hasUnsent =>
      _items(_unsent).any((item) => item.status != ItemStatus.ready);
  bool _disposed = false;

  void _onLoaded(StationItems data) {
    final orders = {
      for (final item in data.items)
        if (item.status != ItemStatus.ready) item.orderId,
    };
    if (_arrivals.update(orders)) _onArrival();
    _actions.dropSettled();
  }

  bool isNew(Ticket ticket) => _arrivals.isNew(ticket.orderId);

  ItemPhase phaseOf(StationItem item) {
    if (item.status == ItemStatus.ready) return ItemPhase.ready;
    if (_sending.contains(item.id)) return ItemPhase.sendingReady;
    if (_undo.holds(item.id)) return ItemPhase.undoable;
    if (_starting.contains(item.id)) return ItemPhase.starting;
    return item.status == ItemStatus.preparing
        ? ItemPhase.preparing
        : ItemPhase.pending;
  }

  /// Still to be prepared, oldest first.
  List<Ticket> get toPrepare =>
      _tickets((item) => item.status != ItemStatus.ready);

  /// Waiting for a waiter to collect them.
  List<Ticket> get toCollect =>
      _tickets((item) => item.status == ItemStatus.ready);

  List<Ticket> _tickets(bool Function(StationItem) test) {
    final orders = <String, List<StationItem>>{};
    for (final item in feed.data?.items ?? const <StationItem>[]) {
      if (test(item)) (orders[item.orderId] ??= []).add(item);
    }
    return [
      for (final MapEntry(:key, :value) in orders.entries) Ticket(key, value),
    ];
  }

  Iterable<StationItem> _items(Iterable<String> ids) =>
      feed.data?.items.where((item) => ids.contains(item.id)) ?? const [];

  /// Those [items] that were not tapped an instant ago. They are no longer news.
  List<String> _tap(Iterable<StationItem> items) =>
      _seen(_undo.tap([for (final item in items) item.id]));

  List<String> _seen(List<String> ids) {
    for (final item in _items(ids)) {
      _arrivals.seen(item.orderId);
    }
    return ids;
  }

  Future<void> start(List<String> ids) async {
    final accepted = _tap(
      _items(ids).where((item) => phaseOf(item) == ItemPhase.pending),
    );
    if (accepted.isNotEmpty) await _undo.track(_sendStart(accepted));
  }

  Future<void> _sendStart(List<String> ids) async {
    final what = _describe(ids);
    await _actions.run(
      'start:${ids.join()}',
      () async {
        _starting.addAll(ids);
        notifyListeners();
        try {
          _apply(await _api.start(ids));
        } finally {
          _starting.removeAll(ids);
          notifyListeners();
        }
      },
      failure: 'empezar $what',
      onRefused: _refusal,
      settled: () =>
          _items(ids).every((item) => item.status != ItemStatus.pending),
    );
  }

  /// Marks as ready what is pending or being prepared, once it can no longer be
  /// undone.
  void ready(List<String> ids) {
    if (_disposed) return;
    _seen(
      _undo.hold([
        for (final item in _items(ids))
          if (phaseOf(item) case ItemPhase.pending || ItemPhase.preparing)
            item.id,
      ]),
    );
    notifyListeners();
  }

  void undo(List<String> ids) => _undo.undo(ids);

  /// Sends now what could still be undone. Completes when nothing is on its way.
  Future<void> flush() => _undo.flush();

  Future<void> _sendReady(List<String> ids) async {
    final what = _describe(ids);
    await _actions.run(
      'ready:${ids.join()}',
      () async {
        _sending.addAll(ids);
        _unsent.removeAll(ids);
        notifyListeners();
        try {
          _apply(await _api.ready(ids));
        } on ApiUnavailable {
          _unsent.addAll(ids);
          rethrow;
        } finally {
          _sending.removeAll(ids);
          notifyListeners();
        }
      },
      failure: 'marcar como listo $what',
      onRefused: _refusal,
      settled: () =>
          _items(ids).every((item) => item.status == ItemStatus.ready),
    );
  }

  void _apply(Map<String, ItemStatus> statuses) {
    final cancelled = [
      for (final MapEntry(:key, :value) in statuses.entries)
        if (value == ItemStatus.cancelled) key,
    ];
    if (cancelled.isNotEmpty) {
      _actions.show(
        'cancelled:${cancelled.join()}',
        ActionNotice(
          kind: NoticeKind.info,
          title: 'Ya no hace falta',
          body: 'Se ha cancelado ${_describe(cancelled)}.',
        ),
      );
    }
    feed.update((data) => data.applying(statuses));
  }

  /// `Terraza 1: 2 × Café, 1 × Agua`.
  String _describe(List<String> ids) {
    final items = _items(ids).toList();
    if (items.isEmpty) return 'el pedido';
    return '${items.first.tableLabel}: '
        '${[for (final item in items) '${item.quantity} × ${item.name}'].join(', ')}';
  }

  ActionNotice? _refusal(ApiError error) => switch (error.code) {
    'item_not_found' => const ActionNotice(
      kind: NoticeKind.info,
      title: 'La cola ha cambiado',
      body: 'Alguno de esos artículos ya no está. Revisa el pedido.',
    ),
    'forbidden' => const ActionNotice(
      kind: NoticeKind.problem,
      title: 'Tu usuario no puede preparar esto',
      body: 'Pide al encargado que revise tu puesto.',
    ),
    _ => null,
  };

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    // Without waiting: the requests go on by themselves.
    unawaited(flush());
    _disposed = true;
    feed.dispose();
    super.dispose();
  }
}
