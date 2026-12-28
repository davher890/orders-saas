import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:orders_app/customer/customer_api.dart';
import 'package:orders_app/customer/customer_controller.dart';
import 'package:orders_app/customer/saved_state.dart';
import 'package:orders_app/shared/api_client.dart';

const qrToken = 'a0000000-0000-4000-8000-000000000001';
const storageKey = 'customer.v1.$qrToken';

/// localStorage of one phone: pass the same one again to simulate a reload.
class FakeStore implements KeyValueStore {
  FakeStore(this.events);

  final List<String> events;
  final values = <String, String>{};
  bool blocked = false;

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    // The browser throws a DOMException, which is not a Dart Exception.
    if (blocked) throw StateError('blocked');
    values[key] = value;
    events.add('save');
  }

  Map<String, dynamic> get saved =>
      jsonDecode(values[storageKey]!) as Map<String, dynamic>;
}

typedef Reply = FutureOr<http.Response> Function();

/// An API with scripted replies.
class FakeServer {
  final events = <String>[];
  late final store = FakeStore(events);

  /// Bodies and keys of the orders, in the order they arrived.
  final orders = <String>[];
  final orderTokens = <String>[];
  final sessionTokens = <String>[];
  final menuRequests = <Uri>[];

  /// Replies to the next orders. Once empty, they are accepted.
  final orderReplies = <Reply>[];
  Reply menu = () => json(menuJson());
  Reply session = () => json(viewJson());
  Reply join = () => json(viewJson());
  Reply bill = () => json(viewJson(status: 'bill_requested', payment: 'card'));
  final bills = <String>[];

  late final http.Client client = MockClient((request) async {
    final path = request.url.path;
    if (path.endsWith('/menu')) {
      menuRequests.add(request.url);
      return menu();
    }
    final token = request.headers['Authorization']!.substring(7);
    if (path.endsWith('/orders')) {
      events.add('order');
      orders.add(request.body);
      orderTokens.add(token);
      return orderReplies.isEmpty ? accepted() : orderReplies.removeAt(0)();
    }
    if (path.endsWith('/join')) return join();
    if (path.endsWith('/session/bill')) {
      bills.add(request.body);
      return bill();
    }
    sessionTokens.add(token);
    return session();
  });

  CustomerApi get api => CustomerApi(ApiClient(client: client));

  CustomerController controller({DateTime Function()? now}) =>
      CustomerController(qrToken: qrToken, api: api, store: store, now: now);

  List<Object?> get requestIds => [
    for (final body in orders) (jsonDecode(body) as Map)['client_request_id'],
  ];
}

http.Response json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json'},
);

http.Response apiError(int status, String code, [Map<String, Object?>? more]) =>
    json({'error': code, ...?more}, status);

http.Response accepted() =>
    json({'order_id': 'order-1', 'view': viewJson()}, 201);

Never offline() => throw http.ClientException('offline');

/// What the merchant has translated.
const _english = {
  'Bebidas': 'Drinks',
  'Café': 'Coffee',
  'Tipo': 'Type',
  'Con leche': 'With milk',
};

Map<String, Object?> _name(String es) => {'es': es, 'en': _english[es]};

Map<String, Object?> _option(
  String id,
  String name, {
  int delta = 0,
  List<String> allergens = const [],
  bool available = true,
}) => {
  'id': id,
  'name': _name(name),
  'price_delta_cents': delta,
  'allergens': allergens,
  'is_available': available,
};

Map<String, Object?> _product(
  String id,
  String name,
  int cents, {
  String? description,
  List<String> allergens = const [],
  bool available = true,
  List<Object> groups = const [],
}) => {
  'id': id,
  'name': _name(name),
  'description': {'es': description, 'en': null},
  'category': 'food',
  'price_cents': cents,
  'allergens': allergens,
  'is_available': available,
  'photo_id': id == 'coffee' ? 'photo-1' : null,
  'option_groups': groups,
};

Map<String, Object?> menuJson({
  bool accepting = true,
  int tortillaCents = 550,
  bool tortillaAvailable = true,
  bool withCheese = true,
  bool shortSections = false,
  Set<String> drinks = const {},
  String? pausedUntil,
  String? currency,
}) => _withDrinks(drinks, {
  'merchant': {'name': 'Bar La Gaviota Inventada', 'currency': ?currency},
  'table': {'label': 'Terraza 1'},
  'accepting_orders': accepting && pausedUntil == null,
  'orders_paused_until': pausedUntil,
  'sections': [
    {
      'id': 's1',
      'name': _name('Bebidas'),
      'products': [
        _product(
          'spritzer',
          'Tinto de verano',
          350,
          description: 'Con hielo y una rodaja de limón',
          allergens: ['sulphites'],
          groups: [
            {
              'id': 'g1',
              'name': _name('Mezcla'),
              'min_choices': 1,
              'max_choices': 1,
              'options': [
                _option('lemon', 'Con limón'),
                _option('soda', 'Con gaseosa'),
              ],
            },
          ],
        ),
        _product('water', 'Agua mineral', 200),
        _product(
          'coffee',
          'Café',
          150,
          groups: [
            {
              'id': 'g3',
              'name': _name('Tipo'),
              'min_choices': 1,
              'max_choices': 1,
              'options': [
                _option('black', 'Solo'),
                _option('latte', 'Con leche', allergens: ['milk']),
              ],
            },
          ],
        ),
      ],
    },
    {
      'id': 's2',
      'name': _name('Bocadillos y hamburguesas'),
      'products': [
        _product(
          'tortilla',
          'Bocadillo de tortilla',
          tortillaCents,
          allergens: ['gluten', 'eggs'],
          available: tortillaAvailable,
          groups: [
            {
              'id': 'g2',
              'name': _name('Extras'),
              'min_choices': 0,
              'max_choices': 2,
              'options': [
                if (withCheese)
                  _option('cheese', 'Queso', delta: 100, allergens: ['milk']),
                _option('pepper', 'Pimiento frito', delta: 80),
                _option('bacon', 'Beicon', delta: 150),
                _option('egg', 'Huevo frito', delta: 120, available: false),
              ],
            },
          ],
        ),
        _product(
          'prawns',
          'Gambas al ajillo',
          1390,
          allergens: ['crustaceans', 'sulphites'],
          available: false,
        ),
      ],
    },
    if (shortSections)
      for (final name in ['Postres', 'Cafés e infusiones'])
        {
          'id': name,
          'name': _name(name),
          'products': [_product(name, 'Uno de $name', 300)],
        },
  ],
});

/// Everything is food except the products with these ids.
Map<String, Object?> _withDrinks(Set<String> ids, Map<String, Object?> menu) {
  for (final section in menu['sections']! as List) {
    for (final product in (section as Map)['products'] as List) {
      if (ids.contains((product as Map)['id'])) product['category'] = 'drink';
    }
  }
  return menu;
}

Map<String, Object?> viewJson({
  String status = 'pending',
  String itemName = 'Agua mineral',
  String? payment,
  List<Map<String, Object?>>? items,
  String table = 'Terraza 1',
  String? currency,
}) {
  Map<String, Object?> item(String id, String status, {bool mine = false}) => {
    'id': id,
    'order_id': 'order-1',
    'product_id': 'water',
    'category': 'food',
    'name': _name(itemName),
    'quantity': 2,
    'unit_price_cents': 200,
    'status': status,
    'options': [
      {'group_name': 'Tipo', 'name': 'Con gas', 'price_delta_cents': 0},
    ],
    'notes': 'Sin hielo',
    'mine': mine,
    'created_at': '2026-12-23T20:30:00Z',
  };
  return {
    'session': {
      'id': 'session-1',
      'status': status,
      'payment_method': payment,
      'created_at': '2026-12-23T20:30:00Z',
      'merchant_name': 'Bar La Gaviota Inventada',
      'table_label': table,
      'currency': ?currency,
    },
    'items':
        items ??
        [
          item('i1', 'pending', mine: true),
          if (status != 'pending') ...[
            item('i2', 'preparing'),
            item('i3', 'ready'),
            item('i4', 'served'),
            item('i5', 'cancelled'),
          ],
        ],
    'total_cents': status == 'pending' ? 400 : 1600,
  };
}

/// Something ordered from this phone, unless it is not [mine].
Map<String, Object?> viewItemJson(
  String id, {
  required String product,
  String order = 'order-1',
  String category = 'drink',
  int quantity = 1,
  Map<String, String> options = const {},
  String status = 'served',
  String? notes,
  bool mine = true,
}) => {
  'id': id,
  'order_id': order,
  'product_id': product,
  'category': category,
  'name': _name('$product-$id'),
  'quantity': quantity,
  'unit_price_cents': 100,
  'status': status,
  'options': [
    for (final MapEntry(:key, :value) in options.entries)
      {'group_name': key, 'name': value, 'price_delta_cents': 0},
  ],
  'notes': notes,
  'mine': mine,
  'created_at': '2026-12-23T20:30:00Z',
};
