import '../shared/item_status.dart';
import '../shared/payment_method.dart';

export '../shared/item_status.dart';
export '../shared/payment_method.dart';

/// The shared order of a table: `SessionView` in the API contract.
class SessionView {
  SessionView({
    required this.status,
    required this.paymentMethod,
    required this.items,
    required this.totalCents,
  });

  factory SessionView.fromJson(Map<String, dynamic> json) => SessionView(
    status: json['session']['status'] as String,
    paymentMethod: PaymentMethod.fromJson(json['session']['payment_method']),
    items: [
      for (final item in json['items'] as List)
        SessionItem.fromJson(item as Map<String, dynamic>),
    ],
    totalCents: json['total_cents'] as int,
  );

  final String status;

  /// Null until they ask for the bill.
  final PaymentMethod? paymentMethod;
  final List<SessionItem> items;
  final int totalCents;

  /// Nobody has confirmed the first order yet, so nothing is being prepared.
  bool get isPending => status == 'pending';
  bool get isClosed => status == 'closed';
  bool get billRequested => status == 'bill_requested';
  bool get canRequestBill => status == 'open' && totalCents > 0;
}

class SessionItem {
  SessionItem({
    required this.id,
    required this.name,
    required this.quantity,
    required this.unitPriceCents,
    required this.status,
    required this.options,
    required this.notes,
    required this.mine,
  });

  factory SessionItem.fromJson(Map<String, dynamic> json) => SessionItem(
    id: json['id'] as String,
    name: json['name']['es'] as String,
    quantity: json['quantity'] as int,
    unitPriceCents: json['unit_price_cents'] as int,
    status: ItemStatus.values.byName(json['status'] as String),
    options: [
      for (final option in json['options'] as List) option['name'] as String,
    ],
    notes: json['notes'] as String?,
    mine: json['mine'] as bool,
  );

  final String id;
  final String name;
  final int quantity;
  final int unitPriceCents;
  final ItemStatus status;
  final List<String> options;
  final String? notes;
  final bool mine;

  int get totalCents => unitPriceCents * quantity;
}
