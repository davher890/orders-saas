/// Tells which things are new since the last time, to call attention to them.
class Arrivals {
  Arrivals(this._now);

  /// How long something is marked as new.
  static const highlight = Duration(seconds: 20);

  final DateTime Function() _now;
  Set<String>? _known;
  final _since = <String, DateTime>{};

  /// Returns whether something has arrived. The first time, nothing is new.
  bool update(Set<String> ids) {
    final known = _known;
    _known = ids;
    _since.removeWhere((id, _) => !ids.contains(id));
    if (known == null) return false;
    final arrived = ids.difference(known);
    for (final id in arrived) {
      _since[id] = _now();
    }
    return arrived.isNotEmpty;
  }

  /// Something this person has put there: not news for them.
  void expect(String id) => _known?.add(id);

  /// Already attended to.
  void seen(String id) => _since.remove(id);

  bool isNew(String id) {
    final since = _since[id];
    return since != null && _now().difference(since) < highlight;
  }
}
