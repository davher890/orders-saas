import '../../shared/currency.dart';
import '../models.dart';

/// How a day is going at one venue. See `GET /v1/manager/stats`.
class DayStats {
  DayStats.fromJson(Json json)
    : currency = Currency.fromJson(json['currency']),
      tables = json['tables'] as int,
      rejectedTables = json['rejected_tables'] as int,
      salesCents = json['sales_cents'] as int,
      units = json['units'] as int,
      cancelledUnits = json['cancelled_units'] as int,
      confirmTime = _seconds(json['confirm_seconds']),
      kitchenTime = _seconds(json['kitchen_seconds']),
      barTime = _seconds(json['bar_seconds']),
      hours = {
        for (final hour in json['hours'] as List)
          hour['hour'] as int: hour['sales_cents'] as int,
      },
      topProducts = [
        for (final product in json['top_products'] as List)
          (
            name: product['name'] as String,
            quantity: product['quantity'] as int,
            salesCents: product['sales_cents'] as int,
          ),
      ],
      weekAgoCents = json['week_ago']['sales_cents'] as int,
      now = switch (json['now']) {
        null => null,
        final now => (
          tables: now['tables'] as int,
          unconfirmed: now['unconfirmed'] as int,
          salesCents: now['sales_cents'] as int,
          onShift: now['on_shift'] as int,
          lateTasks: now['late_tasks'] as int,
        ),
      };

  final Currency currency;

  /// Closed that day, without the rejected ones.
  final int tables;
  final int rejectedTables;
  final int salesCents;
  final int units;
  final int cancelledUnits;

  /// Averages. Null if there is nothing to measure.
  final Duration? confirmTime;
  final Duration? kitchenTime;
  final Duration? barTime;

  /// Sales by the hour in Spain at which they were ordered.
  final Map<int, int> hours;
  final List<({String name, int quantity, int salesCents})> topProducts;

  /// Today, only until the same time.
  final int weekAgoCents;

  /// Only today.
  final ({
    int tables,
    int unconfirmed,
    int salesCents,
    int onShift,
    int lateTasks,
  })?
  now;

  int? get averageCents => tables == 0 ? null : (salesCents / tables).round();

  static Duration? _seconds(Object? value) =>
      value == null ? null : Duration(seconds: value as int);
}
