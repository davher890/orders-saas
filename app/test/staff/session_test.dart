import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:orders_app/shared/api_client.dart';
import 'package:orders_app/staff/merchant_access.dart';
import 'package:orders_app/staff/staff_api.dart';
import 'package:orders_app/staff/staff_session.dart';
import 'package:orders_app/staff/ui/staff_app.dart';

import 'support.dart';

void main() {
  late Harness harness;
  late FakeServer server;
  late StaffApi api;
  var lost = 0;

  MerchantAccess accessOf(StaffSession session) => MerchantAccess(
    merchant: session.account!.merchants.single,
    session: session,
    client: harness.client,
    store: harness.store,
    onLost: () => lost++,
  );

  setUp(() async {
    lost = 0;
    harness = Harness()..signedInAs('waiter');
    server = harness.server;
    await harness.session.restore();
    api = StaffApi(accessOf(harness.session));
  });

  test(
    'each request says its venue, and those of the account do not',
    () async {
      await api.me();
      await api.tasks();
      await harness.session.loadAccount();
      expect(server.venues('GET /me'), ['m1']);
      expect(server.venues('GET /tasks'), ['m1']);
      expect(server.venues('GET /account'), [null]);
    },
  );

  /// Only the renewed key is valid.
  void expireAccess() {
    for (final route in ['GET /me', 'GET /tasks', 'GET /tables']) {
      server.always[route] = () {
        final key = server.requests.last.headers['Authorization'];
        if (key != 'Bearer access-1') return apiError(401, 'session_expired');
        return switch (route) {
          'GET /me' => json(staffJson()),
          'GET /tasks' => json({'server_time': at(0), 'tasks': <Object>[]}),
          _ => json({'server_time': at(0), 'tables': <Object>[]}),
        };
      };
    }
  }

  test('many expired requests renew once and are repeated once', () async {
    expireAccess();
    final answer = Completer<http.Response>();
    server.reply('POST /refresh', () => answer.future);
    final all = Future.wait([api.me(), api.tasks(), api.tables()]);
    await pumpEventQueue();
    answer.complete(json(sessionJson()));
    await all;
    expect(server.count('POST /refresh'), 1);
    expect(server.bodies('POST /refresh'), [
      {'refresh_token': 'refresh-0'},
    ]);
    for (final route in ['GET /me', 'GET /tasks', 'GET /tables']) {
      expect(server.count(route), 2, reason: route);
    }
    expect(harness.store.session['refresh_token'], 'refresh-1');
  });

  test('an old answer after the renewal does not renew again', () async {
    final late = Completer<http.Response>();
    server.reply('GET /tables', () => late.future);
    server.reply('GET /me', () => apiError(401, 'session_expired'));
    final slow = api.tables();
    await api.me();
    late.complete(apiError(401, 'session_expired'));
    await slow;
    expect(server.count('POST /refresh'), 1);
    expect(server.count('GET /tables'), 2);
  });

  test('a renewal lost on the way keeps the session and its key', () async {
    expireAccess();
    for (final lost in <Reply>[
      offline,
      () => apiError(503, 'try_again'),
      () => apiError(429, 'too_many_requests'),
    ]) {
      server.reply('POST /refresh', lost);
      await expectLater(api.me(), throwsA(isA<ApiUnavailable>()));
      expect(harness.session.account, isNotNull);
    }
    await api.me();
    expect(server.bodies('POST /refresh'), [
      for (var i = 0; i < 4; i++) {'refresh_token': 'refresh-0'},
    ]);
  });

  test('only session_expired on the renewal signs out', () async {
    server.reply('GET /me', () => apiError(401, 'session_expired'));
    server.reply('POST /refresh', () => apiError(401, 'session_expired'));
    await expectLater(api.me(), throwsA(isA<ApiError>()));
    expect(harness.session.account, isNull);
    expect(harness.session.expired, isTrue);
    expect(harness.store.values[StaffSession.storageKey], isEmpty);
  });

  test('refused with a new key: tries later instead of signing out', () async {
    server.always['GET /me'] = () => apiError(401, 'session_expired');
    await expectLater(api.me(), throwsA(isA<ApiUnavailable>()));
    expect(server.count('GET /me'), 2);
    expect(harness.session.account, isNotNull);
  });

  test('uses the key that another tab has renewed', () async {
    expireAccess();
    final other = StaffSession(client: harness.client, store: harness.store);
    await other.restore();
    await StaffApi(accessOf(other)).me();
    await api.me();
    expect(server.count('POST /refresh'), 1);
  });

  test('without access to the venue, the account stays', () async {
    server.reply('GET /me', () => apiError(403, 'not_staff'));
    await expectLater(api.me(), throwsA(isA<ApiError>()));
    expect(lost, 1);
    expect(harness.session.account, isNotNull);
  });

  test('a tab does not take the session of another person', () async {
    expireAccess();
    final other = StaffSession(client: harness.client, store: harness.store);
    await other.signIn('otra@bar.test', 'x');
    await api.me();
    expect(server.count('POST /refresh'), 1);
  });

  test('signing out with an expired key renews it first', () async {
    server.reply('POST /logout', () => apiError(401, 'session_expired'));
    await harness.session.signOut();
    expect(server.routes, ['POST /logout', 'POST /refresh', 'POST /logout']);
    expect(harness.store.values[StaffSession.storageKey], isEmpty);
  });

  test('a renewal that arrives after signing out does not sign in', () async {
    expireAccess();
    final answer = Completer<http.Response>();
    server.reply('POST /refresh', () => answer.future);
    server.reply('POST /logout', offline);
    final request = expectLater(api.me(), throwsA(isA<ApiError>()));
    await pumpEventQueue();
    await harness.session.signOut();
    answer.complete(json(sessionJson()));
    await request;
    expect(harness.session.account, isNull);
    expect(harness.store.values[StaffSession.storageKey], isEmpty);
  });

  test('works without storage until the app is closed', () async {
    harness.store.blocked = true;
    expireAccess();
    await api.me();
    await api.tasks();
    expect(harness.session.account!.name, 'Ana');
    expect(server.count('POST /refresh'), 1);
  });

  test('a release for phones needs https', () {
    expect(isSecureUrl('https://api.example.com'), isTrue);
    expect(isSecureUrl('http://localhost:8787'), isFalse);
    expect(isSecureUrl(''), isFalse);
  });

  group('sign-in screen', () {
    Future<void> signIn(WidgetTester tester) async {
      await tester.enterText(find.bySemanticsLabel('Correo'), ' ana@bar.test ');
      await tester.enterText(find.bySemanticsLabel('Contraseña'), 'x');
      await tapOn(tester, button('Entrar'));
    }

    setUp(() => harness = Harness());

    for (final (reply, title) in <(Reply, String)>[
      (
        () => apiError(401, 'invalid_credentials'),
        'Correo o contraseña incorrectos',
      ),
      (() => apiError(429, 'too_many_requests'), 'Demasiados intentos'),
      (() => apiError(503, 'try_again'), 'El servidor no responde'),
      (offline, 'Sin conexión'),
    ]) {
      testWidgets(title, (tester) async {
        await harness.open(tester);
        harness.server.reply('POST /login', reply);
        await signIn(tester);
        expect(find.text(title), findsOneWidget);
        await signIn(tester);
        expect(find.text('Nada por aceptar'), findsOneWidget);
        expect(harness.server.bodies('POST /login').last, {
          'email': 'ana@bar.test',
          'password': 'x',
        });
        // The password is not kept anywhere.
        expect(harness.store.values.values.join(), isNot(contains('"x"')));
      });
    }

    testWidgets('asks for what is missing without calling the API', (
      tester,
    ) async {
      await harness.open(tester);
      await tapOn(tester, button('Entrar'));
      expect(find.text('Escribe tu correo'), findsOneWidget);
      expect(find.text('Escribe tu contraseña'), findsOneWidget);
      expect(harness.server.requests, isEmpty);
    });

    testWidgets('after closing the app, it is still signed in', (tester) async {
      harness.signedInAs('waiter');
      harness.server.always['GET /tasks'] = offline;
      harness.server.always['GET /me'] = offline;
      await harness.open(tester);
      expect(find.text('En turno'), findsOneWidget);
      expect(find.text('No podemos cargar los avisos'), findsOneWidget);
    });

    testWidgets('a session that proves expired on opening ends here', (
      tester,
    ) async {
      harness.signedInAs('waiter');
      for (final route in ['GET /me', 'GET /tasks', 'GET /tables']) {
        harness.server.always[route] = () => apiError(401, 'session_expired');
      }
      harness.server.always['POST /refresh'] = () =>
          apiError(401, 'session_expired');
      await harness.open(tester);
      await goTo(tester, '/login');
      expect(find.text('Tu sesión ha caducado'), findsOneWidget);
      expect(addressShown(tester).path, '/login');
      // Nothing for the page at `/` to jump with, so there is no loop.
      expect(harness.store.values[StaffSession.storageKey], isEmpty);
    });

    testWidgets('`/`, `/login` and the old `/entrar` are the same way in', (
      tester,
    ) async {
      await harness.open(tester);
      expect(find.text('Acceso del personal'), findsOneWidget);
      expect(addressShown(tester).path, '/login');
      for (final path in ['/', '/login', '/login/', '/entrar', '/entrar/']) {
        await goTo(tester, '/sign-up');
        expect(find.text('Acceso del personal'), findsNothing);
        await goTo(tester, path);
        expect(find.text('Acceso del personal'), findsOneWidget, reason: path);
        expect(addressShown(tester).path, '/login');
      }
      await signIn(tester);
      expect(addressShown(tester).path, '/tasks');
      // Once inside, it stays where it was.
      for (final path in ['/login', '/entrar']) {
        await goTo(tester, path);
        expect(find.text('Nada por aceptar'), findsOneWidget);
        expect(addressShown(tester).path, '/tasks');
      }
    });

    testWidgets('an address opened without a session is kept for later', (
      tester,
    ) async {
      await harness.open(tester);
      await goTo(tester, '/tables');
      expect(find.text('Acceso del personal'), findsOneWidget);
      await signIn(tester);
      expect(addressShown(tester).path, '/tables');
    });

    testWidgets('an expired session goes back here and says why', (
      tester,
    ) async {
      harness.signedInAs('waiter');
      await harness.open(tester);
      await tapOn(tester, find.byTooltip('Tu cuenta'));
      harness.server.always['GET /tasks'] = () =>
          apiError(401, 'session_expired');
      harness.server.reply(
        'POST /refresh',
        () => apiError(401, 'session_expired'),
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Tu sesión ha caducado'), findsOneWidget);
      expect(find.text('Sigues en turno'), findsNothing);
      expect(addressShown(tester).path, '/login');
    });
  });
}
