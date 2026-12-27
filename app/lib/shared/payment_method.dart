import 'language.dart';

/// How a table wants to pay. The waiter charges it: nothing is paid in the app.
enum PaymentMethod {
  card,
  cash;

  String get label => switch (this) {
    card => tr('Con tarjeta', 'By card'),
    cash => tr('En efectivo', 'In cash'),
  };

  static PaymentMethod? fromJson(Object? json) =>
      values.where((method) => method.name == json).firstOrNull;
}
