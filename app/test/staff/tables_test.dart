import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

void main() {
  late Harness harness;
  late FakeServer server;

  setUp(() {
    harness = Harness()..signedInAs('waiter');
    server = harness.server;
    server.tables = [
      tableJson('Terraza 1', status: 'open', newPhone: true),
      tableJson('Terraza 2'),
      tableJson('Terraza 10', status: 'pending'),
    ];
  });

  Future<void> openTable(
    WidgetTester tester, [
    String label = 'Terraza 1',
  ]) async {
    await harness.open(tester);
    await tapOn(tester, find.text('Mesas'));
    await tapOn(tester, find.text(label));
  }

  const close = 'POST /sessions/session-1/close';

  testWidgets('shows every table in the order of the API', (tester) async {
    await harness.open(tester);
    await tapOn(tester, find.text('Mesas'));
    final tops = [
      for (final label in ['Terraza 1', 'Terraza 2', 'Terraza 10'])
        tester.getTopLeft(find.text(label)),
    ];
    expect(
      tops[0].dy < tops[1].dy ||
          tops[0].dy == tops[1].dy && tops[0].dx < tops[1].dx,
      isTrue,
    );
    for (final text in ['Abierta', 'Libre', 'Por confirmar']) {
      expect(tag(text), findsOneWidget);
    }
    expect(find.text('1 pendiente · 2 listos · 3 servidos'), findsNWidgets(2));
    expect(find.text('24,50\u00A0€'), findsNWidgets(2));
    expect(find.text('Último pedido: hace 12 min'), findsNWidgets(2));
    expect(tag('Pedido de un móvil nuevo'), findsOneWidget);
  });

  testWidgets('the orders of a table, with the warning of a new phone', (
    tester,
  ) async {
    server.detail = detailJson(newPhone: true);
    await openTable(tester);
    expect(find.textContaining('Pedido de las'), findsNWidgets(2));
    for (final text in ['Pendiente', 'Servido', 'Cancelado', 'Listo']) {
      expect(tag(text), findsOneWidget);
    }
    expect(find.text('Queso'), findsNWidgets(4));
    expect(find.text('Nota: Sin sal'), findsNWidgets(4));
    expect(find.text('33,00\u00A0€'), findsOneWidget);
    expect(find.text('Primer pedido de un móvil nuevo'), findsOneWidget);
    // Only what is on screen is asked for.
    final before = server.count('GET /tables');
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(server.count('GET /tables'), before);
    expect(server.count('GET /sessions/session-1'), 2);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('Terraza 10'), findsOneWidget);
    expect(server.count('GET /tables'), before + 1);
  });

  testWidgets('confirms a pending table', (tester) async {
    server.detail = detailJson(status: 'pending');
    await openTable(tester, 'Terraza 10');
    expect(button('Cerrar mesa'), findsNothing);
    server.reply('POST /sessions/session-1/confirm', () {
      server.detail = detailJson();
      return json({'status': 'open'});
    });
    await tapOn(tester, button('Confirmar mesa'));
    expect(button('Confirmar mesa'), findsNothing);
    expect(button('Cerrar mesa'), findsOneWidget);
  });

  testWidgets('a table that has gone says so', (tester) async {
    server.reply(
      'GET /sessions/session-1',
      () => apiError(404, 'session_not_found'),
    );
    await openTable(tester);
    expect(find.text('Esta mesa ya no está activa'), findsOneWidget);
    expect(button('Cerrar mesa'), findsNothing);
  });

  testWidgets('closes a table with everything served', (tester) async {
    server.detail = detailJson(allServed: true);
    await openTable(tester);
    await tapOn(tester, button('Cerrar mesa'));
    expect(find.text('¿Cerrar Terraza 1?'), findsOneWidget);
    expect(button('Cancelarlo y cerrar'), findsNothing);
    expect(server.count(close), 0, reason: 'asks first');
    await tapOn(tester, button('Cerrar mesa').last);
    await tester.pumpAndSettle();
    expect(server.bodies(close), [
      {'cancel_item_ids': <String>[]},
    ]);
    expect(find.text('Terraza 1 cerrada'), findsOneWidget);
    expect(find.text('Terraza 10'), findsOneWidget);
  });

  Finder inDialog(Finder finder) =>
      find.descendant(of: find.byType(AlertDialog), matching: finder);

  testWidgets('sums up the same things for the till', (tester) async {
    final detail = detailJson();
    final [first, ...] = (detail['items']! as List)
        .cast<Map<String, Object?>>();
    Map<String, Object?> beer(String id, int cents) => {
      ...first,
      'id': id,
      'order_id': 'order-3',
      'name': 'Caña',
      'station': 'bar',
      'quantity': 1,
      'unit_price_cents': cents,
      'status': 'served',
      'options': <Object>[],
    };
    server.detail = {
      ...detail,
      'items': [
        ...detail['items']! as List,
        // Without cheese, it is another thing to type.
        {...first, 'id': 'plain', 'status': 'served', 'options': <Object>[]},
        beer('b1', 250),
        beer('b2', 250),
        // Its price changed in the middle of the evening.
        beer('b3', 300),
      ],
      'total_cents': 5200,
    };
    await openTable(tester);
    await tapOn(tester, button('Resumen para el TPV'));
    // The bar first, and nothing that was cancelled.
    final lines = [
      '2 × Caña',
      '1 × Caña',
      '6 × Bocadillo de tortilla',
      '2 × Bocadillo de tortilla',
    ];
    final tops = [
      for (final line in lines) tester.getTopLeft(inDialog(find.text(line))).dy,
    ];
    expect(tops, [...tops]..sort());
    for (final amount in ['5,00', '3,00', '33,00', '11,00', '52,00']) {
      expect(inDialog(find.text('$amount\u00A0€')), findsOneWidget);
    }
    expect(find.text('Incluye 4 artículos sin servir'), findsOneWidget);

    // Somebody orders while the waiter is reading it.
    server.detail = {
      ...server.detail,
      'items': [...server.detail['items']! as List, beer('b4', 300)],
      'total_cents': 5500,
    };
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(inDialog(find.text('55,00\u00A0€')), findsOneWidget);
    await tapOn(tester, button('Volver'));
    expect(find.byType(AlertDialog), findsNothing);
  });

  group('splitting the bill', () {
    /// Four sandwiches with cheese and one without, all served.
    setUp(() {
      final detail = detailJson(allServed: true);
      final [first, ...] = (detail['items']! as List)
          .cast<Map<String, Object?>>();
      server.detail = {
        ...detail,
        'items': [
          {...first, 'id': 'a', 'quantity': 4, 'status': 'served'},
          {
            ...first,
            'id': 'b',
            'name': 'Agua',
            'quantity': 1,
            'unit_price_cents': 150,
            'status': 'served',
            'options': <Object>[],
          },
        ],
        'total_cents': 2350,
      };
    });
    final split = button('Dividir la cuenta');
    Finder paid(String euros) => button('Ha pagado $euros\u00A0€');
    Finder more(String name) => find.byTooltip('Una unidad más de $name');

    testWidgets('among people, to the cent', (tester) async {
      await openTable(tester);
      await tapOn(tester, split);
      expect(find.text('Cada uno paga 11,75\u00A0€'), findsOneWidget);
      await tapOn(tester, more('persona'));
      expect(
        find.text('1 paga 7,84\u00A0€ y 2 pagan 7,83\u00A0€'),
        findsOneWidget,
      );
      expect(server.routes.where((r) => r.startsWith('POST')), isEmpty);
    });

    for (final (cents, text) in [
      (1000000, r'1 paga $3.334 y 2 pagan $3.333'),
      (300000, r'Cada uno paga $1.000'),
      // From before the change of currency: it still has to add up.
      (1000025, r'2 pagan $3.333,42 y 1 paga $3.333,41'),
    ]) {
      testWidgets('without decimals where nobody uses them: $cents', (
        tester,
      ) async {
        final [first, _] = (server.detail['items']! as List)
            .cast<Map<String, Object?>>();
        server.detail = {
          ...server.detail,
          'currency': 'CLP',
          'items': [
            {...first, 'quantity': 1, 'unit_price_cents': cents},
          ],
          'total_cents': cents,
        };
        await openTable(tester);
        await tapOn(tester, split);
        await tapOn(tester, more('persona'));
        expect(find.text(text), findsOneWidget);
      });
    }

    testWidgets('by items, and what is left among the others', (tester) async {
      await openTable(tester);
      await tapOn(tester, split);
      await tapOn(tester, find.text('Por artículos'));
      expect(tester.widget<ButtonStyleButton>(paid('0,00')).enabled, isFalse);
      await tapOn(tester, more('Bocadillo de tortilla'));
      await tapOn(tester, more('Agua'));
      await tapOn(tester, paid('7,00'));
      expect(find.text('Ha pagado 1 persona: 7,00\u00A0€'), findsOneWidget);
      expect(inDialog(find.text('16,50\u00A0€')), findsOneWidget);
      expect(inDialog(find.text('Agua')), findsNothing);
      expect(inDialog(find.text('de 3')), findsOneWidget);
      await tapOn(tester, find.text('Por personas'));
      expect(find.text('Cada uno paga 8,25\u00A0€'), findsOneWidget);

      // It is still there after leaving the table, and closing it reminds of it.
      await tapOn(tester, button('Volver'));
      await tester.pumpAndSettle();
      await tapOn(tester, button('Todas las mesas'));
      await tapOn(tester, find.text('Terraza 1'));
      await tapOn(tester, button('Cerrar mesa'));
      expect(find.text('Falta por cobrar 16,50\u00A0€'), findsOneWidget);
      await tapOn(tester, button('Volver'));
      await tester.pumpAndSettle();

      await tapOn(tester, split);
      await tapOn(tester, find.textContaining('Deshacer el último'));
      expect(inDialog(find.text('23,50\u00A0€')), findsOneWidget);
      expect(inDialog(find.text('Agua')), findsOneWidget);
    });

    testWidgets('until everything is paid', (tester) async {
      await openTable(tester);
      await tapOn(tester, split);
      await tapOn(tester, find.text('Por artículos'));
      for (var i = 0; i < 4; i++) {
        await tapOn(tester, more('Bocadillo de tortilla'));
      }
      await tapOn(tester, more('Agua'));
      await tapOn(tester, paid('23,50'));
      expect(find.text('Está todo cobrado'), findsOneWidget);
      await tapOn(tester, button('Volver'));
      await tester.pumpAndSettle();
      await tapOn(tester, button('Cerrar mesa'));
      expect(find.textContaining('Falta por cobrar'), findsNothing);
    });

    testWidgets('what changes meanwhile is taken into account', (tester) async {
      await openTable(tester);
      await tapOn(tester, split);
      await tapOn(tester, find.text('Por artículos'));
      await tapOn(tester, more('Agua'));
      await tapOn(tester, paid('1,50'));
      final [sandwich, water] = (server.detail['items']! as List)
          .cast<Map<String, Object?>>();
      server.detail = {
        ...server.detail,
        'items': [
          {...sandwich, 'quantity': 5},
          {...water, 'status': 'cancelled'},
        ],
        'total_cents': 2750,
      };
      await tester.pump(const Duration(seconds: 5));
      await settle(tester);
      expect(find.text('Hay que devolver 1,50\u00A0€'), findsOneWidget);
      expect(inDialog(find.text('27,50\u00A0€')), findsOneWidget);
    });

    testWidgets('not before the table is confirmed', (tester) async {
      server.detail = detailJson(status: 'pending');
      await openTable(tester);
      expect(split, findsNothing);
    });
  });

  group('moving the group', () {
    const move = 'POST /sessions/session-1/move';

    testWidgets('goes to a free table, and only those are offered', (
      tester,
    ) async {
      server.tables.add(tableJson('Terraza 11'));
      await openTable(tester);
      // Taken since the list was on screen.
      server.tables[1] = tableJson('Terraza 2', status: 'open');
      server.reply(move, () {
        final session = server.detail['session']! as Map<String, Object?>;
        server.detail = {
          ...server.detail,
          'session': {...session, 'table_label': 'Terraza 11'},
        };
        return json({'table_label': 'Terraza 11'});
      });
      await tapOn(tester, button('Cambiar de mesa'));
      expect(inDialog(button('Terraza 2')), findsNothing);
      expect(inDialog(button('Terraza 10')), findsNothing);
      await tapOn(tester, button('Terraza 11'));
      expect(server.bodies(move), [
        {'table_id': 'Terraza 11'},
      ]);
      expect(find.text('Terraza 1 pasa a Terraza 11'), findsOneWidget);
      expect(find.text('Terraza 11'), findsOneWidget);
    });

    testWidgets('says when somebody has just sat there', (tester) async {
      await openTable(tester);
      server.reply(move, () => apiError(409, 'table_in_use'));
      await tapOn(tester, button('Cambiar de mesa'));
      await tapOn(tester, button('Terraza 2'));
      expect(find.text('Terraza 2 ya está ocupada'), findsOneWidget);
      expect(find.text('Terraza 1'), findsOneWidget);
    });

    testWidgets('can look for free tables again', (tester) async {
      await openTable(tester);
      server.reply('GET /tables', offline);
      await tapOn(tester, button('Cambiar de mesa'));
      expect(inDialog(find.text('Sin conexión')), findsOneWidget);
      server.tables = [tableJson('Terraza 1', status: 'open')];
      await tapOn(tester, button('Reintentar'));
      expect(find.text('Ahora no hay ninguna mesa libre.'), findsOneWidget);
      await tapOn(tester, button('Volver'));
      expect(server.count(move), 0);
    });
  });

  testWidgets('says at once what is cancelled, and closes in one step', (
    tester,
  ) async {
    await openTable(tester);
    await tapOn(tester, button('Cerrar mesa'));
    expect(find.text('Quedan cosas sin servir'), findsOneWidget);
    // Neither the served nor the cancelled one.
    expect(inDialog(find.text('2 × Bocadillo de tortilla')), findsNWidgets(2));
    expect(server.count(close), 0);
    await tapOn(tester, button('Cancelarlo y cerrar'));
    await tester.pumpAndSettle();
    expect(server.bodies(close), [
      {
        'cancel_item_ids': ['i1', 'i4'],
      },
    ]);
    expect(find.text('Terraza 1 cerrada'), findsOneWidget);
  });

  testWidgets('a poll does not change what is being accepted', (tester) async {
    server.detail = detailJson(allServed: true);
    await openTable(tester);
    await tapOn(tester, button('Cerrar mesa'));
    final polls = server.count('GET /sessions/session-1');
    server.detail = detailJson();
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(server.count('GET /sessions/session-1'), greaterThan(polls));
    expect(find.text('¿Cerrar Terraza 1?'), findsOneWidget);
    server.reply(
      close,
      () => apiError(409, 'unserved_items', unservedJson(['i1', 'i4'])),
    );
    await tapOn(tester, button('Cerrar mesa').last);
    expect(find.text('Quedan cosas sin servir'), findsOneWidget);
    expect(find.text('1 × Artículo i1'), findsOneWidget);
    expect(server.bodies(close), [
      {'cancel_item_ids': <String>[]},
    ]);
  });

  testWidgets('something served meanwhile does not get in the way', (
    tester,
  ) async {
    await openTable(tester);
    await tapOn(tester, button('Cerrar mesa'));
    server.detail = detailJson(allServed: true);
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    // Still what was read. The API ignores what is already served.
    expect(inDialog(find.text('2 × Bocadillo de tortilla')), findsNWidgets(2));
    await tapOn(tester, button('Cancelarlo y cerrar'));
    await tester.pumpAndSettle();
    expect(server.bodies(close), [
      {
        'cancel_item_ids': ['i1', 'i4'],
      },
    ]);
    expect(find.text('Terraza 1 cerrada'), findsOneWidget);
  });

  testWidgets('cancels only what has been seen, even if the list changes', (
    tester,
  ) async {
    server.reply(
      close,
      () => apiError(409, 'unserved_items', unservedJson(['i4', 'b'])),
    );
    server.reply(close, offline);
    await openTable(tester);
    await tapOn(tester, button('Cerrar mesa'));
    expect(find.text('La lista ha cambiado'), findsNothing);
    await tapOn(tester, button('Cancelarlo y cerrar'));
    expect(find.text('La lista ha cambiado'), findsOneWidget);
    expect(find.text('1 × Artículo b'), findsOneWidget);
    await tapOn(tester, button('Cancelarlo y cerrar'));
    expect(find.text('Sin conexión'), findsOneWidget);
    await tapOn(tester, button('Reintentar'));
    await tester.pumpAndSettle();
    expect(server.bodies(close), [
      {
        'cancel_item_ids': ['i1', 'i4'],
      },
      for (var i = 0; i < 2; i++)
        {
          'cancel_item_ids': ['i4', 'b'],
        },
    ]);
    expect(find.text('Terraza 1 cerrada'), findsOneWidget);
  });

  testWidgets('a double tap does not accept a list nobody has read', (
    tester,
  ) async {
    server.reply(
      close,
      () => apiError(409, 'unserved_items', unservedJson(['a'])),
    );
    await openTable(tester);
    await tester.tap(button('Cerrar mesa'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(button('Cancelarlo y cerrar'), warnIfMissed: false);
    await settle(tester);
    expect(server.count(close), 0, reason: 'the dialog had just appeared');
    await tester.tap(button('Cancelarlo y cerrar'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(button('Cancelarlo y cerrar'), warnIfMissed: false);
    await settle(tester);
    expect(server.count(close), 1);
    await tapOn(tester, button('Cancelarlo y cerrar'));
    expect(server.count(close), 2);
  });

  testWidgets('going back from the list cancels nothing', (tester) async {
    await openTable(tester);
    await tapOn(tester, button('Cerrar mesa'));
    await tapOn(tester, button('Volver'));
    await tester.pumpAndSettle();
    expect(server.count(close), 0);
    expect(button('Cerrar mesa'), findsOneWidget);
  });

  group('removing an item', () {
    const cancel = 'POST /items/cancel';

    testWidgets('only what is unserved, and as many as asked', (tester) async {
      await openTable(tester);
      // Neither the served nor the cancelled one.
      expect(button('Quitar'), findsNWidgets(2));
      await tapOn(tester, button('Quitar').first);
      expect(find.text('¿Quitar Bocadillo de tortilla?'), findsOneWidget);
      expect(find.text('Ya lo están preparando'), findsNothing);
      expect(server.count(cancel), 0, reason: 'asks first');
      final reads = server.count('GET /sessions/session-1');
      await tapOn(tester, button('Quitar 1'));
      await tester.pumpAndSettle();
      expect(server.bodies(cancel), [
        {'item_id': 'i1', 'remaining': 1},
      ]);
      expect(find.text('Quitado: 1 × Bocadillo de tortilla'), findsOneWidget);
      expect(server.count('GET /sessions/session-1'), greaterThan(reads));
    });

    testWidgets('all of what is ready, telling the kitchen', (tester) async {
      await openTable(tester);
      await tapOn(tester, button('Quitar').last);
      expect(find.text('Ya está hecho'), findsOneWidget);
      expect(find.textContaining('Avisa también en cocina'), findsOneWidget);
      await tapOn(
        tester,
        find.byTooltip('Una unidad más de Bocadillo de tortilla'),
      );
      await tapOn(tester, button('Quitar 2'));
      await tester.pumpAndSettle();
      expect(server.bodies(cancel), [
        {'item_id': 'i4', 'remaining': 0},
      ]);
    });

    testWidgets('going back removes nothing', (tester) async {
      await openTable(tester);
      await tapOn(tester, button('Quitar').first);
      await tapOn(tester, button('Volver'));
      await tester.pumpAndSettle();
      expect(server.count(cancel), 0);
    });

    testWidgets('says when it was served meanwhile', (tester) async {
      server.reply(cancel, () => apiError(409, 'already_served'));
      await openTable(tester);
      await tapOn(tester, button('Quitar').first);
      await tapOn(tester, button('Quitar 1'));
      await tester.pumpAndSettle();
      expect(
        find.text('Bocadillo de tortilla ya consta como servido'),
        findsOneWidget,
      );
    });

    testWidgets('without connection, repeats exactly the same', (tester) async {
      server.reply(cancel, offline);
      await openTable(tester);
      await tapOn(tester, button('Quitar').first);
      await tapOn(tester, button('Quitar 1'));
      await tester.pumpAndSettle();
      await tapOn(tester, button('Reintentar'));
      await tester.pumpAndSettle();
      expect(server.bodies(cancel), [
        for (var i = 0; i < 2; i++) {'item_id': 'i1', 'remaining': 1},
      ]);
    });
  });
}
