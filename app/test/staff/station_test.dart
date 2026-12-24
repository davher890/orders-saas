import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

void main() {
  late Harness harness;
  late FakeServer server;
  const ready = 'POST /items/ready';
  const start = 'POST /items/start';

  setUp(() {
    harness = Harness()..signedInAs('station', onShift: false);
    harness.preferences.values['staff.station'] = 'bar';
    server = harness.server;
    server.items = [
      stationItemJson('a', notes: 'Sin azúcar'),
      stationItemJson('b', name: 'Agua'),
      stationItemJson('c', order: 'order-2', table: 'Terraza 2'),
      stationItemJson('d', order: 'order-3', table: 'Mesa 7', status: 'ready'),
    ];
  });

  Finder on(String label, String action) =>
      find.bySemanticsLabel('$action 2 × $label').first;

  testWidgets('chooses a station once, and remembers it', (tester) async {
    harness.preferences.values.clear();
    await harness.open(tester);
    expect(server.routes.where((r) => r.contains('stations')), isEmpty);
    await tapOn(tester, button('Barra'));
    expect(find.text('Por preparar · 2'), findsOneWidget);
    expect(harness.preferences.values['staff.station'], 'bar');
    expect(harness.device.awake, isTrue);
    await tester.pumpWidget(const SizedBox());
    expect(harness.device.awake, isFalse);
    harness.device.awake = false;
    await harness.open(tester);
    expect(find.text('Por preparar · 2'), findsOneWidget);
  });

  testWidgets('what is ready keeps its options and notes', (tester) async {
    server.items = [
      stationItemJson('a', status: 'ready', notes: 'Alergia a la leche'),
    ];
    await harness.open(tester);
    expect(find.text('Con leche'), findsOneWidget);
    expect(find.text('Nota: Alergia a la leche'), findsOneWidget);
  });

  testWidgets('fills the columns, and an older ticket is never lower', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    server.items = [
      for (var i = 0; i < 4; i++) stationItemJson('a$i', table: 'Mesa 1'),
      for (final table in [2, 3, 4])
        stationItemJson('t$table', order: 'o$table', table: 'Mesa $table'),
    ];
    await harness.open(tester);
    final at = [
      for (var i = 1; i <= 4; i++) tester.getTopLeft(find.text('Mesa $i')),
    ];
    expect(at[1].dy, at[0].dy);
    expect(at[2].dx, at[1].dx, reason: 'under the short one, not in a new row');
    expect(at[2].dy, lessThan(at[3].dy));
  });

  testWidgets('groups by order and sets apart what is ready', (tester) async {
    await harness.open(tester);
    expect(find.text('Terraza 1'), findsOneWidget);
    expect(find.text('Nota: Sin azúcar'), findsOneWidget);
    expect(find.text('hace 4 min'), findsNWidgets(2));
    expect(find.text('Para recoger · 1'), findsOneWidget);
    expect(find.text('Mesa 7'), findsOneWidget);
    // There are no tasks nor shift for a station.
    expect(server.count('GET /tasks'), 0);
    expect(find.text('En turno'), findsNothing);
  });

  testWidgets('starts at once; ready waits for the time to undo', (
    tester,
  ) async {
    await harness.open(tester);
    await tapOn(tester, on('Agua', 'Empezar'));
    expect(server.bodies(start), [
      {
        'item_ids': ['b'],
      },
    ]);
    expect(tag('Preparando'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tapOn(tester, on('Agua', 'Listo'));
    expect(find.text('Deshacer'), findsOneWidget);
    expect(server.count(ready), 0);
    await tester.pump(undoWindow);
    await settle(tester);
    expect(server.bodies(ready), [
      {
        'item_ids': ['b'],
      },
    ]);
    expect(find.text('Para recoger · 2'), findsOneWidget);
  });

  testWidgets('undone in time, nothing is sent', (tester) async {
    await harness.open(tester);
    await tapOn(tester, on('Agua', 'Listo'));
    await tester.pump(const Duration(seconds: 1));
    await tapOn(tester, find.text('Deshacer'));
    await tester.pump(undoWindow * 2);
    await settle(tester);
    expect(server.count(ready), 0);
    expect(on('Agua', 'Listo'), findsOneWidget);
  });

  testWidgets('a double tap on ready does not undo it', (tester) async {
    await harness.open(tester);
    await tester.ensureVisible(on('Agua', 'Listo'));
    await tester.pump();
    final where = tester.getCenter(on('Agua', 'Listo'));
    await tester.tapAt(where);
    await tester.pump(const Duration(milliseconds: 150));
    expect(
      tester.getRect(button('Deshacer')).contains(where),
      isTrue,
      reason: 'the second tap lands on it',
    );
    await tester.tapAt(where);
    await tester.pump(undoWindow + const Duration(seconds: 1));
    await settle(tester);
    expect(server.count(ready), 1);
  });

  testWidgets('a whole ticket with one tap, and undone with another', (
    tester,
  ) async {
    await harness.open(tester);
    await tapOn(tester, button('Empezar todo'));
    await tester.pump(const Duration(seconds: 1));
    await tapOn(tester, button('Todo listo'));
    await tester.pump(const Duration(seconds: 1));
    await tapOn(tester, button('Deshacer todo'));
    await tester.pump(const Duration(seconds: 1));
    await tapOn(tester, button('Todo listo'));
    await tester.pump(undoWindow);
    await settle(tester);
    expect(server.bodies(start), [
      {
        'item_ids': ['a', 'b'],
      },
    ]);
    expect(server.bodies(ready), [
      {
        'item_ids': ['a', 'b'],
      },
    ]);
    expect(find.text('Por preparar · 1'), findsOneWidget);
  });

  testWidgets('going to the background sends it at once', (tester) async {
    await harness.open(tester);
    await tapOn(tester, on('Agua', 'Listo'));
    expect(server.count(ready), 0);
    await background(tester);
    expect(server.count(ready), 1);
    await foreground(tester);
    await tester.pump(undoWindow);
    await settle(tester);
    expect(server.count(ready), 1, reason: 'and only once');
  });

  testWidgets('changing station sends it at once', (tester) async {
    await harness.open(tester);
    await tapOn(tester, on('Agua', 'Listo'));
    await tapOn(tester, button('Ir a Cocina'));
    expect(server.count(ready), 1);
    expect(find.text('Nada por preparar'), findsOneWidget);
  });

  testWidgets('closing the app sends it at once', (tester) async {
    await harness.open(tester);
    await tapOn(tester, on('Agua', 'Listo'));
    await tester.pumpWidget(const SizedBox());
    expect(server.count(ready), 1);
  });

  testWidgets('signing out sends it first', (tester) async {
    await harness.open(tester);
    await tapOn(tester, on('Agua', 'Listo'));
    await tapOn(tester, find.byTooltip('Tu cuenta'));
    await tapOn(tester, button('Cerrar sesión'));
    await tester.pumpAndSettle();
    expect(server.routes, containsAllInOrder([ready, 'POST /logout']));
  });

  testWidgets('if it does not arrive, it goes back and can be repeated', (
    tester,
  ) async {
    await harness.open(tester);
    server.reply(ready, offline);
    await tapOn(tester, on('Agua', 'Listo'));
    await tester.pump(undoWindow);
    await settle(tester);
    expect(on('Agua', 'Listo'), findsOneWidget);
    expect(
      find.textContaining('marcar como listo Terraza 1: 2 × Agua'),
      findsOneWidget,
    );
    await tapOn(tester, button('Reintentar'));
    expect(server.count(ready), 2);
    expect(find.text('Para recoger · 2'), findsOneWidget);
    expect(button('Reintentar'), findsNothing);
  });

  testWidgets('says when an item had been cancelled', (tester) async {
    await harness.open(tester);
    server.reply(start, () {
      server.items = [stationItemJson('a')];
      return json({
        'items': [
          {'id': 'b', 'status': 'cancelled'},
        ],
      });
    });
    await tapOn(tester, on('Agua', 'Empezar'));
    expect(find.text('Ya no hace falta'), findsOneWidget);
    expect(find.textContaining('2 × Agua.'), findsOneWidget);
  });

  testWidgets('a new ticket is highlighted and heard', (tester) async {
    await harness.open(tester);
    server.items = [
      ...server.items,
      stationItemJson('e', order: 'order-4', table: 'Mesa 9'),
    ];
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(find.text('NUEVO'), findsOneWidget);
    expect(harness.device.alerts, 1);
  });

  testWidgets('a waiter sees the bar but not the kitchen', (tester) async {
    harness.signedInAs('waiter');
    await harness.open(tester);
    expect(find.text('Cocina'), findsNothing);
    await tapOn(tester, find.text('Barra'));
    expect(find.text('Por preparar · 2'), findsOneWidget);
    // Their phone must be able to turn off in their pocket.
    expect(harness.device.awake, isFalse);
  });

  testWidgets('a manager has everything', (tester) async {
    harness.signedInAs('manager');
    await harness.open(tester);
    for (final (tab, content) in [
      ('Mesas', 'Este local todavía no tiene mesas.'),
      ('Cocina', 'Nada por preparar'),
      ('Barra', 'Por preparar · 2'),
      ('Avisos', 'Nada por aceptar'),
    ]) {
      await tapOn(tester, find.text(tab).last);
      expect(find.text(content), findsOneWidget);
    }
  });

  testWidgets('a change of role changes the screens', (tester) async {
    harness.signedInAs('waiter');
    await harness.open(tester);
    server.member = staffJson(role: 'station', onShift: false);
    await background(tester);
    await foreground(tester);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Por preparar · 2'), findsOneWidget);
  });
}
