import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:orders_app/staff/device.dart';
import 'package:orders_app/staff/push_alerts.dart';

import 'support.dart';

const _code = 'abcDEF-_0123456789abcDEF-_0123456789abcdefg';
const _card = 'Recibe los avisos con el móvil bloqueado';

void main() {
  late Harness harness;
  late FakeServer server;
  late FakeDevice device;

  setUp(() {
    harness = Harness()..signedInAs('waiter');
    server = harness.server;
    device = harness.device..pushSupport = PushSupport.available;
  });

  /// As if they had been enabled on another day.
  void enabledBefore() {
    harness.preferences.values[PushAlerts.wantedKey] = 'yes';
    device
      ..pushPermission = PushPermission.granted
      ..push = pushAddress(1);
  }

  final registration = {
    'endpoint': pushAddress(1).endpoint,
    'p256dh': 'key-1',
    'auth': 'auth-1',
    'language': 'es',
  };
  final removal = {'endpoint': pushAddress(1).endpoint};

  Future<void> openAccount(WidgetTester tester) async {
    await tapOn(tester, find.byTooltip('Tu cuenta'));
    await tester.pumpAndSettle();
  }

  Finder account(String state) =>
      button('Avisos con el móvil bloqueado: $state');

  group('enabling', () {
    testWidgets('asks only after the tap, registers and offers a test', (
      tester,
    ) async {
      await harness.open(tester);
      expect(find.text(_card), findsOneWidget);
      expect(device.pushLog, isEmpty);
      expect(server.count('PUT /push'), 0);

      final before = server.requests.length;
      await tester.tap(button('Activar avisos'));
      // Before any request: an iPhone only allows it as part of the tap.
      expect(device.pushLog, ['ask']);
      expect(server.requests, hasLength(before));
      await settle(tester);
      await tester.pumpAndSettle();
      expect(device.pushKeys, ['server-key']);
      expect(server.bodies('PUT /push'), [registration]);
      expect(server.venues('PUT /push'), ['m1']);
      expect(find.text(_card), findsNothing);
      expect(tag('Activados en este móvil'), findsOneWidget);
      expect(find.textContaining('modo de concentración'), findsOneWidget);

      await tapOn(tester, button('Probar aviso'));
      expect(server.bodies('POST /push/test'), [removal]);
      expect(find.text('Aviso enviado'), findsOneWidget);
      server.testSent = false;
      await tapOn(tester, button('Probar aviso'));
      expect(find.text('El aviso no ha salido'), findsOneWidget);
      server.reply('POST /push/test', () => apiError(429, 'too_many_requests'));
      await tapOn(tester, button('Probar aviso'));
      expect(find.text('Demasiadas pruebas seguidas'), findsOneWidget);
      server.reply('POST /push/test', offline);
      await tapOn(tester, button('Probar aviso'));
      expect(find.text('No se ha podido probar'), findsOneWidget);
    });

    testWidgets('refused: says how to allow it, and then needs nothing else', (
      tester,
    ) async {
      device.pushAnswer = PushPermission.denied;
      await harness.open(tester);
      await tapOn(tester, button('Activar avisos'));
      expect(find.text('Los avisos están bloqueados'), findsOneWidget);
      expect(server.count('PUT /push'), 0);
      await tapOn(tester, button('Ver cómo'));
      await tester.pumpAndSettle();
      expect(find.textContaining('En Chrome'), findsOneWidget);

      await background(tester);
      device.pushPermission = PushPermission.granted;
      await foreground(tester);
      expect(server.bodies('PUT /push'), [registration]);
      expect(tag('Activados en este móvil'), findsOneWidget);
    });

    testWidgets('blocked on an iPhone has its own steps', (tester) async {
      device
        ..isIPhone = true
        ..pushPermission = PushPermission.denied;
      await harness.open(tester);
      await tapOn(tester, button('Ver cómo'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Ajustes del iPhone'), findsOneWidget);
      expect(find.textContaining('Chrome'), findsNothing);
    });

    testWidgets('closing the question without an answer changes nothing', (
      tester,
    ) async {
      device.pushAnswer = PushPermission.notAsked;
      await harness.open(tester);
      await tapOn(tester, button('Activar avisos'));
      expect(button('Activar avisos'), findsOneWidget);
      expect(server.count('PUT /push'), 0);
      expect(harness.preferences.values[PushAlerts.wantedKey], isNull);
    });

    testWidgets('what fails is said, and can be tried again', (tester) async {
      await harness.open(tester);
      device.newPush = null;
      await tapOn(tester, button('Activar avisos'));
      expect(find.text('No se han podido activar'), findsOneWidget);
      expect(find.textContaining('prueba con Chrome'), findsOneWidget);
      device.newPush = pushAddress(1);
      server.reply('PUT /push', () => apiError(400, 'invalid_request'));
      await tapOn(tester, button('Reintentar'));
      expect(find.textContaining('Este navegador no sirve'), findsOneWidget);
      server.reply('PUT /push', () => apiError(503, 'try_again'));
      await tapOn(tester, button('Reintentar'));
      expect(find.textContaining('El servidor no responde'), findsOneWidget);
      server.reply('PUT /push', offline);
      await tapOn(tester, button('Reintentar'));
      expect(find.textContaining('Sin conexión. Comprueba'), findsOneWidget);
      await tapOn(tester, button('Reintentar'));
      await tester.pumpAndSettle();
      expect(tag('Activados en este móvil'), findsOneWidget);
    });
  });

  group('the test', () {
    late Completer<http.Response> answer;

    /// Presses the button, which waits for [answer].
    Future<void> start(WidgetTester tester) async {
      enabledBefore();
      await harness.open(tester);
      await openAccount(tester);
      await tapOn(tester, account('activados'));
      await tester.pumpAndSettle();
      expect(find.textContaining('a los 5 segundos'), findsOneWidget);
      answer = Completer();
      server.reply('POST /push/test', () => answer.future);
      await tapOn(tester, button('Probar aviso'));
      expect(find.text('Bloquea el móvil ahora'), findsOneWidget);
      expect(find.textContaining('a los 5 segundos'), findsOneWidget);
      expect(button('Enviando…'), findsOneWidget);
    }

    const failures = [
      'No se ha podido probar',
      'El aviso no ha salido',
      'Demasiadas pruebas seguidas',
    ];

    void expectAsks() {
      expect(find.text('¿Te ha llegado el aviso?'), findsOneWidget);
      expect(button('Probar aviso'), findsOneWidget);
      for (final failure in failures) {
        expect(find.text(failure), findsNothing);
      }
    }

    testWidgets('says to lock the phone, and waits for the server', (
      tester,
    ) async {
      await start(tester);
      // More than any other request may take.
      await tester.pump(const Duration(seconds: 17));
      expect(find.text('Bloquea el móvil ahora'), findsOneWidget);
      answer.complete(json({'sent': true}));
      await settle(tester);
      expect(find.text('Aviso enviado'), findsOneWidget);
    });

    testWidgets('asks if locking the phone has cut the connection', (
      tester,
    ) async {
      await start(tester);
      await background(tester);
      answer.completeError(http.ClientException('Load failed'));
      await foreground(tester);
      expectAsks();
    });

    testWidgets('asks if the answer never comes', (tester) async {
      await start(tester);
      await tester.pump(const Duration(seconds: 21));
      expectAsks();
    });

    testWidgets('does not wait for an answer on the way back, but takes it', (
      tester,
    ) async {
      await start(tester);
      await background(tester);
      await tester.pump(const Duration(seconds: 8));
      await foreground(tester);
      await tester.pump(const Duration(seconds: 1));
      expectAsks();
      answer.complete(json({'sent': false}));
      await settle(tester);
      expect(find.text('El aviso no ha salido'), findsOneWidget);
    });

    testWidgets('a late answer does not touch the next test', (tester) async {
      await start(tester);
      final first = answer;
      await background(tester);
      await tester.pump(const Duration(seconds: 8));
      await foreground(tester);
      await tester.pump(const Duration(seconds: 1));
      answer = Completer();
      server.reply('POST /push/test', () => answer.future);
      await tapOn(tester, button('Probar aviso'));
      first.complete(json({'sent': false}));
      await settle(tester);
      expect(find.text('Bloquea el móvil ahora'), findsOneWidget);
      answer.complete(json({'sent': true}));
      await settle(tester);
      expect(find.text('Aviso enviado'), findsOneWidget);
    });

    testWidgets('back before it is sent, it is still waiting', (tester) async {
      await start(tester);
      await background(tester);
      await tester.pump(const Duration(seconds: 1));
      await foreground(tester);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Bloquea el móvil ahora'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expectAsks();
      answer.complete(json({'sent': true}));
      await settle(tester);
      expect(find.text('Aviso enviado'), findsOneWidget);
    });
  });

  group('the offer', () {
    testWidgets('can be closed, and stays in the account', (tester) async {
      await harness.open(tester);
      await tapOn(tester, find.byTooltip('Ahora no'));
      expect(find.text(_card), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await harness.open(tester);
      expect(find.text(_card), findsNothing);
      await openAccount(tester);
      await tapOn(tester, account('desactivados'));
      await tester.pumpAndSettle();
      expect(find.textContaining('mientras estás en turno'), findsOneWidget);
      await tapOn(tester, button('Activar avisos'));
      expect(server.count('PUT /push'), 1);
    });

    testWidgets('is not for a waiter off shift', (tester) async {
      harness.signedInAs('waiter', onShift: false);
      await harness.open(tester);
      expect(find.text(_card), findsNothing);
      await openAccount(tester);
      expect(account('desactivados'), findsOneWidget);
    });

    testWidgets('is for a manager off shift, who gets the late ones', (
      tester,
    ) async {
      harness.signedInAs('manager', onShift: false);
      await harness.open(tester);
      expect(find.text(_card), findsOneWidget);
      expect(
        find.textContaining('nadie los acepta en 2 minutos'),
        findsOneWidget,
      );
      await tapOn(tester, button('Activar avisos'));
      await tester.pumpAndSettle();
      expect(server.count('PUT /push'), 1);
      expect(find.textContaining('nadie acepte en 2 minutos'), findsOneWidget);
    });

    testWidgets('does not exist if the server does not send them', (
      tester,
    ) async {
      server.pushKey = null;
      await harness.open(tester);
      expect(find.text(_card), findsNothing);
      await openAccount(tester);
      expect(find.textContaining('móvil bloqueado'), findsNothing);
      expect(device.pushLog, isEmpty);
    });

    testWidgets('nor where the browser cannot, or on a tablet', (tester) async {
      device.pushSupport = PushSupport.none;
      await harness.open(tester);
      expect(find.text(_card), findsNothing);
      await tester.pumpWidget(const SizedBox());

      device.pushSupport = PushSupport.available;
      harness.signedInAs('station');
      await harness.open(tester);
      await openAccount(tester);
      expect(find.textContaining('móvil bloqueado'), findsNothing);
      expect(server.count('GET /push'), 0);
      expect(server.count('PUT /push'), 0);
    });
  });

  group('at 320 px with large text', () {
    setUpAll(loadFonts);

    /// What does not fit fails the test on its own.
    Future<void> prepare(WidgetTester tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
    }

    for (final (name, support, permission, action) in const [
      ('off', PushSupport.available, PushPermission.notAsked, 'Activar avisos'),
      ('blocked', PushSupport.available, PushPermission.denied, 'Ver cómo'),
      ('iPhone', PushSupport.needsInstall, PushPermission.notAsked, 'Ver cómo'),
    ]) {
      testWidgets('$name fits', (tester) async {
        await prepare(tester);
        device
          ..pushSupport = support
          ..pushPermission = permission;
        await harness.open(tester);
        await tapOn(tester, button(action));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        if (name != 'off') return;
        await tapOn(tester, button('Probar aviso'));
        expect(find.text('Aviso enviado'), findsOneWidget);
      });
    }

    testWidgets('a problem fits in the card', (tester) async {
      await prepare(tester);
      device.newPush = null;
      await harness.open(tester);
      await tapOn(tester, button('Activar avisos'));
      expect(find.text('No se han podido activar'), findsOneWidget);
      expect(button('Reintentar'), findsOneWidget);
    });
  });

  group('once enabled', () {
    testWidgets('registers again on start, without asking', (tester) async {
      enabledBefore();
      await harness.open(tester);
      expect(device.pushLog, isEmpty);
      expect(server.bodies('PUT /push'), [registration]);
      expect(find.text(_card), findsNothing);
      // Nor on each return, unless something has changed.
      await background(tester);
      await foreground(tester);
      expect(server.count('PUT /push'), 1);
    });

    testWidgets('starts without a connection and registers later', (
      tester,
    ) async {
      enabledBefore();
      server.reply('GET /push', offline);
      await harness.open(tester);
      expect(server.count('PUT /push'), 0);
      expect(find.text(_card), findsNothing);
      await tester.pump(const Duration(seconds: 36));
      await settle(tester);
      expect(server.count('PUT /push'), 1);
    });

    testWidgets('registers the new address when the browser changes it', (
      tester,
    ) async {
      enabledBefore();
      await harness.open(tester);
      device.push = pushAddress(2);
      device.onPushChanged!();
      await settle(tester);
      // Or without a message, on the way back to the app.
      await background(tester);
      device.push = pushAddress(3);
      await foreground(tester);
      expect(
        [for (final body in server.bodies('PUT /push')) (body! as Map)['auth']],
        ['auth-1', 'auth-2', 'auth-3'],
      );
      expect(device.pushLog, isEmpty);
    });

    testWidgets('can be turned off on this phone', (tester) async {
      enabledBefore();
      await harness.open(tester);
      await openAccount(tester);
      await tapOn(tester, account('activados'));
      await tester.pumpAndSettle();
      await tapOn(tester, button('Desactivar en este móvil'));
      await tester.pumpAndSettle();
      await tapOn(tester, button('Desactivar'));
      await tester.pumpAndSettle();
      expect(server.bodies('POST /push/remove'), [removal]);
      expect(device.push, isNull);
      expect(button('Activar avisos'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await harness.open(tester);
      expect(server.count('PUT /push'), 1);
      expect(find.text(_card), findsNothing);
    });

    testWidgets('a manager who ends the shift is told what still arrives', (
      tester,
    ) async {
      harness.signedInAs('manager');
      enabledBefore();
      await harness.open(tester);
      await tapOn(tester, find.text('En turno'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('lleve 2 minutos sin aceptar'),
        findsOneWidget,
      );
    });
  });

  group('on another venue', () {
    setUp(() {
      server.account = {
        'name': 'Ana',
        'merchants': [
          merchantJson('m1', 'Bar Uno'),
          merchantJson('m2', 'Bar Dos'),
        ],
      };
      harness.signedInAs('waiter');
      harness.preferences.values['staff.merchant'] = 'm1';
      enabledBefore();
    });

    testWidgets('registers there too, and keeps the first one', (tester) async {
      await harness.open(tester);
      await openAccount(tester);
      await tapOn(tester, button('Cambiar de bar o crear otro'));
      await tester.pumpAndSettle();
      await tapOn(tester, button('Cambiar y seguir en turno'));
      await tester.pumpAndSettle();
      await tapOn(tester, find.text('Bar Dos'));
      await tester.pumpAndSettle();
      expect(server.venues('PUT /push'), ['m1', 'm2']);
      expect(server.count('POST /push/remove'), 0);
      expect(device.push, isNotNull);
      expect(device.pushLog, isEmpty);
    });

    testWidgets('leaving one for good removes the phone only there', (
      tester,
    ) async {
      await harness.open(tester);
      await openAccount(tester);
      await tapOn(tester, button('Dejar este bar'));
      await tapOn(tester, button('Dejar el bar'));
      await tester.pumpAndSettle();
      expect(server.venues('POST /push/remove'), ['m1']);
      final routes = server.routes;
      expect(
        routes.indexOf('POST /push/remove'),
        lessThan(routes.indexOf('POST /leave')),
      );
      expect(device.push, isNotNull);
    });

    testWidgets('if leaving fails, the phone is registered again', (
      tester,
    ) async {
      await harness.open(tester);
      server.reply('POST /leave', offline);
      await openAccount(tester);
      await tapOn(tester, button('Dejar este bar'));
      await tapOn(tester, button('Dejar el bar'));
      await settle(tester);
      expect(server.count('POST /push/remove'), 1);
      expect(server.count('PUT /push'), 2);
    });
  });

  group('signing out', () {
    Future<void> signOut(WidgetTester tester) async {
      await openAccount(tester);
      await tapOn(tester, button('Salir y seguir en turno'));
    }

    void expectNothingLeft() {
      expect(find.text('Acceso del personal'), findsOneWidget);
      expect(device.push, isNull);
      expect(harness.preferences.values[PushAlerts.wantedKey], isEmpty);
    }

    testWidgets('tells the server first, and the next person starts without', (
      tester,
    ) async {
      enabledBefore();
      await harness.open(tester);
      await signOut(tester);
      await tester.pumpAndSettle();
      expectNothingLeft();
      final routes = server.routes;
      expect(server.bodies('POST /push/remove'), [removal]);
      expect(
        routes.indexOf('POST /push/remove'),
        lessThan(routes.indexOf('POST /logout')),
      );

      await tester.enterText(find.bySemanticsLabel('Correo'), 'eva@bar.test');
      await tester.enterText(find.bySemanticsLabel('Contraseña'), 'una-larga');
      await tapOn(tester, button('Entrar'));
      expect(find.text(_card), findsOneWidget);
      expect(server.count('PUT /push'), 1);
    });

    testWidgets('never waits long for the server', (tester) async {
      enabledBefore();
      await harness.open(tester);
      server.reply(
        'POST /push/remove',
        () => Completer<http.Response>().future,
      );
      await signOut(tester);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expectNothingLeft();
      // The request that never ends.
      await tester.pump(const Duration(seconds: 15));
    });

    testWidgets('also when the session is lost', (tester) async {
      enabledBefore();
      await harness.open(tester);
      for (final route in ['GET /tasks', 'POST /refresh']) {
        server.always[route] = () => apiError(401, 'session_expired');
      }
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expectNothingLeft();
    });

    testWidgets('also when somebody else comes in with a code', (tester) async {
      enabledBefore();
      await harness.open(tester);
      await goTo(tester, '/enter#$_code');
      expect(device.push, isNotNull);
      await tapOn(tester, button('Entrar como Marta'));
      expect(device.push, isNull);
      expect(server.count('PUT /push'), 1);
      await openAccount(tester);
      expect(account('desactivados'), findsOneWidget);
    });
  });

  group('on an iPhone', () {
    setUp(() {
      device
        ..isIPhone = true
        ..pushSupport = PushSupport.needsInstall;
    });

    testWidgets('in Safari, says how to add it to the Home Screen', (
      tester,
    ) async {
      await harness.open(tester);
      expect(find.textContaining('En iPhone, antes hay que'), findsOneWidget);
      await tapOn(tester, button('Ver cómo'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Añadir a pantalla de inicio'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Entra otra vez con tu correo'),
        findsOneWidget,
      );
      expect(device.pushLog, isEmpty);
    });

    testWidgets('offers the link before the code is used in Safari', (
      tester,
    ) async {
      harness = Harness();
      harness.device
        ..isIPhone = true
        ..pushSupport = PushSupport.needsInstall;
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      await harness.open(tester);
      await goTo(tester, '/enter#$_code');
      await tapOn(tester, button('Copiar enlace'));
      expect(copied, 'https://staff.example.test/enter#$_code');
      expect(find.textContaining('Tengo una invitación'), findsOneWidget);
      expect(harness.server.count('POST /access/redeem'), 0);

      // Those who prefer the browser go on as always.
      await tapOn(tester, button('Entrar como Marta'));
      expect(harness.server.count('POST /access/redeem'), 1);
      await tapOn(tester, find.byTooltip('Tu cuenta'));
      await tester.pumpAndSettle();
      await tapOn(tester, account('desactivados'));
      expect(find.textContaining('Pide otro enlace'), findsOneWidget);
    });

    testWidgets('from the Home Screen, asks to paste the link', (tester) async {
      harness = Harness();
      harness.device
        ..isIPhone = true
        ..pushSupport = PushSupport.available;
      await harness.open(tester);
      expect(find.textContaining('cópialo sin abrirlo'), findsOneWidget);
      await goTo(tester, '/enter#$_code');
      expect(button('Copiar enlace'), findsNothing);
    });

    testWidgets('a tablet of the kitchen is not offered any of it', (
      tester,
    ) async {
      harness = Harness();
      harness.device.pushSupport = PushSupport.needsInstall;
      harness.server.always['POST /access/lookup'] = () => json({
        'merchant_name': 'Bar Nuevo',
        'name': 'Cocina',
        'role': 'station',
        'has_alerts': true,
      });
      await harness.open(tester);
      await goTo(tester, '/enter#$_code');
      expect(button('Copiar enlace'), findsNothing);
    });

    testWidgets('nothing is offered if the server sends no alerts', (
      tester,
    ) async {
      harness = Harness();
      harness.device.pushSupport = PushSupport.needsInstall;
      harness.server.always['POST /access/lookup'] = () => json({
        'merchant_name': 'Bar Nuevo',
        'name': 'Marta',
        'role': 'waiter',
        'has_alerts': false,
      });
      await harness.open(tester);
      await goTo(tester, '/enter#$_code');
      expect(button('Entrar como Marta'), findsOneWidget);
      expect(button('Copiar enlace'), findsNothing);
    });
  });
}
