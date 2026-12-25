/// How a table wants to pay. The waiter charges it: nothing is paid in the app.
enum PaymentMethod {
  card('Con tarjeta'),
  cash('En efectivo');

  const PaymentMethod(this.label);
  final String label;

  static PaymentMethod? fromJson(Object? json) =>
      values.where((method) => method.name == json).firstOrNull;
}
