import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orders_app/customer/ui/customer_app.dart';

import 'support.dart';

void main() {
  late FakeServer server;

  setUp(() => server = FakeServer());

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> openTable(
    WidgetTester tester,
    List<Map<String, Object?>> items, {
    String status = 'open',
  }) async {
    server.join = () => json(viewJson(status: status, items: items));
    server.session = server.join;
    await tester.pumpWidget(
      CustomerApp(
        qrToken: qrToken,
        api: server.api,
        store: server.store,
        openLink: (_) {},
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('Mesa'));
    await tap(tester, find.text('Ver el pedido de la mesa'));
  }

  final repeat = find.text('Repetir bebidas');

  testWidgets('adds the last drinks of this phone, to send them after a look', (
    tester,
  ) async {
    await openTable(tester, [
      viewItemJson(
        'old',
        product: 'spritzer',
        options: {'Mezcla': 'Con limón'},
      ),
      viewItemJson('a', order: 'order-2', product: 'water', quantity: 2),
      viewItemJson(
        'b',
        order: 'order-2',
        product: 'coffee',
        options: {'Tipo': 'Con leche'},
        notes: 'Templado',
      ),
      viewItemJson(
        'c',
        order: 'order-2',
        product: 'tortilla',
        category: 'food',
      ),
      viewItemJson(
        'd',
        order: 'order-2',
        product: 'water',
        status: 'cancelled',
      ),
      // Later, but only something to eat, and the drink of somebody else.
      viewItemJson(
        'e',
        order: 'order-3',
        product: 'tortilla',
        category: 'food',
      ),
      viewItemJson('f', order: 'order-4', product: 'water', mine: false),
    ]);
    expect(
      find.textContaining('2 × water-a, 1 × coffee-b. Podrás cambiarlo'),
      findsOneWidget,
    );
    await tap(tester, repeat);
    expect(find.text('Tu cuenta'), findsOneWidget);
    expect(server.orders, isEmpty);

    await tap(tester, find.text('Enviar pedido'));
    final body = jsonDecode(server.orders.single) as Map;
    // At the prices of the menu, not at those of then.
    expect(body['expected_total_cents'], 2 * 200 + 150);
    expect(body['items'], [
      {'product_id': 'water', 'quantity': 2, 'option_ids': <String>[]},
      {
        'product_id': 'coffee',
        'quantity': 1,
        'option_ids': ['latte'],
        'notes': 'Templado',
      },
    ]);
  });

  testWidgets('says what can no longer be ordered as it was', (tester) async {
    await openTable(tester, [
      viewItemJson('a', product: 'water'),
      viewItemJson('b', product: 'coffee', options: {'Tipo': 'Con avena'}),
      viewItemJson('c', product: 'prawns'),
      viewItemJson('d', product: 'gone'),
    ]);
    await tap(tester, repeat);
    expect(find.text('Tu cuenta'), findsOneWidget);
    expect(find.textContaining('coffee-b, prawns-c, gone-d.'), findsOneWidget);
    await tap(tester, find.text('Enviar pedido'));
    expect((jsonDecode(server.orders.single) as Map)['items'], hasLength(1));
    expect(find.text('No se ha podido repetir todo'), findsNothing);
  });

  testWidgets('stays at the table when nothing can be repeated', (
    tester,
  ) async {
    await openTable(tester, [viewItemJson('a', product: 'gone')]);
    await tap(tester, repeat);
    expect(find.text('No se ha podido repetir todo'), findsOneWidget);
    expect(find.text('Total de la mesa'), findsOneWidget);
  });

  testWidgets('is not offered without own drinks, or while not accepting', (
    tester,
  ) async {
    await openTable(tester, [
      viewItemJson('a', product: 'tortilla', category: 'food'),
      viewItemJson('b', product: 'water', mine: false),
    ]);
    expect(repeat, findsNothing);
    await tester.pumpWidget(const SizedBox());

    server.menu = () => json(menuJson(accepting: false));
    server.store.values.clear();
    await openTable(tester, [viewItemJson('a', product: 'water')]);
    expect(repeat, findsNothing);
  });

  testWidgets('is not offered until the table is confirmed', (tester) async {
    await openTable(tester, [
      viewItemJson('a', product: 'water', status: 'pending'),
    ], status: 'pending');
    expect(find.text('Total de la mesa'), findsOneWidget);
    expect(repeat, findsNothing);
  });

  testWidgets('shows the table where the staff has moved the group', (
    tester,
  ) async {
    await openTable(tester, [viewItemJson('a', product: 'water')]);
    expect(find.text('Terraza 1'), findsOneWidget);
    server.session = () => json(
      viewJson(
        status: 'open',
        table: 'Salón 4',
        items: [viewItemJson('a', product: 'water')],
      ),
    );
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.text('Salón 4'), findsOneWidget);
    await tap(tester, find.text('Carta'));
    expect(find.text('Salón 4'), findsOneWidget);
    expect(find.text('Terraza 1'), findsNothing);
  });

  testWidgets('a pause says until when, and ends by itself', (tester) async {
    final until = tester.binding.clock.now().add(const Duration(minutes: 10));
    server.menu = () =>
        json(menuJson(pausedUntil: until.toUtc().toIso8601String()));
    await tester.pumpWidget(
      CustomerApp(
        qrToken: qrToken,
        api: server.api,
        store: server.store,
        openLink: (_) {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('ha pausado los pedidos'), findsOneWidget);
    server.menu = () => json(menuJson());
    await tester.pump(const Duration(minutes: 11));
    await tester.pumpAndSettle();
    expect(find.textContaining('ha pausado los pedidos'), findsNothing);
  });
}
