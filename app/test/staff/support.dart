import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orders_app/shared/api_client.dart';
import 'package:orders_app/shared/key_value_store.dart';
import 'package:orders_app/staff/device.dart';
import 'package:orders_app/staff/staff_session.dart';
import 'package:orders_app/staff/ui/staff_app.dart';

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
}

typedef Reply = FutureOr<http.Response> Function();

/// An API with scripted replies, by `METHOD /path` after `/v1/staff`.
class FakeServer {
  final requests = <http.Request>[];

  /// The next replies of a route. Once empty, the one of [always].
  final next = <String, List<Reply>>{};
  final always = <String, Reply>{};
  int inFlight = 0;
  int mostInFlight = 0;

  List<Map<String, Object?>> tasks = [];
  List<Map<String, Object?>> tables = [];
  List<Map<String, Object?>> items = [];
  Map<String, Object?> member = staffJson();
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
      '${r.method} ${r.url.path.replaceFirst('/v1/staff', '')}';

  late final http.Client client = MockClient((request) async {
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
  });

  http.Response _default(String route, http.Request request) {
    final parts = route.split('/');
    switch (route) {
      case 'POST /login' || 'POST /refresh':
        return json(sessionJson(staff: member));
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
      case 'GET /tasks':
        return json({'server_time': at(0), 'tasks': tasks});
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
    if (parts[1] == 'stations') {
      return json({
        'server_time': at(0),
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
    store.values[StaffSession.storageKey] = jsonEncode(
      sessionJson(staff: server.member, number: 0),
    );
  }

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      StaffApp(
        client: client,
        session: session,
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
  Map<String, Object?>? staff,
  int number = 1,
}) => {
  'access_token': 'access-$number',
  'refresh_token': 'refresh-$number',
  'expires_in': 3600,
  'staff': staff ?? staffJson(),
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
  'items': [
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
