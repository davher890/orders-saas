import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orders_app/shared/language.dart';
import 'package:orders_app/staff/device.dart';

import 'source_texts.dart';
import 'support.dart';

/// Whether [element] is a page or a dialog with more than what fits.
bool _scrolls(Element element) {
  if (element.widget is! SingleChildScrollView) return false;
  var more = false;
  void visit(Element child) {
    if (child is StatefulElement && child.state is ScrollableState) {
      more = (child.state as ScrollableState).position.maxScrollExtent > 0;
    } else {
      child.visitChildren(visit);
    }
  }

  element.visitChildren(visit);
  return more;
}

/// What the app says in the language on screen where it would say [spanish].
Finder _says(String spanish, Finder Function(String text) find) {
  if (language.value == Language.es) return find(spanish);
  // The same words may be said in more than one way.
  final found = englishFor(spanish).map(find);
  expect(found, isNotEmpty, reason: 'No translation of "$spanish"');
  return found.firstWhere(
    (finder) => finder.evaluate().isNotEmpty,
    orElse: () => found.first,
  );
}

Finder _text(String spanish) => _says(spanish, find.text);
Finder _button(String spanish) => _says(spanish, button);
Finder _tooltip(String spanish) => _says(spanish, find.byTooltip);

/// Everything that can be read on the screen, or heard.
Iterable<String> _shown(WidgetTester tester) sync* {
  for (final widget in tester.allWidgets) {
    yield* switch (widget) {
      RichText(:final text) => [text.toPlainText()],
      Tooltip(:final message?) => [message],
      Semantics(:final properties) => [
        ?properties.label,
        ?properties.value,
        ?properties.hint,
      ],
      _ => const <String>[],
    };
  }
}

/// Only what the venue wrote stays in Spanish.
void _checkNothingInSpanish(WidgetTester tester, FakeServer server) {
  final written = {
    ...server.written,
    // Typed in these tests, and the name of the other language.
    'Terraza', 'Marta', Language.es.label,
  }.toList()..sort((a, b) => b.length.compareTo(a.length));
  // Whole words only: `served` is a status of the server.
  final venue = RegExp(
    '(?<![a-zà-ü])(${written.map(RegExp.escape).join('|')})(?![a-zà-ü])',
    caseSensitive: false,
  );
  for (final text in _shown(tester)) {
    expect(
      spanishIn(text.replaceAll(venue, ' ')),
      isNull,
      reason: 'In "$text"',
    );
  }
}

void main() {
  setUpAll(loadFonts);
  tearDown(() => language.value = Language.es);

  testWidgets(
    'in English, the tab of the panel fits in one line on the narrowest phone',
    (tester) async {
      language.value = Language.en;
      final harness = Harness()..signedInAs('manager');
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 700);
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await harness.open(tester);

      double lines(Finder text) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: text, matching: find.byType(RichText)).first,
        );
        return paragraph.size.height /
            paragraph.getFullHeightForCaret(const TextPosition(offset: 0));
      }

      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await settle(tester);
      final tab = find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Manage'),
      );
      expect(lines(tab), lessThan(1.5));
    },
  );

  for (final (width, height, scale) in const [
    (320.0, 568.0, 1.0),
    (360.0, 640.0, 1.0),
    (360.0, 640.0, 2.0),
    (640.0, 360.0, 1.0),
    (800.0, 1280.0, 1.0),
    (1280.0, 800.0, 1.0),
    (1280.0, 800.0, 2.0),
    (1920.0, 1080.0, 1.0),
  ]) {
    for (final spoken in Language.values) {
      final size =
          '${width.toInt()}x${height.toInt()} at x$scale in ${spoken.name}';
      late Harness harness;

      Future<void> prepare(WidgetTester tester) async {
        language.value = spoken;
        harness = Harness();
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, height);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
      }

      Future<void> check(WidgetTester tester) async {
        if (spoken == Language.en) {
          _checkNothingInSpanish(tester, harness.server);
        }
        // Not androidTapTargetGuideline: it measures only the part of a button
        // that is inside the scroll view.
        final targets = find.byWidgetPredicate(
          (widget) => widget is ButtonStyleButton || widget is InkResponse,
        );
        for (final target in targets.evaluate()) {
          expect(target.size!.shortestSide, greaterThanOrEqualTo(48));
        }
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        // Of a text cut by the edge of the scroll view there may be only the border
        // around it. It has to be right in one of these places.
        for (var attempt = 1; ; attempt++) {
          final result = await textContrastGuideline.evaluate(tester);
          if (result.passed) break;
          if (attempt == 4) fail(result.reason!);
          await tester.drag(
            // Not one of the text fields, which scroll too.
            find.byType(SingleChildScrollView).evaluate().isEmpty
                ? find.byType(Scrollable).last
                : find.byElementPredicate(_scrolls).last,
            Offset(0, attempt.isOdd ? 40 : -65),
            warnIfMissed: false,
          );
          await settle(tester);
        }
      }

      testWidgets('manager screens fit $size', (tester) async {
        await prepare(tester);
        final server = harness.server;
        harness.device.pushSupport = PushSupport.available;
        await harness.open(tester);
        server.reply('POST /login', () => apiError(401, 'invalid_credentials'));
        await tester.enterText(find.byType(TextField).first, 'ana@bar.test');
        await tester.enterText(find.byType(TextField).last, 'x');
        await tapOn(tester, _button('Entrar'));
        await check(tester);

        server
          ..member = staffJson(role: 'manager')
          ..tasks = [
            taskJson(
              't1',
              table: 'Terraza junto a la fuente 12',
              newPhone: true,
            ),
            taskJson('t2', kind: 'confirm_session', mine: true, minutes: 95),
            taskJson('t3', mine: true),
            taskJson('t4', by: 'Maximiliano José'),
            taskJson('t5', kind: 'bill', mine: true),
          ]
          ..tables = [
            tableJson('Terraza junto a la fuente 12', status: 'open'),
            tableJson('Terraza 2'),
            tableJson('Terraza 4', status: 'bill_requested'),
            tableJson('Terraza 3', status: 'pending', newPhone: true),
          ]
          ..items = [
            stationItemJson('a', notes: 'Sin azúcar y con hielo aparte'),
            stationItemJson('b', status: 'preparing'),
            stationItemJson('c', order: 'o2', table: 'Terraza 2'),
            stationItemJson('d', order: 'o3', status: 'ready'),
          ];
        await tapOn(tester, _button('Entrar'));
        await check(tester);
        await tapOn(tester, _button('Activar avisos'));
        await tester.pumpAndSettle();
        await tapOn(tester, _button('Probar aviso'));
        await check(tester);
        await tapOn(tester, _button('Hecho'));
        await tester.pumpAndSettle();
        // Something wrong at the same time takes the most space.
        server.always['GET /tasks'] = offline;
        server.reply('POST /tasks/t3/complete', offline);
        await tapOn(tester, _button('Entregado').first);
        await check(tester);
        await tester.pump(undoWindow);
        await settle(tester);
        await check(tester);

        await tapOn(tester, _tooltip('Tu cuenta'));
        await tester.pumpAndSettle();
        await check(tester);
        await tapOn(tester, _button('Volver'));
        await tester.pumpAndSettle();
        server.always.clear();

        await tapOn(tester, _text('Mesas'));
        await check(tester);
        server.detail = detailJson(newPhone: true);
        await tapOn(tester, find.text('Terraza junto a la fuente 12'));
        await check(tester);
        for (final ids in [
          ['a'],
          ['a', 'b'],
        ]) {
          server.reply(
            'POST /sessions/session-1/close',
            () => apiError(409, 'unserved_items', unservedJson(ids)),
          );
        }
        await tapOn(tester, _button('Cambiar de mesa'));
        await tester.pumpAndSettle();
        await check(tester);
        await tapOn(tester, _button('Volver'));
        await tester.pumpAndSettle();
        await tapOn(tester, _button('Dividir la cuenta'));
        await tester.pumpAndSettle();
        await check(tester);
        await tapOn(tester, _text('Por artículos'));
        await tester.pumpAndSettle();
        await check(tester);
        await tapOn(tester, _button('Volver'));
        await tester.pumpAndSettle();
        await tapOn(tester, _button('Resumen para el TPV'));
        await tester.pumpAndSettle();
        await check(tester);
        await tapOn(tester, _button('Volver'));
        await tester.pumpAndSettle();
        await tapOn(tester, find.byIcon(Icons.pause_circle_outline).first);
        await tester.pumpAndSettle();
        await check(tester);
        await tapOn(tester, _button('30 minutos'));
        await tester.pumpAndSettle();
        await check(tester);
        await tapOn(tester, _button('Cerrar mesa'));
        await check(tester);
        await tapOn(tester, _button('Cancelarlo y cerrar'));
        await tapOn(tester, _button('Cancelarlo y cerrar'));
        await tester.pumpAndSettle();
        expect(_text('La lista ha cambiado'), findsOneWidget);
        await check(tester);
        await tapOn(tester, _button('Volver'));
        await tester.pumpAndSettle();

        await tapOn(tester, _text('Barra'));
        await check(tester);
      });

      testWidgets('account screens fit $size', (tester) async {
        await prepare(tester);
        final server = harness.server
          ..account = {'name': null, 'merchants': <Object>[]};
        await harness.open(tester);
        await tapOn(tester, _button('Crear cuenta'));
        await tapOn(tester, _button('Crear cuenta'));
        await check(tester);
        server.reply('POST /sign-up', () => apiError(409, 'email_taken'));
        final fields = find.byType(TextField);
        await tester.enterText(fields.at(0), 'ana@bar.test');
        await tester.enterText(fields.at(1), 'Ana');
        await tester.enterText(fields.at(2), 'una-larga');
        await tester.pumpAndSettle();
        await tapOn(tester, _button('Crear cuenta'));
        await check(tester);
        await tapOn(tester, _button('Crear cuenta'));
        await tapOn(tester, _button('Continuar'));
        await check(tester);
        await tester.enterText(find.byType(TextField), 'Ana');
        await tapOn(tester, _button('Continuar'));
        await check(tester);
        await goTo(
          tester,
          '/invite#abcDEF-_0123456789abcDEF-_0123456789abcdefg',
        );
        await check(tester);
        await tapOn(tester, _button('Ahora no'));
        harness.device
          ..isIPhone = true
          ..pushSupport = PushSupport.needsInstall;
        await goTo(
          tester,
          '/enter#abcDEF-_0123456789abcDEF-_0123456789abcdefg',
        );
        await check(tester);
        await tapOn(tester, _button('Ahora no'));
        server.account = {
          'name': 'Ana',
          'merchants': [
            merchantJson('m1', 'Cafetería Restaurante La Gaviota del Puerto'),
            merchantJson('m2', 'Bar Dos', 'manager'),
          ],
        };
        await harness.session.loadAccount();
        await settle(tester);
        await check(tester);
        await tapOn(tester, _button('Crear un bar'));
        await tapOn(tester, _button('Crear bar'));
        await check(tester);
      });

      testWidgets('long amounts and the change of currency fit $size', (
        tester,
      ) async {
        await prepare(tester);
        harness.signedInAs('manager');
        final server = harness.server;
        server.account = {
          'name': 'Ana',
          'merchants': [
            merchantJson('m1', 'Bar de Buenos Aires', 'manager'),
            merchantJson('m2', 'Bar de Bogotá', 'manager'),
          ],
        };
        server.panel
          ..currency = 'ARS'
          ..sections = [
            sectionJson(
              's1',
              'Carta',
              products: [
                productJson(
                  'p1',
                  'Bocadillo de calamares con alioli',
                  price: 123456789,
                  groups: [groupJson()],
                ),
              ],
            ),
          ]
          ..stats = {
            'm1': statsJson(
              sales: 12345678950,
              tables: 11,
              now: nowJson(),
              currency: 'ARS',
            ),
            'm2': statsJson(sales: 98765432100, tables: 11, currency: 'COP'),
          };
        await harness.session.restore();
        await harness.session.loadAccount();
        await harness.open(tester);
        await tapOn(tester, find.text('Bar de Buenos Aires'));
        for (final place in ['stats', 'menu/s1', 'menu/s1/p1']) {
          await goTo(tester, '/manage/$place');
          await check(tester);
        }
        await goTo(tester, '/manage');
        await tapOn(tester, _text('Divisa'));
        await tester.pumpAndSettle();
        await check(tester);
        await tapOn(tester, find.textContaining('(CLP)'));
        await tapOn(tester, _button('Continuar'));
        await check(tester);
      });

      testWidgets('panel screens fit $size', (tester) async {
        await prepare(tester);
        harness.signedInAs('manager', onShift: false);
        final panel = harness.server.panel;
        Future<void> visit(String address) async {
          await goTo(tester, address);
          await check(tester);
        }

        await harness.open(tester);
        for (final empty in ['', '/tables', '/menu', '/staff', '/orders']) {
          await visit('/manage$empty');
        }
        await visit('/manage/orders/history');
        await visit('/manage/stats');

        panel
          ..stats = {
            'm1': statsJson(
              sales: 1234567,
              tables: 112,
              now: nowJson(onShift: 0, late: 12),
              weekAgo: 987654,
            ),
          }
          ..tables = [
            managedTableJson('t1', 'Terraza junto a la fuente 12'),
            managedTableJson('t2', 'Terraza 2', status: 'open'),
            managedTableJson('t3', 'Terraza 3', active: false),
          ]
          ..sections = [
            sectionJson(
              's1',
              'Bocadillos calientes y fríos',
              products: [
                productJson(
                  'p1',
                  'Bocadillo de calamares con alioli',
                  price: 1250,
                  groups: [groupJson(available: false)],
                ),
                productJson('p2', 'Agua', available: false),
                productJson('p3', 'Tónica', active: false),
              ],
            ),
            sectionJson('s2', 'Postres'),
            sectionJson('s3', 'Menús de verano', active: false),
          ]
          ..staff = [
            personJson('me', 'Ana', role: 'manager', me: true),
            personJson('m', 'Maximiliano José', onShift: true, tasks: 3),
            personJson('gone', null, active: false),
          ]
          ..invitations = [invitationJson('i1', 'station')]
          ..active = [
            orderSessionJson(
              'a',
              'Terraza junto a la fuente 12',
              status: 'open',
            ),
            orderSessionJson('b', 'Terraza 2', status: 'pending'),
          ]
          ..history = {
            null: (
              sessions: [
                orderSessionJson('c', 'Terraza junto a la fuente 12'),
                orderSessionJson('d', 'Terraza 2', rejected: true),
              ],
              next: 'more',
            ),
          };
        await visit('/manage/tables');
        await tapOn(tester, _text('Ver QR').first);
        await tester.pumpAndSettle();
        await check(tester);
        await tapOn(tester, _button('Cerrar'));
        await tester.pumpAndSettle();
        await tapOn(tester, _button('Crear mesas'));
        await tester.enterText(find.byType(TextField).first, 'Terraza');
        await tester.pumpAndSettle();
        await check(tester);
        await tapOn(tester, _button('Volver'));
        await tester.pumpAndSettle();

        await visit('/manage/menu');
        await visit('/manage/menu/s1');
        await tapOn(tester, _text('Ordenar').last);
        await tester.pumpAndSettle();
        await check(tester);
        await tapOn(tester, _button('Volver'));
        await tester.pumpAndSettle();

        await visit('/manage/menu/s1/new');
        await tapOn(tester, _button('Añadir opciones'));
        await tapOn(tester, _button('Guardar'));
        await tester.pumpAndSettle();
        await check(tester);
        await tapOn(tester, _button('Marcar cuáles añade').first);
        await check(tester);
        await tapOn(tester, _button('Volver a la carta'));
        await tester.pumpAndSettle();
        await tapOn(tester, _button('Salir sin guardar'));
        await tester.pumpAndSettle();

        await visit('/manage/menu/s1/p1');
        panel.product('p1')
          ..['version'] = 4
          ..['name'] = 'Bocadillo';
        await tapOn(tester, _button('Guardar'));
        await tester.pumpAndSettle();
        await check(tester);
        await tapOn(tester, _button('Descartar lo mío'));

        await visit('/manage/staff');
        await tapOn(tester, _button('Añadir con QR'));
        await tester.pumpAndSettle();
        await check(tester);
        await tester.enterText(find.byType(TextField), 'Marta');
        await tapOn(tester, _button('Crear QR'));
        await tester.pumpAndSettle();
        await check(tester);
        await tapOn(tester, _button('Hecho'));
        await tester.pumpAndSettle();
        await check(tester);
        await tapOn(tester, _button('Invitar'));
        await tester.pumpAndSettle();
        await check(tester);
        await tapOn(tester, _button('Crear enlace'));
        await tester.pumpAndSettle();
        await check(tester);
        await tapOn(tester, _button('Hecho'));
        await tester.pumpAndSettle();

        await visit('/manage/orders');
        await visit('/manage/orders/history');
        await visit('/manage');
        await tapOn(tester, _tooltip('Tu cuenta'));
        await tester.pumpAndSettle();
        await check(tester);
      });

      testWidgets('station screens fit $size', (tester) async {
        await prepare(tester);
        harness.signedInAs('station');
        harness.server.items = [
          for (var i = 0; i < 7; i++)
            stationItemJson(
              'a$i',
              order: 'o${i ~/ 2}',
              table: 'Terraza junto a la fuente $i',
              name: 'Bocadillo de calamares con alioli',
              status: ['pending', 'preparing', 'pending', 'ready'][i % 4],
              notes: i.isEven ? 'Sin alioli y con el pan muy tostado' : null,
            ),
        ];
        await harness.open(tester);
        await check(tester);
        await tapOn(tester, _button('Barra'));
        await check(tester);
        await tapOn(tester, _button('Todo listo').first);
        await check(tester);
      });
    }
  }
}
