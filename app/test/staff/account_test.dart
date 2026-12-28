import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:orders_app/staff/staff_session.dart';

import 'support.dart';

const _token = 'abcDEF-_0123456789abcDEF-_0123456789abcdefg';

Finder field(String label) => find.bySemanticsLabel(label);

void main() {
  late Harness harness;
  late FakeServer server;

  setUp(() {
    harness = Harness();
    server = harness.server;
  });

  Map<String, Object?> accountWith(
    List<Map<String, Object?>> merchants, {
    String? name = 'Ana',
  }) => {'name': name, 'merchants': merchants};

  Future<void> signIn(WidgetTester tester) async {
    await tester.enterText(field('Correo'), 'ana@bar.test');
    await tester.enterText(field('Contraseña'), 'una-larga');
    await tapOn(tester, button('Entrar'));
  }

  Future<void> fillSignUp(
    WidgetTester tester, {
    String email = 'ana@bar.test',
    String password = 'una-larga',
  }) async {
    await tester.enterText(field('Correo'), email);
    await tester.enterText(field('Nombre de usuario'), ' Ana ');
    await tester.enterText(field('Contraseña'), password);
    await tapOn(tester, button('Crear cuenta'));
  }

  group('sign-up', () {
    testWidgets('creates the account, signs in and offers the first bar', (
      tester,
    ) async {
      server.account = accountWith([]);
      await harness.open(tester);
      await tapOn(tester, button('Crear cuenta'));
      await fillSignUp(tester);
      expect(server.bodies('POST /sign-up'), [
        {'email': 'ana@bar.test', 'name': 'Ana', 'password': 'una-larga'},
      ]);
      expect(server.venues('POST /sign-up'), [null]);
      expect(button('Crear mi primer bar'), findsOneWidget);
      expect(find.textContaining('enlace de invitación'), findsOneWidget);
      expect(
        harness.store.values.values.join(),
        isNot(contains('una-larga')),
        reason: 'the password is not kept',
      );

      await tapOn(tester, button('Crear mi primer bar'));
      await tapOn(tester, button('Crear bar'));
      expect(find.text('Escribe el nombre del bar'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Bar Nuevo');
      // The answer is lost: trying again does not create another one.
      server.reply('POST /account/merchants', offline);
      await tapOn(tester, button('Crear bar'));
      expect(find.text('Sin conexión'), findsOneWidget);
      await tapOn(tester, button('Crear bar'));
      final sent = server.bodies('POST /account/merchants');
      expect(sent, hasLength(2));
      expect(sent.first, sent.last);
      // Its own panel, with what is missing.
      expect(find.text('Para empezar a recibir pedidos'), findsOneWidget);
      expect(server.venues('GET /me'), [(sent.first! as Map)['id']]);
    });

    testWidgets('checks everything without calling the API', (tester) async {
      await harness.open(tester);
      await tapOn(tester, button('Crear cuenta'));
      await tapOn(tester, button('Crear cuenta'));
      expect(find.text('Escribe tu nombre'), findsOneWidget);
      await fillSignUp(tester, email: 'ana', password: 'corta');
      expect(find.textContaining('Escribe un correo completo'), findsOneWidget);
      expect(find.text('Necesita al menos 8 caracteres'), findsOneWidget);
      // 40 characters, but 80 bytes.
      await fillSignUp(tester, password: 'ñ' * 40);
      expect(find.text('Es demasiado larga'), findsOneWidget);
      expect(server.requests, isEmpty);
    });

    testWidgets('an account that exists: offers signing in with the email', (
      tester,
    ) async {
      await harness.open(tester);
      await tapOn(tester, button('Crear cuenta'));
      server.reply('POST /sign-up', () => apiError(409, 'email_taken'));
      await fillSignUp(tester);
      expect(find.text('Ese correo ya tiene cuenta'), findsOneWidget);
      expect(find.textContaining('otra aplicación nuestra'), findsOneWidget);
      await tapOn(tester, button('Entrar con ese correo'));
      expect(find.text('ana@bar.test'), findsOneWidget);
      await tester.enterText(field('Contraseña'), 'la-de-siempre');
      await tapOn(tester, button('Entrar'));
      expect(server.bodies('POST /login'), [
        {'email': 'ana@bar.test', 'password': 'la-de-siempre'},
      ]);
      expect(find.text('Nada por aceptar'), findsOneWidget);
    });

    testWidgets('a weak password, and no connection', (tester) async {
      await harness.open(tester);
      await tapOn(tester, button('Crear cuenta'));
      server.reply('POST /sign-up', () => apiError(400, 'weak_password'));
      await fillSignUp(tester);
      expect(
        find.textContaining('Es demasiado fácil de adivinar'),
        findsOneWidget,
      );
      server.reply('POST /sign-up', offline);
      await fillSignUp(tester, password: 'otra-más-larga');
      expect(find.text('Sin conexión'), findsOneWidget);
    });

    testWidgets('the answer was lost: enters with the same data', (
      tester,
    ) async {
      await harness.open(tester);
      await tapOn(tester, button('Crear cuenta'));
      server.reply('POST /sign-up', offline);
      await fillSignUp(tester);
      server.reply('POST /sign-up', () => apiError(409, 'email_taken'));
      await fillSignUp(tester);
      expect(server.count('POST /login'), 1);
      expect(find.text('Nada por aceptar'), findsOneWidget);
    });

    testWidgets('it is sent once, however many taps', (tester) async {
      await harness.open(tester);
      await tapOn(tester, button('Crear cuenta'));
      final answer = Completer<http.Response>();
      server.reply('POST /sign-up', () => answer.future);
      await fillSignUp(tester);
      expect(button('Creando la cuenta…'), findsOneWidget);
      await tester.tap(button('Creando la cuenta…'), warnIfMissed: false);
      await settle(tester);
      expect(server.count('POST /sign-up'), 1);
      answer.complete(json(sessionJson()));
      await settle(tester);
    });
  });

  testWidgets('an account without a name is asked for it', (tester) async {
    server.account = accountWith([merchantJson('m1')], name: null);
    await harness.open(tester);
    await signIn(tester);
    expect(find.text('¿Cómo te llamas?'), findsOneWidget);
    expect(server.count('GET /me'), 0);
    await tester.enterText(find.byType(TextField), 'Ana');
    await tapOn(tester, button('Continuar'));
    expect(server.bodies('PUT /account'), [
      {'name': 'Ana'},
    ]);
    expect(find.text('Nada por aceptar'), findsOneWidget);
  });

  group('with several bars', () {
    setUp(() {
      server.account = accountWith([
        merchantJson('m1', 'Bar Uno'),
        merchantJson('m2', 'Bar Dos'),
      ]);
      server.member = {
        ...staffJson(onShift: false),
        'merchant_name': 'Bar Uno',
      };
    });

    testWidgets('one is chosen, and it is remembered', (tester) async {
      await harness.open(tester);
      await signIn(tester);
      expect(find.text('¿En qué bar trabajas hoy?'), findsOneWidget);
      expect(server.count('GET /me'), 0);
      await tapOn(tester, find.text('Bar Dos'));
      expect(server.venues('GET /me'), ['m2']);
      expect(server.venues('GET /tasks').toSet(), {'m2'});
      expect(harness.preferences.values['staff.merchant'], 'm2');

      // Opened again, for example after closing the app.
      final again = Harness();
      again.server.account = server.account;
      again.store.values.addAll(harness.store.values);
      again.preferences.values.addAll(harness.preferences.values);
      await tester.pumpWidget(const SizedBox());
      await again.open(tester);
      expect(again.server.venues('GET /tasks').toSet(), {'m2'});
    });

    testWidgets('a late answer of the previous one is never shown', (
      tester,
    ) async {
      server.tasks = [taskJson('t1', table: 'Mesa del Uno')];
      await harness.open(tester);
      await signIn(tester);
      await tapOn(tester, find.text('Bar Uno'));
      expect(find.text('Mesa del Uno'), findsOneWidget);
      final late = Completer<http.Response>();
      server.reply('GET /tasks', () => late.future);
      await tester.pump(const Duration(seconds: 5));

      server.tasks = [];
      await tapOn(tester, find.byTooltip('Tu cuenta'));
      await tester.pumpAndSettle();
      await tapOn(tester, button('Cambiar de bar o crear otro'));
      await tester.pumpAndSettle();
      expect(find.text('Mesa del Uno'), findsNothing);
      final before = server.requests.length;
      await tester.pump(const Duration(seconds: 30));
      expect(server.requests, hasLength(before), reason: 'polling has ended');

      server.member = {
        ...staffJson(onShift: false),
        'merchant_name': 'Bar Dos',
      };
      await tapOn(tester, find.text('Bar Dos'));
      late.complete(
        json({
          'server_time': at(0),
          'tasks': [taskJson('t9', table: 'Mesa tardía')],
        }),
      );
      await settle(tester);
      expect(find.text('Mesa tardía'), findsNothing);
      expect(find.text('Nada por aceptar'), findsOneWidget);
    });

    testWidgets('what could be undone is sent to its own bar first', (
      tester,
    ) async {
      server.member = {...staffJson(), 'merchant_name': 'Bar Uno'};
      server.tasks = [taskJson('t1', mine: true)];
      await harness.open(tester);
      await signIn(tester);
      await tapOn(tester, find.text('Bar Uno'));
      await tapOn(tester, button('Entregado'));
      expect(server.count('POST /tasks/t1/complete'), 0);
      await tapOn(tester, find.byTooltip('Tu cuenta'));
      await tester.pumpAndSettle();
      await tapOn(tester, button('Cambiar de bar o crear otro'));
      await tester.pumpAndSettle();
      // Leaving while on shift is a decision.
      expect(find.textContaining('Cambiar de bar no termina'), findsOneWidget);
      await tapOn(tester, button('Terminar turno y cambiar'));
      await tester.pumpAndSettle();
      expect(find.text('¿En qué bar trabajas hoy?'), findsOneWidget);
      expect(server.venues('POST /tasks/t1/complete'), ['m1']);
      expect(server.venues('PUT /shift'), ['m1']);
      await tapOn(tester, find.text('Bar Dos'));
      await tester.pump(const Duration(seconds: 10));
      expect(server.count('POST /tasks/t1/complete'), 1);
    });

    testWidgets('losing access goes back to the choice and says so', (
      tester,
    ) async {
      await harness.open(tester);
      await signIn(tester);
      await tapOn(tester, find.text('Bar Uno'));
      server
        ..account = accountWith([
          merchantJson('m2', 'Bar Dos'),
          merchantJson('m3', 'Bar Tres'),
        ])
        ..reply('GET /tasks', () => apiError(403, 'not_staff'));
      await tester.pump(const Duration(seconds: 5));
      await settle(tester);
      expect(find.text('Ya no tienes acceso a Bar Uno'), findsOneWidget);
      expect(find.text('Bar Uno'), findsNothing);
      expect(find.text('Bar Tres'), findsOneWidget);
      // Once when choosing, and again now.
      expect(server.count('GET /account'), 2);
      expect(harness.session.account, isNotNull);
    });

    for (final (what, reply) in <(String, Reply)>[
      ('done', () => http.Response('', 204)),
      // An earlier attempt had arrived.
      ('already done', () => apiError(403, 'not_staff')),
    ]) {
      testWidgets('leaving one: $what', (tester) async {
        await harness.open(tester);
        await signIn(tester);
        await tapOn(tester, find.text('Bar Uno'));
        await tapOn(tester, find.byTooltip('Tu cuenta'));
        await tester.pumpAndSettle();
        server
          ..reply('POST /leave', reply)
          ..account = accountWith([merchantJson('m2', 'Bar Dos')]);
        await tapOn(tester, button('Dejar este bar'));
        await tester.pumpAndSettle();
        await tapOn(tester, button('Dejar el bar'));
        await tester.pumpAndSettle();
        expect(find.text('Has dejado Bar Uno'), findsOneWidget);
        expect(find.text('Bar Uno'), findsNothing);
      });
    }

    testWidgets('the last manager cannot leave, and is told why', (
      tester,
    ) async {
      server.account = null;
      harness.signedInAs('manager', onShift: false);
      await harness.open(tester);
      await tapOn(tester, find.byTooltip('Tu cuenta'));
      await tester.pumpAndSettle();
      server.reply('POST /leave', () => apiError(409, 'last_manager'));
      await tapOn(tester, button('Dejar este bar'));
      await tester.pumpAndSettle();
      await tapOn(tester, button('Dejar el bar'));
      await tester.pumpAndSettle();
      expect(find.text('Eres la única persona encargada'), findsOneWidget);
    });
  });

  group('invitation', () {
    testWidgets('goes through the sign-up and into the bar', (tester) async {
      server.account = accountWith([]);
      await harness.open(tester);
      await goTo(tester, '/invite#$_token');
      expect(server.bodies('POST /invitations/lookup'), [
        {'token': _token},
      ]);
      expect(find.text('Te invitan a Bar Nuevo'), findsOneWidget);
      expect(find.text('Tu puesto: Camarero/a'), findsOneWidget);
      await fillSignUp(tester);
      expect(find.text('Te invitan a Bar Nuevo'), findsOneWidget);
      await tapOn(tester, button('Aceptar y entrar'));
      expect(server.bodies('POST /invitations/accept'), [
        {'token': _token},
      ]);
      expect(server.venues('GET /me'), ['m9']);
      expect(find.text('Nada por aceptar'), findsOneWidget);
    });

    testWidgets('one that is no use says so and can be left', (tester) async {
      harness.signedInAs('waiter');
      await harness.open(tester);
      server.reply(
        'POST /invitations/lookup',
        () => apiError(404, 'invitation_not_found'),
      );
      await goTo(tester, '/invite#$_token');
      expect(find.text('Esta invitación no sirve'), findsOneWidget);
      await tapOn(tester, button('Continuar sin invitación'));
      expect(find.text('Nada por aceptar'), findsOneWidget);
    });

    testWidgets('it stopped being valid before accepting', (tester) async {
      harness.signedInAs('waiter');
      await harness.open(tester);
      await goTo(tester, '/invite#$_token');
      server.reply(
        'POST /invitations/accept',
        () => apiError(410, 'invitation_invalid'),
      );
      await tapOn(tester, button('Aceptar y entrar'));
      expect(find.text('Esta invitación no sirve'), findsOneWidget);
    });

    testWidgets('who already works there just goes in', (tester) async {
      server.account = accountWith([merchantJson('m5', 'Bar Nuevo')]);
      await harness.open(tester);
      await goTo(tester, '/invite#$_token');
      await tapOn(tester, button('Entrar'));
      await signIn(tester);
      server.reply(
        'POST /invitations/accept',
        () => apiError(409, 'already_member'),
      );
      await tapOn(tester, button('Aceptar y entrar'));
      expect(find.text('Ya trabajas en Bar Nuevo'), findsOneWidget);
      await tapOn(tester, button('Entrar'));
      expect(server.venues('GET /me'), ['m5']);
    });

    testWidgets('it can be pasted', (tester) async {
      server.account = accountWith([]);
      await harness.open(tester);
      await signIn(tester);
      await tapOn(tester, button('Tengo una invitación'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).last,
        'https://staff.example.test/invite#$_token',
      );
      await tapOn(tester, button('Abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Te invitan a Bar Nuevo'), findsOneWidget);
    });
  });

  group('a code', () {
    Future<void> scan(WidgetTester tester) => goTo(tester, '/enter#$_token');
    String key() => harness.store.session['access_token'] as String;

    testWidgets('lets somebody in without an email', (tester) async {
      await harness.open(tester);
      await scan(tester);
      expect(server.bodies('POST /access/lookup'), [
        {'code': _token},
      ]);
      expect(find.text('Hola, Marta'), findsOneWidget);
      // It works once: not until the person says so.
      expect(server.count('POST /access/redeem'), 0);
      await tapOn(tester, button('Entrar como Marta'));
      expect(find.text('Nada por aceptar'), findsOneWidget);
      expect(server.venues('GET /me'), ['m9']);
      expect(key(), matches(RegExp(r'^qr_[\w-]{43}$')));
      expect(server.bodies('POST /access/redeem'), [
        {'code': _token, 'key': key()},
      ]);

      await tapOn(tester, find.byTooltip('Tu cuenta'));
      await tester.pumpAndSettle();
      expect(find.text('Entraste con un QR'), findsOneWidget);
      expect(button('Cambiar tu nombre'), findsNothing);
      expect(button('Cambiar de bar o crear otro'), findsNothing);
      await tapOn(tester, button('Dejar este bar'));
      await tapOn(tester, button('Dejar el bar'));
      expect(find.text('Acceso del personal'), findsOneWidget);
      expect(harness.store.values[StaffSession.storageKey], isEmpty);
    });

    testWidgets('uses the same key again if the answer is lost', (
      tester,
    ) async {
      await harness.open(tester);
      await scan(tester);
      server.reply('POST /access/redeem', offline);
      await tapOn(tester, button('Entrar como Marta'));
      expect(find.text('Sin conexión'), findsOneWidget);
      await tapOn(tester, button('Entrar como Marta'));
      final sent = server.bodies('POST /access/redeem');
      expect(sent, hasLength(2));
      expect(sent.first, sent.last);
      expect(find.text('Nada por aceptar'), findsOneWidget);
    });

    testWidgets('one that is no use says so', (tester) async {
      await harness.open(tester);
      server.reply(
        'POST /access/lookup',
        () => apiError(404, 'access_not_found'),
      );
      await scan(tester);
      expect(find.text('Este QR no sirve'), findsOneWidget);
      await tapOn(tester, button('Continuar sin el QR'));
      expect(find.text('Acceso del personal'), findsOneWidget);
    });

    testWidgets('warns before taking the place of somebody else', (
      tester,
    ) async {
      harness.signedInAs('waiter');
      await harness.open(tester);
      final before = key();
      await scan(tester);
      expect(find.text('Se cerrará la sesión de Ana'), findsOneWidget);
      await tapOn(tester, button('Ahora no'));
      expect(key(), before);
      await scan(tester);
      await tapOn(tester, button('Entrar como Marta'));
      expect(server.count('POST /logout'), 1);
      expect(harness.store.session['account']['name'], 'Marta');
    });

    testWidgets('once revoked, explains it without trying to renew', (
      tester,
    ) async {
      await harness.open(tester);
      await scan(tester);
      await tapOn(tester, button('Entrar como Marta'));
      server.always['GET /tasks'] = () => apiError(401, 'session_expired');
      await tester.pump(const Duration(seconds: 6));
      await settle(tester);
      expect(find.text('Este móvil ya no tiene acceso'), findsOneWidget);
      expect(server.count('POST /refresh'), 0);
    });

    testWidgets('it can be pasted', (tester) async {
      await harness.open(tester);
      await tapOn(tester, button('Tengo una invitación'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).last,
        'https://staff.example.test/enter#$_token',
      );
      await tapOn(tester, button('Abrir'));
      expect(find.text('Hola, Marta'), findsOneWidget);
    });
  });

  testWidgets('signing out leaves nothing behind', (tester) async {
    harness.signedInAs('waiter', onShift: false);
    await harness.open(tester);
    await tapOn(tester, find.byTooltip('Tu cuenta'));
    await tester.pumpAndSettle();
    await tapOn(tester, button('Cerrar sesión'));
    await tester.pumpAndSettle();
    expect(find.text('Acceso del personal'), findsOneWidget);
    expect(addressShown(tester).path, '/entrar');
    expect(harness.store.values[StaffSession.storageKey], isEmpty);
    expect(harness.store.values['staff.member.v1'], isEmpty);
  });
}
