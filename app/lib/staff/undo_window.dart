import 'dart:async';

class _Batch {
  _Batch(this.ids, this.timer);

  final Set<String> ids;
  final Timer timer;
}

/// Holds what the API cannot undo for a few seconds before sending it, so that
/// it can still be undone here. Used by "Listo" and "Entregado".
class UndoWindow {
  UndoWindow({
    required this._now,
    required this._send,
    required this._onChanged,
  });

  static const duration = Duration(seconds: 5);

  /// The button changes under the finger. A second tap this soon is a double
  /// tap, not a decision.
  static const _doubleTap = Duration(milliseconds: 600);

  final DateTime Function() _now;

  /// Must never fail: it explains its own problems.
  final Future<void> Function(List<String> ids) _send;
  final void Function() _onChanged;

  final _batches = <_Batch>[];
  final _lastTap = <String, DateTime>{};
  final _inFlight = <Future<void>>{};

  /// Whether it can still be undone: the API does not know about it yet.
  bool holds(String id) => _batches.any((batch) => batch.ids.contains(id));

  Set<String> get held => {for (final batch in _batches) ...batch.ids};

  /// Removes what was tapped an instant ago and remembers this tap.
  List<String> tap(Iterable<String> ids) {
    final now = _now();
    final accepted = [
      for (final id in ids)
        if (_lastTap[id] == null || now.difference(_lastTap[id]!) >= _doubleTap)
          id,
    ];
    for (final id in accepted) {
      _lastTap[id] = now;
    }
    return accepted;
  }

  /// Sends [ids] after [duration]. Returns the ones it has taken.
  List<String> hold(Iterable<String> ids) {
    final accepted = tap(ids.where((id) => !holds(id)));
    if (accepted.isEmpty) return accepted;
    late final _Batch batch;
    batch = _Batch(accepted.toSet(), Timer(duration, () => _release(batch)));
    _batches.add(batch);
    _onChanged();
    return accepted;
  }

  void undo(Iterable<String> ids) {
    final accepted = tap(ids.where(holds));
    if (accepted.isEmpty) return;
    for (final batch in [..._batches]) {
      batch.ids.removeAll(accepted);
      if (batch.ids.isEmpty) {
        batch.timer.cancel();
        _batches.remove(batch);
      }
    }
    _onChanged();
  }

  /// Sends now what could still be undone. Completes, without errors, when
  /// nothing is on its way.
  Future<void> flush() async {
    for (final batch in [..._batches]) {
      _release(batch);
    }
    await Future.wait([
      for (final request in _inFlight) request.then((_) {}, onError: (_) {}),
    ]);
  }

  void _release(_Batch batch) {
    batch.timer.cancel();
    _batches.remove(batch);
    unawaited(track(_send([...batch.ids])));
  }

  /// Makes [flush] wait for [request] too.
  Future<void> track(Future<void> request) async {
    _inFlight.add(request);
    try {
      await request;
    } finally {
      _inFlight.remove(request);
    }
  }
}
