import 'dart:math';

import '../shared/currency.dart';
import 'models.dart';

/// What each one of a table has paid so far, noted by whoever charges them. Only on
/// this phone: neither the API nor the till knows about it.
class BillSplit {
  final List<Map<BillKey, int>> _parts = [];

  bool get isEmpty => _parts.isEmpty;
  int get parts => _parts.length;

  /// Of the last one that paid.
  int get lastCents => _parts.isEmpty ? 0 : _cents(_parts.last);

  int get paidCents => _parts.fold(0, (sum, part) => sum + _cents(part));

  static int _cents(Map<BillKey, int> part) => part.entries.fold(
    0,
    (sum, entry) => sum + entry.key.unitPriceCents * entry.value,
  );

  int _paid(BillKey key) =>
      _parts.fold(0, (sum, part) => sum + (part[key] ?? 0));

  /// The lines of the bill, with only the units that nobody has paid.
  List<BillLine> unpaid(TableDetail table) => [
    for (final line in table.billLines)
      if (line.quantity - _paid(line.key) case final left when left > 0)
        line.withQuantity(left),
  ];

  int unpaidCents(TableDetail table) =>
      unpaid(table).fold(0, (sum, line) => sum + line.totalCents);

  /// Paid for things that have been taken off the bill since.
  int refundCents(TableDetail table) =>
      max(0, paidCents + unpaidCents(table) - table.totalCents);

  /// [units] by line. Never more than what is left, whatever has changed meanwhile.
  void pay(TableDetail table, Map<BillKey, int> units) {
    final part = {
      for (final line in unpaid(table))
        if (min(units[line.key] ?? 0, line.quantity) case final count
            when count > 0)
          line.key: count,
    };
    if (part.isNotEmpty) _parts.add(part);
  }

  void undoLast() => _parts.removeLast();
}

/// [cents] among [people], without losing any: the first [more] pay [extra] more than
/// [each]. Everyone pays an amount that exists in [currency], unless [cents] itself
/// does not: then it is shared to the hundredth, because it has to add up.
({int each, int more, int extra}) shareOut(
  int cents,
  int people,
  Currency currency,
) {
  final smallest = currency.smallestCents;
  final extra = cents % smallest == 0 ? smallest : 1;
  final parts = cents ~/ extra;
  return (each: parts ~/ people * extra, more: parts % people, extra: extra);
}
