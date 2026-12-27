import 'package:flutter_test/flutter_test.dart';

import 'package:orders_app/shared/format.dart';

import 'support.dart';

void main() {
  late Harness harness;
  late FakeServer server;
  const route = 'PUT /orders-pause';
  String bar(int minutes) =>
      '\uFFFCPedidos en pausa hasta las '
      '${formatTime(DateTime.parse(at(-minutes)))}';

  setUp(() {
    harness = Harness()..signedInAs('waiter');
    server = harness.server;
  });

  testWidgets('a waiter pauses the orders, sees it, and starts them again', (
    tester,
  ) async {
    await harness.open(tester);
    expect(find.textContaining('en pausa'), findsNothing);
    await tapOn(tester, find.text('Pausar pedidos'));
    await tapOn(tester, button('Volver'));
    expect(server.count(route), 0);

    await tapOn(tester, find.text('Pausar pedidos'));
    await tapOn(tester, button('20 minutos'));
    expect(find.text(bar(20)), findsOneWidget);
    await tapOn(tester, find.text('Mesas'));
    expect(find.text(bar(20)), findsOneWidget);

    await tapOn(tester, find.text('Cambiar la pausa'));
    await tapOn(tester, button('60 minutos'));
    expect(find.text(bar(60)), findsOneWidget);

    await tapOn(tester, button('Reanudar'));
    expect(find.textContaining('en pausa'), findsNothing);
    expect(find.text('Pedidos reanudados'), findsOneWidget);
    expect(server.bodies(route), [
      {'minutes': 20},
      {'minutes': 60},
      {'minutes': 0},
    ]);
  });

  testWidgets('the kitchen can too, and sees what others do', (tester) async {
    harness.signedInAs('station', onShift: false);
    harness.preferences.values['staff.station'] = 'kitchen';
    await harness.open(tester);
    server.pausedUntil = at(-10);
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(find.text(bar(10)), findsOneWidget);
    await tapOn(tester, button('Reanudar'));
    expect(find.textContaining('en pausa'), findsNothing);
    expect(server.pausedUntil, isNull);
  });

  testWidgets('without connection it says so, and does not seem paused', (
    tester,
  ) async {
    await harness.open(tester);
    server.reply(route, offline);
    await tapOn(tester, find.text('Pausar pedidos'));
    await tapOn(tester, button('10 minutos'));
    expect(find.textContaining('en pausa'), findsNothing);
    expect(find.textContaining('No se ha podido pausar'), findsOneWidget);
    await tapOn(tester, button('Reintentar'));
    expect(find.text(bar(10)), findsOneWidget);
  });

  testWidgets('it ends by itself, also without a connection', (tester) async {
    server.pausedUntil = at(-1);
    await harness.open(tester);
    expect(find.text(bar(1)), findsOneWidget);
    server.always['GET /tasks'] = offline;
    await tester.pump(const Duration(seconds: 45));
    await tester.pump(const Duration(seconds: 45));
    await settle(tester);
    expect(find.textContaining('en pausa'), findsNothing);
  });
}
