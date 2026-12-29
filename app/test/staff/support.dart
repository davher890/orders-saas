import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orders_app/shared/api_client.dart';
import 'package:orders_app/shared/key_value_store.dart';
import 'package:orders_app/shared/language.dart';
import 'package:orders_app/staff/device.dart';
import 'package:orders_app/staff/merchant_access.dart';
import 'package:orders_app/staff/staff_session.dart';
import 'package:orders_app/staff/ui/staff_app.dart';

import 'fake_panel.dart';

export 'fake_panel.dart';

class FakeStore implements KeyValueStore {
  final values = <String, String>{};
  bool blocked = false;

  @override
  Future<String?> read(String key) async =>
      blocked ? throw StateError('blocked') : values[key];

  @override
  Future<void> write(String key, String value) async =>
      blocked ? throw StateError('blocked') : values[key] = value;

  Map<String, dynamic> get session =>
      jsonDecode(values[StaffSession.storageKey]!) as Map<String, dynamic>;
}

class FakeDevice implements Device {
  int alerts = 0;
  bool awake = false;

  @override
  Future<void> alert() async => alerts++;

  @override
  Future<void> keepAwake(bool on) async => awake = on;

  final shared = <String>[];
  final printed = <String>[];
  bool canPrint = true;
  bool warns = false;

  @override
  bool canShare = false;

  @override
  Future<void> share(String text) async => shared.add(text);

  @override
  Future<bool> printHtml(String html) async {
    if (canPrint) printed.add(html);
    return canPrint;
  }

  @override
  bool canPickPhoto = true;

  /// What the next one chosen gives.
  Uint8List? photo;

  @override
  Future<Uint8List?> pickPhoto({required VoidCallback onChosen}) async => photo;

  @override
  void warnBeforeClosing(bool on) => warns = on;

  @override
  Language pageLanguage = Language.es;

  @override
  String? webAddress = 'https://staff.example.test';

  @override
  String? tabNote;

  /// By default, as on a phone with the app: without alerts.
  @override
  PushSupport pushSupport = PushSupport.none;

  @override
  bool isIPhone = false;

  @override
  PushPermission pushPermission = PushPermission.notAsked;

  /// What the person says when asked.
  PushPermission pushAnswer = PushPermission.granted;

  /// Null if the browser cannot make one.
  PushAddress? newPush = pushAddress(1);
  PushAddress? push;
  final pushKeys = <String>[];

  /// The order of what happens on the phone.
  final pushLog = <String>[];

  @override
  Future<PushPermission> askPushPermission() async {
    pushLog.add('ask');
    return pushPermission = pushAnswer;
  }

  @override
  Future<PushAddress?> subscribeToPush(String publicKey) async {
    pushKeys.add(publicKey);
    return push ??= newPush;
  }

  @override
  Future<PushAddress?> currentPush() async => push;

  @override
  Future<void> unsubscribeFromPush() async {
    if (push != null) pushLog.add('unsubscribe');
    push = null;
  }

  @override
  VoidCallback? onPushChanged;
}

PushAddress pushAddress(int number) => (
  endpoint: 'https://push.example.test/$number',
  p256dh: 'key-$number',
  auth: 'auth-$number',
);

typedef Reply = FutureOr<http.Response> Function();

/// An API with scripted replies, by `METHOD /path`, without `/v1` and without
/// `/staff` or `/auth`.
class FakeServer {
  final requests = <http.Request>[];

  /// The texts of its replies: what the venue has written.
  final written = <String>{};

  /// The next replies of a route. Once empty, the one of [always].
  final next = <String, List<Reply>>{};
  final always = <String, Reply>{};
  int inFlight = 0;
  int mostInFlight = 0;

  List<Map<String, Object?>> tasks = [];
  List<Map<String, Object?>> tables = [];
  List<Map<String, Object?>> items = [];
  Map<String, Object?> member = staffJson();
  String? pausedUntil;

  /// Null if the server does not send alerts to locked phones.
  String? pushKey = 'server-key';
  bool testSent = true;

  /// Whose keys these are. By default, of somebody with one venue.
  Map<String, Object?>? account;
  final panel = FakePanel();
  Map<String, Object?> detail = detailJson();

  void reply(String route, Reply reply) => (next[route] ??= []).add(reply);

  /// `METHOD /path` of what arrived.
  List<String> get routes => [for (final r in requests) _route(r)];
  int count(String route) => routes.where((other) => other == route).length;
  List<Object?> bodies(String route) => [
    for (final r in requests)
      if (_route(r) == route) r.body.isEmpty ? null : jsonDecode(r.body),
  ];

  static String _route(http.Request r) =>
      '${r.method} ${r.url.path.replaceFirst(RegExp('^/v1(/staff|/auth)?(?=/)'), '')}';

  /// The venue each request of a route was about.
  List<String?> venues(String route) => [
    for (final r in requests)
      if (_route(r) == route) r.headers['X-Merchant-Id'],
  ];

  Map<String, Object?> get accountNow => account ?? accountOf(member);

  late final http.Client client = MockClient((request) async {
    final response = await _answer(request);
    if (response.body.isNotEmpty) _keepTexts(jsonDecode(response.body));
    return response;
  });

  void _keepTexts(Object? json) {
    switch (json) {
      case final String text when text.length > 2:
        written.add(text);
      case final List<Object?> list:
        list.forEach(_keepTexts);
      case final Map<String, Object?> map:
        map.values.forEach(_keepTexts);
    }
  }

  Future<http.Response> _answer(http.Request request) async {
    requests.add(request);
    inFlight++;
    if (inFlight > mostInFlight) mostInFlight = inFlight;
    try {
      final route = _route(request);
      final scripted = next[route];
      if (scripted != null && scripted.isNotEmpty) {
        return await scripted.removeAt(0)();
      }
      return await (always[route] ?? () => _default(route, request))();
    } finally {
      inFlight--;
    }
  }

  http.Response _default(String route, http.Request request) {
    final parts = route.split('/');
    if (parts[1] == 'manager') return panel.answer(route, request);
    switch (route) {
      case 'POST /login' || 'POST /refresh' || 'POST /sign-up':
        return json(sessionJson(account: accountNow));
      case 'GET /account':
        return json(accountNow);
      case 'PUT /account':
        final name = (jsonDecode(request.body) as Map)['name'];
        return json(account = {...accountNow, 'name': name});
      case 'POST /account/merchants':
        final body = jsonDecode(request.body) as Map;
        return json(_join(body['id'] as String, body['name'] as String));
      case 'POST /invitations/lookup':
        return json({
          'merchant_name': 'Bar Nuevo',
          'role': 'waiter',
          'expires_at': at(-60),
        });
      case 'POST /invitations/accept':
        return json(_join('m9', 'Bar Nuevo', role: 'waiter'));
      case 'POST /access/lookup':
        return json({
          'merchant_name': 'Bar Nuevo',
          'name': 'Marta',
          'role': 'waiter',
          'has_alerts': true,
        });
      case 'POST /access/redeem':
        member = {
          ...staffJson(role: 'waiter', onShift: false),
          'name': 'Marta',
          'merchant_name': 'Bar Nuevo',
        };
        account = {
          'name': 'Marta',
          'merchants': [merchantJson('m9', 'Bar Nuevo', 'waiter')],
        };
        return json({'account': account});
      case 'POST /leave':
        return http.Response('', 204);
      case 'POST /logout':
        return http.Response('', 204);
      case 'GET /me':
        return json(member);
      case 'PUT /shift':
        final on = (jsonDecode(request.body) as Map)['on_shift'] as bool;
        member = {...member, 'on_shift_since': on ? at(0) : null};
        return json({
          'on_shift_since': member['on_shift_since'],
          'released_tasks': 0,
        });
      case 'GET /push':
        return json({'public_key': pushKey});
      case 'PUT /push' || 'POST /push/remove':
        return http.Response('', 204);
      case 'POST /push/test':
        return json({'sent': testSent});
      case 'GET /tasks':
        return json({
          'server_time': at(0),
          'orders_paused_until': pausedUntil,
          'tasks': tasks,
        });
      case 'PUT /orders-pause':
        final minutes = (jsonDecode(request.body) as Map)['minutes'] as int;
        pausedUntil = minutes == 0 ? null : at(-minutes);
        return json({'orders_paused_until': pausedUntil});
      case 'GET /tables':
        return json({'server_time': at(0), 'tables': tables});
      case 'POST /items/start' || 'POST /items/ready':
        final status = route.endsWith('start') ? 'preparing' : 'ready';
        final ids = (jsonDecode(request.body) as Map)['item_ids'] as List;
        items = [
          for (final item in items)
            ids.contains(item['id']) ? {...item, 'status': status} : item,
        ];
        return json({
          'items': [
            for (final id in ids) {'id': id, 'status': status},
          ],
        });
    }
    if (route == 'POST /items/cancel') return json(jsonDecode(request.body));
    if (parts[1] == 'stations') {
      return json({
        'server_time': at(0),
        'orders_paused_until': pausedUntil,
        'items': parts[2] == 'bar' ? items : <Object>[],
      });
    }
    if (parts[1] == 'sessions') {
      return json(
        request.method == 'GET'
            ? detail
            : {'status': parts[3] == 'confirm' ? 'open' : 'closed'},
      );
    }
    if (parts[1] == 'tasks') {
      final id = parts[2];
      switch (parts[3]) {
        case 'claim':
          tasks = [
            for (final task in tasks)
              task['id'] == id
                  ? {
                      ...task,
                      'status': 'claimed',
                      'claimed_by': {'id': 'me', 'name': 'Ana', 'me': true},
                    }
                  : task,
          ];
          return json(tasks.firstWhere((task) => task['id'] == id));
        case 'release':
          tasks = [
            for (final task in tasks)
              task['id'] == id
                  ? {...task, 'status': 'open', 'claimed_by': null}
                  : task,
          ];
        case 'complete':
          tasks = [...tasks.where((task) => task['id'] != id)];
      }
      return json({'task_id': id});
    }
    return apiError(404, 'not_found');
  }

  Map<String, Object?> _join(
    String id,
    String name, {
    String role = 'manager',
  }) {
    final merchant = merchantJson(id, name, role);
    member = {...staffJson(role: role, onShift: false), 'merchant_name': name};
    account = {
      ...accountNow,
      'merchants': [...accountNow['merchants']! as List, merchant],
    };
    return merchant;
  }
}

/// The app with everything around it replaced.
class Harness {
  final server = FakeServer();
  final store = FakeStore();
  final preferences = FakeStore();
  final device = FakeDevice();
  late final client = ApiClient(client: server.client);
  late final session = StaffSession(client: client, store: store);

  void signedInAs(String role, {bool onShift = true}) {
    server.member = staffJson(role: role, onShift: onShift);
    store.values[StaffSession.storageKey] = jsonEncode({
      ...sessionJson(account: server.accountNow, number: 0),
      'owner': 'ana',
    });
    store.values[MerchantAccess.storageKey] = jsonEncode({
      'merchant_id': 'm1',
      'member': server.member,
    });
  }

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      StaffApp(
        client: client,
        session: session,
        store: store,
        device: device,
        preferences: preferences,
        now: tester.binding.clock.now,
      ),
    );
    await settle(tester);
    // Leaves no timers behind.
    addTearDown(() => tester.pumpWidget(const SizedBox()));
  }
}

/// How long "Listo" and "Entregado" can be undone.
const undoWindow = Duration(seconds: 5);

/// Enough for answers, short animations and the pause of `SteadyTaps`, without
/// running out the time to undo.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> tapOn(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await settle(tester);
}

/// As if [address] had been typed in the browser, or opened from a link.
Future<void> goTo(WidgetTester tester, String address) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/navigation',
    const JSONMethodCodec().encodeMethodCall(
      MethodCall('pushRouteInformation', {'location': address, 'state': null}),
    ),
    (_) {},
  );
  await settle(tester);
}

/// What the browser shows as the address.
Uri addressShown(WidgetTester tester) => tester
    .widget<Router<Object>>(find.byWidgetPredicate((w) => w is Router))
    .routeInformationProvider!
    .value
    .uri;

/// A [Tag]: an icon and a word.
Finder tag(String text) => find.text('\uFFFC$text');

Finder button(String text) => find.ancestor(
  of: find.text(text),
  matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
);

/// As the system does, one state after another.
Future<void> background(WidgetTester tester) async {
  for (final state in const [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  await tester.pump();
}

Future<void> foreground(WidgetTester tester) async {
  for (final state in const [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  await settle(tester);
}

/// The real font: the one of the tests is much wider and proves nothing.
Future<void> loadFonts() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final loader = FontLoader('Roboto');
  for (final weight in ['Regular', 'Bold']) {
    loader.addFont(rootBundle.load('assets/fonts/Roboto-$weight.ttf'));
  }
  await loader.load();
}

http.Response json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json'},
);

http.Response apiError(int status, String code, [Map<String, Object?>? more]) =>
    json({'error': code, ...?more}, status);

Never offline() => throw http.ClientException('offline');

/// The time of the server, [minutes] ago.
String at(int minutes) => DateTime.utc(
  2026,
  12,
  23,
  20,
  30,
).subtract(Duration(minutes: minutes)).toIso8601String();

Map<String, Object?> staffJson({String role = 'waiter', bool onShift = true}) =>
    {
      'id': 'me',
      'name': 'Ana',
      'role': role,
      'merchant_name': 'Bar La Gaviota Inventada',
      'on_shift_since': onShift ? at(60) : null,
    };

Map<String, Object?> sessionJson({
  Map<String, Object?>? account,
  int number = 1,
}) => {
  'access_token': 'access-$number',
  'refresh_token': 'refresh-$number',
  'expires_in': 3600,
  'account': account ?? accountOf(staffJson()),
};

Map<String, Object?> merchantJson(
  String id, [
  String name = 'Bar La Gaviota Inventada',
  String role = 'waiter',
]) => {'id': id, 'name': name, 'role': role};

/// The account of somebody who works at one venue.
Map<String, Object?> accountOf(Map<String, Object?> member) => {
  'name': member['name'],
  'merchants': [
    merchantJson(
      'm1',
      member['merchant_name']! as String,
      member['role']! as String,
    ),
  ],
};

Map<String, Object?> taskJson(
  String id, {
  String kind = 'deliver',
  String table = 'Terraza 1',
  String? by,
  bool mine = false,
  int minutes = 3,
  bool? newPhone,
}) => {
  'id': id,
  'kind': kind,
  'station': kind == 'deliver' ? 'bar' : null,
  'status': by == null && !mine ? 'open' : 'claimed',
  'session_id': 'session-1',
  'table_label': table,
  'created_at': at(minutes),
  'claimed_by': mine
      ? {'id': 'me', 'name': 'Ana', 'me': true}
      : by == null
      ? null
      : {'id': by, 'name': by, 'me': false},
  if (kind == 'bill') ...{'payment_method': 'card', 'total_cents': 3300},
  'items': [
    if (kind != 'bill')
      {
        'id': 'item-$id',
        'name': 'Café',
        'quantity': 2,
        'options': ['Con leche'],
        'notes': 'Muy caliente',
        'first_order_of_new_phone': ?newPhone,
      },
  ],
};

Map<String, Object?> stationItemJson(
  String id, {
  String order = 'order-1',
  String table = 'Terraza 1',
  String status = 'pending',
  String name = 'Café',
  String? notes,
}) => {
  'id': id,
  'order_id': order,
  'session_id': 'session-1',
  'table_label': table,
  'arrived_at': at(4),
  'status': status,
  'name': name,
  'quantity': 2,
  'options': [
    {'group_name': 'Tipo', 'name': 'Con leche'},
  ],
  'notes': notes,
};

Map<String, Object?> tableJson(
  String label, {
  String? status,
  bool newPhone = false,
}) => {
  'id': label,
  'label': label,
  'session': status == null
      ? null
      : {
          'id': 'session-1',
          'status': status,
          'created_at': at(30),
          'opened_at': status == 'pending' ? null : at(28),
          'last_order_at': at(12),
          'counts': {'pending': 1, 'preparing': 0, 'ready': 2, 'served': 3},
          'total_cents': 2450,
          'has_new_phone_order': newPhone,
          'waiting_tasks': 1,
        },
};

Map<String, Object?> detailJson({
  String status = 'open',
  bool newPhone = false,
  bool allServed = false,
  String? payment,
}) {
  Map<String, Object?> item(
    String id,
    String order,
    String status, {
    bool newPhone = false,
  }) => {
    'id': id,
    'order_id': order,
    'ordered_at': at(20),
    'name': 'Bocadillo de tortilla',
    'category': 'food',
    'station': 'kitchen',
    'quantity': 2,
    'unit_price_cents': 550,
    'status': status,
    'notes': 'Sin sal',
    'options': [
      {'group_name': 'Extras', 'name': 'Queso', 'price_delta_cents': 100},
    ],
    'first_order_of_new_phone': newPhone,
  };
  return {
    'server_time': at(0),
    'session': {
      'id': 'session-1',
      'status': status,
      'payment_method': payment,
      'table_label': 'Terraza 1',
      'created_at': at(30),
      'opened_at': null,
      'closed_at': null,
    },
    'items': [
      item('i1', 'order-1', allServed ? 'served' : 'pending'),
      if (status != 'pending') ...[
        item('i2', 'order-1', 'served'),
        item('i3', 'order-1', 'cancelled'),
        item(
          'i4',
          'order-2',
          allServed ? 'served' : 'ready',
          newPhone: newPhone,
        ),
      ],
    ],
    'total_cents': 3300,
  };
}

Map<String, Object?> unservedJson(List<String> ids) => {
  'items': [
    for (final id in ids)
      {'id': id, 'name': 'Artículo $id', 'quantity': 1, 'status': 'preparing'},
  ],
};
