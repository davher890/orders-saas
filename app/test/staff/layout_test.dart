import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

void main() {
  setUpAll(loadFonts);

  for (final (width, height, scale) in const [
    (360.0, 640.0, 1.0),
    (360.0, 640.0, 2.0),
    (640.0, 360.0, 1.0),
    (800.0, 1280.0, 1.0),
    (1280.0, 800.0, 1.0),
    (1280.0, 800.0, 2.0),
    (1920.0, 1080.0, 1.0),
  ]) {
    final size = '${width.toInt()}x${height.toInt()} at x$scale';

    Future<void> prepare(WidgetTester tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, height);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
    }

    Future<void> check(WidgetTester tester) async {
      // Not androidTapTargetGuideline: it measures only the part of a button
      // that is inside the scroll view.
      final targets = find.byWidgetPredicate(
        (widget) => widget is ButtonStyleButton || widget is InkResponse,
      );
      for (final target in targets.evaluate()) {
        expect(target.size!.shortestSide, greaterThanOrEqualTo(48));
      }
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    }

    testWidgets('manager screens fit $size', (tester) async {
      await prepare(tester);
      final harness = Harness();
      final server = harness.server;
      await harness.open(tester);
      server.reply('POST /login', () => apiError(403, 'not_staff'));
      await tester.enterText(find.byType(TextField).first, 'ana@bar.test');
      await tester.enterText(find.byType(TextField).last, 'x');
      await tapOn(tester, button('Entrar'));
      await check(tester);

      server
        ..member = staffJson(role: 'manager')
        ..tasks = [
          taskJson('t1', table: 'Terraza junto a la fuente 12', newPhone: true),
          taskJson('t2', kind: 'confirm_session', mine: true, minutes: 95),
          taskJson('t3', mine: true),
          taskJson('t4', by: 'Maximiliano José'),
        ]
        ..tables = [
          tableJson('Terraza junto a la fuente 12', status: 'open'),
          tableJson('Terraza 2'),
          tableJson('Terraza 3', status: 'pending', newPhone: true),
        ]
        ..items = [
          stationItemJson('a', notes: 'Sin azúcar y con hielo aparte'),
          stationItemJson('b', status: 'preparing'),
          stationItemJson('c', order: 'o2', table: 'Terraza 2'),
          stationItemJson('d', order: 'o3', status: 'ready'),
        ];
      await tapOn(tester, button('Entrar'));
      await check(tester);
      // Something wrong at the same time takes the most space.
      server.always['GET /tasks'] = offline;
      server.reply('POST /tasks/t3/complete', offline);
      await tapOn(tester, button('Entregado').first);
      await check(tester);
      await tester.pump(undoWindow);
      await settle(tester);
      await check(tester);

      await tapOn(tester, find.byTooltip('Tu cuenta'));
      await tester.pumpAndSettle();
      await check(tester);
      await tapOn(tester, button('Volver'));
      await tester.pumpAndSettle();
      server.always.clear();

      await tapOn(tester, find.text('Mesas'));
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
      await tapOn(tester, button('Cerrar mesa'));
      await check(tester);
      await tapOn(tester, button('Cancelarlo y cerrar'));
      await tapOn(tester, button('Cancelarlo y cerrar'));
      await tester.pumpAndSettle();
      expect(find.text('La lista ha cambiado'), findsOneWidget);
      await check(tester);
      await tapOn(tester, button('Volver'));
      await tester.pumpAndSettle();

      await tapOn(tester, find.text('Barra'));
      await check(tester);
    });

    testWidgets('station screens fit $size', (tester) async {
      await prepare(tester);
      final harness = Harness()..signedInAs('station');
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
      await tapOn(tester, button('Barra'));
      await check(tester);
      await tapOn(tester, button('Todo listo').first);
      await check(tester);
    });
  }
}
