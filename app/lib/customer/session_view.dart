import '../shared/currency.dart';
import '../shared/item_status.dart';
import '../shared/language.dart';
import '../shared/payment_method.dart';
import 'menu.dart';

export '../shared/item_status.dart';
export '../shared/payment_method.dart';

/// The shared order of a table: `SessionView` in the API contract.
class SessionView {
  SessionView({
    required this.tableLabel,
    required this.currency,
    required this.status,
    required this.paymentMethod,
    required this.items,
    required this.totalCents,
  });

  factory SessionView.fromJson(Map<String, dynamic> json) => SessionView(
    tableLabel: json['session']['table_label'] as String,
    currency: Currency.fromJson(json['session']['currency']),
    status: json['session']['status'] as String,
    paymentMethod: PaymentMethod.fromJson(json['session']['payment_method']),
    items: [
      for (final item in json['items'] as List)
        SessionItem.fromJson(item as Map<String, dynamic>),
    ],
    totalCents: json['total_cents'] as int,
  );

  final String tableLabel;
  final Currency currency;
  final String status;

  /// Null until they ask for the bill.
  final PaymentMethod? paymentMethod;
  final List<SessionItem> items;
  final int totalCents;

  /// Nobody has confirmed the first order yet, so nothing is being prepared.
  bool get isPending => status == 'pending';
  bool get isClosed => status == 'closed';
  bool get billRequested => status == 'bill_requested';

  /// The drinks of the last order with any that was made from this phone.
  List<SessionItem> get lastRound {
    final drinks = [
      for (final item in items)
        if (item.mine && item.isDrink && item.status != ItemStatus.cancelled)
          item,
    ];
    return [
      for (final item in drinks)
        if (item.orderId == drinks.last.orderId) item,
    ];
  }

  bool get canRequestBill => status == 'open' && totalCents > 0;
}

class SessionItem {
  SessionItem({
    required this.id,
    required this.orderId,
    required this.productId,
    required this.isDrink,
    required this.names,
    required this.quantity,
    required this.unitPriceCents,
    required this.status,
    required this.optionNames,
    required this.notes,
    required this.mine,
  });

  factory SessionItem.fromJson(Map<String, dynamic> json) => SessionItem(
    id: json['id'] as String,
    orderId: json['order_id'] as String,
    productId: json['product_id'] as String,
    isDrink: json['category'] == 'drink',
    names: LocalText.fromJson(json['name']),
    quantity: json['quantity'] as int,
    unitPriceCents: json['unit_price_cents'] as int,
    status: ItemStatus.values.byName(json['status'] as String),
    optionNames: [
      for (final option in json['options'] as List)
        (group: option['group_name'] as String, name: option['name'] as String),
    ],
    notes: json['notes'] as String?,
    mine: json['mine'] as bool,
  );

  final String id;
  final String orderId;
  final String productId;
  final bool isDrink;
  final LocalText names;
  String get name => names.shown;
  final int quantity;
  final int unitPriceCents;
  final ItemStatus status;
  final List<OptionName> optionNames;
  final String? notes;
  final bool mine;

  /// The names of the chosen options. An order keeps them only in Spanish: in
  /// English they are those of the [product], if it still has them.
  List<String> optionsWith(Product? product) {
    final options = product?.optionsOf(optionNames);
    return [
      for (final (index, option) in optionNames.indexed)
        options?[index]?.name ?? option.name,
    ];
  }

  int get totalCents => unitPriceCents * quantity;
}
