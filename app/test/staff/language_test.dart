import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:orders_app/customer/saved_state.dart' as customer;
import 'package:orders_app/shared/language.dart';
import 'package:orders_app/staff/chosen_language.dart';
import 'package:orders_app/staff/device.dart';
import 'package:orders_app/staff/push_alerts.dart';

import 'support.dart';

void main() {
  late Harness harness;
  late FakeServer server;

  setUp(() {
    harness = Harness();
    server = harness.server;
  });
  tearDown(() => language.value = Language.es);

  /// As `startStaff` does it.
  Future<void> start(WidgetTester tester) async {
    language.value = await readStaffLanguage(harness.preferences);
    await harness.open(tester);
  }

  Future<void> chooseInAccount(WidgetTester tester, Language other) async {
    await tapOn(tester, find.byTooltip(tr('Tu cuenta', 'Your account')));
    await tester.pumpAndSettle();
    await tapOn(tester, button(other.label));
    await tester.pumpAndSettle();
  }

  testWidgets('Spanish until it is changed, whatever the phone is in', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('en', 'GB')];
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await start(tester);
    expect(find.text('Acceso del personal'), findsOneWidget);
    expect(harness.device.pageLanguage, Language.es);
    expect(harness.preferences.values, isEmpty);
  });

  testWidgets('changed before signing in, keeps what is typed and is kept', (
    tester,
  ) async {
    await start(tester);
    await tester.enterText(find.byType(TextField).first, 'ana@bar.test');
    await tapOn(tester, button('English'));
    expect(find.text('Staff sign-in'), findsOneWidget);
    expect(find.text('ana@bar.test'), findsOneWidget);
    expect(harness.device.pageLanguage, Language.en);

    await tester.enterText(find.byType(TextField).last, 'x');
    await tapOn(tester, button('Sign in'));
    expect(find.text('Alerts'), findsWidgets);

    await tapOn(tester, find.byTooltip('Your account'));
    await tester.pumpAndSettle();
    await tapOn(tester, button('End shift and sign out'));
    await tester.pumpAndSettle();
    expect(find.text('Staff sign-in'), findsOneWidget);

    // The next time.
    await tester.pumpWidget(const SizedBox());
    language.value = Language.es;
    await start(tester);
    expect(find.text('Staff sign-in'), findsOneWidget);
    await tapOn(tester, button('Español'));
    expect(find.text('Acceso del personal'), findsOneWidget);
    expect(await readStaffLanguage(harness.preferences), Language.es);
  });

  testWidgets('an error on the screen changes too', (tester) async {
    await start(tester);
    server.reply('POST /login', () => apiError(401, 'invalid_credentials'));
    await tester.enterText(find.byType(TextField).first, 'ana@bar.test');
    await tester.enterText(find.byType(TextField).last, 'x');
    await tapOn(tester, button('Entrar'));
    expect(find.text('Correo o contraseña incorrectos'), findsOneWidget);
    await tapOn(tester, button('English'));
    expect(find.text('Wrong email or password'), findsOneWidget);
  });

  for (final address in [
    '/sign-up',
    '/invite#abcDEF-_0123456789abcDEF-_0123456789abcdefg',
    '/enter#abcDEF-_0123456789abcDEF-_0123456789abcdefg',
  ]) {
    testWidgets('can be chosen at ${address.split('#').first}', (tester) async {
      await start(tester);
      await goTo(tester, address);
      await tapOn(tester, button('English'));
      expect(button('Español'), findsOneWidget);
    });
  }

  for (final role in ['waiter', 'station', 'manager']) {
    testWidgets('can be chosen in the account of a $role', (tester) async {
      harness.signedInAs(role);
      await start(tester);
      await chooseInAccount(tester, Language.en);
      // The dialog is still open.
      expect(button('Sign out and stay on shift'), findsOneWidget);
      expect(await readStaffLanguage(harness.preferences), Language.en);
      await tapOn(tester, button('Back'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Your account'), findsOneWidget);
    });
  }

  testWidgets('the open form keeps what is typed', (tester) async {
    harness.signedInAs('manager');
    server.panel.sections = [
      sectionJson('s1', 'Cafés', products: [productJson('p1', 'Cortado')]),
    ];
    await start(tester);
    await goTo(tester, '/manage/menu/s1/p1');
    await tester.enterText(find.text('Cortado'), 'Cortado doble');
    await tester.pump();
    await chooseInAccount(tester, Language.en);
    await tapOn(tester, button('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Edit product'), findsWidgets);
    expect(find.text('Cortado doble'), findsOneWidget);
    expect(addressShown(tester).path, '/manage/menu/s1/p1');
    // What the venue wrote is not translated.
    expect(find.text('Cafés'), findsWidgets);
  });

  testWidgets('the calendar starts on Monday, with British dates', (
    tester,
  ) async {
    language.value = Language.en;
    await harness.open(tester);
    final texts = MaterialLocalizations.of(
      tester.element(find.byType(TextField).first),
    );
    final day = DateTime(2026, 12, 24);
    expect(texts.firstDayOfWeekIndex, 1);
    expect(texts.formatMediumDate(day), 'Thu, 24 Dec');
    expect(texts.formatFullDate(day), 'Thursday, 24 December 2026');
  });

  test('has nothing to do with the language of the customers', () async {
    final store = FakeStore();
    await writeStaffLanguage(store, Language.en);
    expect(await customer.readLanguage(store), isNull);
    await customer.writeLanguage(store, Language.es);
    expect(await readStaffLanguage(store), Language.en);
  });

  group('alerts', () {
    setUp(() {
      harness
        ..signedInAs('waiter')
        ..device.pushSupport = PushSupport.available;
    });

    void enabledBefore() {
      harness.preferences.values[PushAlerts.wantedKey] = 'yes';
      harness.device
        ..pushPermission = PushPermission.granted
        ..push = pushAddress(1);
    }

    List<Object?> sent() => [
      for (final body in server.bodies('PUT /push')) (body! as Map)['language'],
    ];

    testWidgets('are asked for again in the new language', (tester) async {
      enabledBefore();
      await start(tester);
      expect(sent(), ['es']);
      language.value = Language.en;
      await settle(tester);
      expect(sent(), ['es', 'en']);
      expect(server.venues('PUT /push'), ['m1', 'm1']);
    });

    testWidgets(
      'changed while the phone is being registered, the last one wins',
      (tester) async {
        enabledBefore();
        final answer = Completer<http.Response>();
        server.reply('PUT /push', () => answer.future);
        await start(tester);
        expect(sent(), ['es']);
        language.value = Language.en;
        await settle(tester);
        // One at a time: the server cannot get them in another order.
        expect(sent(), ['es']);
        answer.complete(http.Response('', 204));
        await settle(tester);
        expect(sent(), ['es', 'en']);
      },
    );

    testWidgets('are not turned on by a change of language', (tester) async {
      await start(tester);
      language.value = Language.en;
      await settle(tester);
      expect(sent(), isEmpty);
    });

    testWidgets('without connection, the next start tells the server', (
      tester,
    ) async {
      enabledBefore();
      await start(tester);
      server.reply('PUT /push', offline);
      language.value = Language.en;
      await settle(tester);
      expect(sent(), ['es', 'en']);

      await tester.pumpWidget(const SizedBox());
      await start(tester);
      expect(sent(), ['es', 'en', 'en']);
    });

    testWidgets('without connection, tries again later on its own', (
      tester,
    ) async {
      enabledBefore();
      await start(tester);
      server.reply('PUT /push', offline);
      language.value = Language.en;
      await settle(tester);
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(sent(), ['es', 'en', 'en']);
    });
  });
}
