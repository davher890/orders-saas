import 'dart:convert';

import '../shared/currency.dart';
import '../shared/ids.dart';
import '../shared/key_value_store.dart';
import '../shared/language.dart';

export '../shared/ids.dart' show newUuid;
export '../shared/key_value_store.dart';

/// A product in the cart. The name, options and price are those the customer
/// last saw, to be able to tell what changed when the menu does.
class CartLine {
  const CartLine({
    required this.id,
    required this.productId,
    required this.optionIds,
    required this.quantity,
    required this.notes,
    required this.name,
    required this.optionNames,
    required this.unitPriceCents,
    required this.currency,
  });

  factory CartLine.fromJson(Map<String, dynamic> json) => CartLine(
    id: json['id'] as String,
    productId: json['product_id'] as String,
    optionIds: (json['option_ids'] as List).cast<String>().toSet(),
    quantity: json['quantity'] as int,
    notes: json['notes'] as String?,
    name: json['name'] as String,
    optionNames: (json['option_names'] as List).cast<String>(),
    unitPriceCents: json['unit_price_cents'] as int,
    currency: Currency.fromJson(json['currency']),
  );

  final String id;
  final String productId;
  final Set<String> optionIds;
  final int quantity;
  final String? notes;
  final String name;
  final List<String> optionNames;
  final int unitPriceCents;

  /// The one of [unitPriceCents]. The venue may have another one now.
  final Currency currency;

  CartLine copyWith({int? quantity, int? unitPriceCents, Currency? currency}) =>
      CartLine(
        id: id,
        productId: productId,
        optionIds: optionIds,
        quantity: quantity ?? this.quantity,
        notes: notes,
        name: name,
        optionNames: optionNames,
        unitPriceCents: unitPriceCents ?? this.unitPriceCents,
        currency: currency ?? this.currency,
      );

  bool isSameAs(CartLine other) =>
      productId == other.productId &&
      notes == other.notes &&
      optionIds.length == other.optionIds.length &&
      optionIds.containsAll(other.optionIds);

  Map<String, dynamic> toJson() => {
    'id': id,
    'product_id': productId,
    'option_ids': optionIds.toList(),
    'quantity': quantity,
    'notes': notes,
    'name': name,
    'option_names': optionNames,
    'unit_price_cents': unitPriceCents,
    'currency': currency.code,
  };
}

/// An order whose outcome is unknown. It keeps the token it was first sent with:
/// only that token gets the original order back when retrying.
class PendingOrder {
  const PendingOrder({
    required this.id,
    required this.token,
    required this.body,
    required this.confirmedAt,
  });

  factory PendingOrder.fromJson(Map<String, dynamic> json) => PendingOrder(
    id: json['id'] as String,
    token: json['token'] as String,
    body: json['body'] as String,
    confirmedAt: DateTime.fromMillisecondsSinceEpoch(
      json['confirmed_at'] as int,
    ),
  );

  /// The `client_request_id`.
  final String id;
  final String token;

  /// The exact JSON to send.
  final String body;

  /// Last time the customer asked for it to be sent.
  final DateTime confirmedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'token': token,
    'body': body,
    'confirmed_at': confirmedAt.millisecondsSinceEpoch,
  };
}

/// Everything this phone remembers about one QR.
class SavedState {
  const SavedState({
    this.token,
    this.cart = const [],
    this.pending,
    this.joined = false,
    this.closed = false,
    this.reviewUrl,
  });

  factory SavedState.fromJson(Map<String, dynamic> json) => SavedState(
    token: json['token'] as String?,
    cart: [
      for (final line in json['cart'] as List)
        CartLine.fromJson(line as Map<String, dynamic>),
    ],
    pending: json['pending'] == null
        ? null
        : PendingOrder.fromJson(json['pending'] as Map<String, dynamic>),
    joined: json['joined'] as bool,
    closed: json['closed'] as bool,
    reviewUrl: json['review_url'] as String?,
  );

  final String? token;
  final List<CartLine> cart;
  final PendingOrder? pending;

  /// Whether [token] belongs to a session.
  final bool joined;

  /// Whether the last session of this phone at this table was closed.
  final bool closed;

  /// Where to review the venue of that session. Null if it does not ask for it.
  final String? reviewUrl;

  SavedState copyWith({
    String? token,
    List<CartLine>? cart,
    PendingOrder? Function()? pending,
    bool? joined,
    bool? closed,
    String? Function()? reviewUrl,
  }) => SavedState(
    token: token ?? this.token,
    cart: cart ?? this.cart,
    pending: pending == null ? this.pending : pending(),
    joined: joined ?? this.joined,
    closed: closed ?? this.closed,
    reviewUrl: reviewUrl == null ? this.reviewUrl : reviewUrl(),
  );

  Map<String, dynamic> toJson() => {
    'token': token,
    'cart': [for (final line in cart) line.toJson()],
    'pending': pending?.toJson(),
    'joined': joined,
    'closed': closed,
    'review_url': reviewUrl,
  };
}

/// Saves one [SavedState] per QR, as a single value so it is never half written.
class SavedStateRepository {
  SavedStateRepository(this._store, String qrToken)
    : _key = 'customer.v1.$qrToken';

  final KeyValueStore _store;
  final String _key;

  Future<SavedState> load() async {
    final text = await _store.read(_key);
    if (text == null) return const SavedState();
    try {
      return SavedState.fromJson(jsonDecode(text) as Map<String, dynamic>);
    } catch (_) {
      return const SavedState();
    }
  }

  Future<void> save(SavedState state) =>
      _store.write(_key, jsonEncode(state.toJson()));
}

const _languageKey = 'customer.v1.language';

/// The language chosen on this phone, for every venue. Null if none was, or if the
/// browser does not let the page save anything.
Future<Language?> readLanguage(KeyValueStore store) async {
  try {
    return Language.values.asNameMap()[await store.read(_languageKey)];
  } catch (_) {
    return null;
  }
}

Future<void> writeLanguage(KeyValueStore store, Language language) async {
  try {
    await store.write(_languageKey, language.name);
  } catch (_) {
    // It will have to be chosen again next time.
  }
}

/// Who has the phone in another language of Spain gets Spanish, and the rest English.
Language languageFor(String languageCode) =>
    const {'es', 'ca', 'eu', 'gl'}.contains(languageCode)
    ? Language.es
    : Language.en;

/// 32 random bytes in base64url without padding: 43 characters.
String newGuestToken() => base64UrlEncode(randomBytes(32)).replaceAll('=', '');
