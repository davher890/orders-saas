import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:orders_app/staff/ui/tasks_tab.dart';

import 'support.dart';

void main() {
  late Harness harness;
  late FakeServer server;

  setUp(() {
    harness = Harness()..signedInAs('waiter');
    server = harness.server;
  });

  testWidgets('accepts and delivers, showing table, items and age', (
    tester,
  ) async {
    server.tasks = [taskJson('t1')];
    await harness.open(tester);
    expect(find.text('Por aceptar · 1'), findsOneWidget);
    expect(find.text('Terraza 1'), findsOneWidget);
    expect(tag('hace 3 min'), findsOneWidget);
    expect(find.text('2 × Café'), findsOneWidget);
    expect(find.text('Con leche'), findsOneWidget);
    expect(find.text('Nota: Muy caliente'), findsOneWidget);
    await tapOn(tester, button('Aceptar'));
    expect(find.text('Míos · 1'), findsOneWidget);
    await tapOn(tester, button('Entregado'));
    expect(server.count('POST /tasks/t1/complete'), 0);
    await tester.pump(undoWindow);
    await settle(tester);
    expect(find.text('Terraza 1'), findsNothing);
    expect(server.count('POST /tasks/t1/claim'), 1);
    expect(server.count('POST /tasks/t1/complete'), 1);
  });

  testWidgets('returns a task without calling attention to it', (tester) async {
    server.tasks = [taskJson('t1', mine: true)];
    await harness.open(tester);
    await tapOn(tester, button('Dejar para otro'));
    expect(find.text('Por aceptar · 1'), findsOneWidget);
    expect(find.text('NUEVO'), findsNothing);
    expect(harness.device.alerts, 0);
  });

  testWidgets('two quick taps accept only once', (tester) async {
    server.tasks = [taskJson('t1')];
    final answer = Completer<http.Response>();
    server.reply('POST /tasks/t1/claim', () => answer.future);
    await harness.open(tester);
    await tester.tap(button('Aceptar'));
    await tester.tap(button('Aceptar'));
    await tester.pump();
    expect(find.text('Aceptando…'), findsOneWidget);
    answer.complete(json(taskJson('t1', mine: true)));
    await settle(tester);
    expect(server.count('POST /tasks/t1/claim'), 1);
  });

  testWidgets('a double tap does not accept the task that moves up', (
    tester,
  ) async {
    server.tasks = [
      taskJson('t1'),
      taskJson('t2', table: 'Terraza 2'),
      taskJson('t3', table: 'Terraza 3'),
    ];
    await harness.open(tester);
    await tester.tap(button('Aceptar').first);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Míos · 1'), findsOneWidget);
    for (final action in ['Entregado', 'Aceptar']) {
      await tester.tap(button(action).first, warnIfMissed: false);
    }
    await settle(tester);
    expect(server.routes.where((route) => route.startsWith('POST')), [
      'POST /tasks/t1/claim',
    ]);
    // An instant later it works again.
    await tapOn(tester, button('Entregado'));
    expect(find.text('Deshacer'), findsOneWidget);
  });

  testWidgets('mine go first, and what is late stands out', (tester) async {
    server.tasks = [
      taskJson('t1', table: 'Terraza 1', minutes: 2),
      taskJson('t2', table: 'Terraza 2', kind: 'confirm_session', minutes: 2),
      taskJson('t3', table: 'Terraza 3', mine: true, minutes: 1),
    ];
    await harness.open(tester);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Terraza 3'), lessThan(top('Terraza 1')));
    expect(find.text('hace 2 min'), findsOneWidget);
    expect(tag('hace 2 min'), findsOneWidget);
  });

  testWidgets('losing a task says who has it', (tester) async {
    server.tasks = [taskJson('t1')];
    await harness.open(tester);
    server.reply('POST /tasks/t1/claim', () {
      server.tasks = [taskJson('t1', by: 'Lucía')];
      return apiError(409, 'already_claimed', {
        'claimed_by': {'id': 'x', 'name': 'Lucía'},
      });
    });
    await tapOn(tester, button('Aceptar'));
    expect(find.text('Lo ha aceptado Lucía'), findsOneWidget);
    expect(find.text('Terraza 1 · Lucía'), findsOneWidget);
    expect(button('Aceptar'), findsNothing);
  });

  for (final (route, action, code, title) in [
    ('claim', 'Aceptar', 'task_finished', 'Ese aviso ya no está activo'),
    ('claim', 'Aceptar', 'task_not_found', 'Ese aviso ya no está activo'),
    ('claim', 'Aceptar', 'not_on_shift', 'No estás en turno'),
    ('complete', 'Entregado', 'task_finished', 'Ese aviso ya no está activo'),
    (
      'complete',
      'Entregado',
      'not_claimed',
      'El aviso vuelve a estar por aceptar',
    ),
    (
      'complete',
      'Entregado',
      'claimed_by_other',
      'Ahora lo tiene otra persona',
    ),
    (
      'release',
      'Dejar para otro',
      'claimed_by_other',
      'Ahora lo tiene otra persona',
    ),
  ]) {
    testWidgets('$route: $code', (tester) async {
      server.tasks = [taskJson('t1', mine: action != 'Aceptar')];
      await harness.open(tester);
      server.reply('POST /tasks/t1/$route', () => apiError(409, code));
      await tapOn(tester, button(action));
      if (action == 'Entregado') {
        await tester.pump(undoWindow);
        await settle(tester);
      }
      expect(find.text(title), findsOneWidget);
      if (code == 'not_on_shift') {
        expect(find.text('Fuera de turno'), findsOneWidget);
      }
    });
  }

  testWidgets('an action without connection says so and can be repeated', (
    tester,
  ) async {
    server.tasks = [taskJson('t1')];
    await harness.open(tester);
    server.reply('POST /tasks/t1/claim', offline);
    await tapOn(tester, button('Aceptar'));
    expect(find.text('Sin conexión'), findsOneWidget);
    expect(
      find.textContaining('No se ha podido aceptar el aviso de Terraza 1'),
      findsOneWidget,
    );
    await tapOn(tester, button('Reintentar'));
    expect(find.text('Sin conexión'), findsNothing);
    expect(find.text('Míos · 1'), findsOneWidget);
  });

  testWidgets('if only the answer was lost, the notice goes away', (
    tester,
  ) async {
    server.tasks = [taskJson('t1')];
    await harness.open(tester);
    server.reply('POST /tasks/t1/claim', () {
      server.tasks = [taskJson('t1', mine: true)];
      return offline();
    });
    await tapOn(tester, button('Aceptar'));
    expect(find.text('Míos · 1'), findsOneWidget);
    expect(button('Reintentar'), findsNothing);
  });

  testWidgets('an old answer does not undo an action', (tester) async {
    server.tasks = [taskJson('t1')];
    await harness.open(tester);
    final old = Completer<http.Response>();
    server.reply('GET /tasks', () => old.future);
    await tester.pump(const Duration(seconds: 5));
    await tapOn(tester, button('Aceptar'));
    old.complete(
      json({
        'server_time': at(0),
        'tasks': [taskJson('t1')],
      }),
    );
    await settle(tester);
    expect(button('Aceptar'), findsNothing);
    expect(find.text('Míos · 1'), findsOneWidget);
  });

  testWidgets('off shift, tasks are seen but not accepted', (tester) async {
    harness.signedInAs('waiter', onShift: false);
    server.tasks = [taskJson('t1')];
    await harness.open(tester);
    expect(find.text('Terraza 1'), findsOneWidget);
    expect(button('Aceptar'), findsNothing);
    expect(find.text('Estás fuera de turno'), findsOneWidget);
    server.tasks = [taskJson('t1'), taskJson('t2')];
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(harness.device.alerts, 0);
    await tapOn(tester, button('Empezar turno'));
    expect(find.text('En turno'), findsOneWidget);
    expect(button('Aceptar'), findsNWidgets(2));
  });

  testWidgets('ending a shift with tasks asks first', (tester) async {
    server.tasks = [taskJson('t1', mine: true)];
    await harness.open(tester);
    await tapOn(tester, find.text('En turno'));
    await tester.pumpAndSettle();
    await tapOn(tester, button('Volver'));
    await tester.pumpAndSettle();
    expect(server.count('PUT /shift'), 0);
    await tapOn(tester, find.text('En turno'));
    await tester.pumpAndSettle();
    server.reply(
      'PUT /shift',
      () => json({'on_shift_since': null, 'released_tasks': 1}),
    );
    await tapOn(tester, button('Terminar turno'));
    await tester.pumpAndSettle();
    expect(find.text('Fuera de turno'), findsOneWidget);
    expect(find.text('Turno terminado'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('Turno terminado'), findsNothing);
  });

  testWidgets('ending a shift without tasks also asks first', (tester) async {
    await harness.open(tester);
    await tapOn(tester, find.text('En turno'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Dejarás de recibir avisos'), findsOneWidget);
    expect(server.count('PUT /shift'), 0);
    await tapOn(tester, button('Terminar turno'));
    await tester.pumpAndSettle();
    expect(find.text('Fuera de turno'), findsOneWidget);
  });

  testWidgets('a new task is highlighted and heard on any tab', (tester) async {
    server.tasks = [taskJson('t1')];
    await harness.open(tester);
    expect(harness.device.alerts, 0, reason: 'nothing is new on opening');
    await tapOn(tester, find.text('Mesas'));
    server.tasks = [taskJson('t1'), taskJson('t2')];
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(harness.device.alerts, 1);
    await tapOn(tester, find.text('Avisos'));
    expect(find.text('NUEVO'), findsOneWidget);
    await tester.pump(const Duration(seconds: 25));
    await settle(tester);
    expect(find.text('NUEVO'), findsNothing);
    expect(harness.device.alerts, 1);
  });

  testWidgets('without connection, keeps the data and says from when', (
    tester,
  ) async {
    server.tasks = [taskJson('t1')];
    await harness.open(tester);
    expect(tag('Conectado'), findsOneWidget);
    server.always['GET /tasks'] = offline;
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(find.text('Terraza 1'), findsOneWidget);
    expect(
      find.textContaining(RegExp(r'Sin conexión · Datos de las \d\d:\d\d$')),
      findsOneWidget,
    );
    server.always.remove('GET /tasks');
    await tapOn(tester, button('Reintentar'));
    expect(tag('Conectado'), findsOneWidget);
  });

  testWidgets('confirms a table from its task', (tester) async {
    server.tasks = [taskJson('t1', kind: 'confirm_session', mine: true)];
    await harness.open(tester);
    server.reply('POST /sessions/session-1/confirm', () {
      server.tasks = [];
      return json({'status': 'open'});
    });
    await tapOn(tester, button('Confirmar mesa'));
    expect(find.text('Terraza 1 confirmada'), findsOneWidget);
    expect(find.text('Nada por aceptar'), findsOneWidget);
  });

  testWidgets('rejecting explains that it cancels the order', (tester) async {
    server.tasks = [taskJson('t1', kind: 'confirm_session', mine: true)];
    await harness.open(tester);
    await tapOn(tester, button('Rechazar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Se cancelará todo su pedido'), findsOneWidget);
    expect(server.count('POST /sessions/session-1/reject'), 0);
    server.reply(
      'POST /sessions/session-1/reject',
      () => apiError(409, 'not_pending'),
    );
    await tapOn(tester, button('Rechazar y cancelar el pedido'));
    await tester.pumpAndSettle();
    expect(find.text('Terraza 1 ya estaba confirmada'), findsOneWidget);
  });

  testWidgets('a bill says what to charge and leads to closing the table', (
    tester,
  ) async {
    server.tasks = [taskJson('t1', kind: 'bill')];
    server.detail = detailJson(
      status: 'bill_requested',
      payment: 'card',
      allServed: true,
    );
    await harness.open(tester);
    expect(tag('Cobrar'), findsOneWidget);
    expect(find.text('Con tarjeta'), findsOneWidget);
    expect(find.text('33,00\u00A0€'), findsOneWidget);
    await tapOn(tester, button('Aceptar'));
    await tapOn(tester, button('Ver la mesa y cobrar'));
    expect(find.text('Cuenta pedida · con tarjeta'), findsOneWidget);
    await tapOn(tester, button('Cobrada: cerrar mesa'));
    await tapOn(tester, button('Cerrar mesa'));
    await tester.pumpAndSettle();
    expect(server.count('POST /sessions/session-1/close'), 1);
  });

  testWidgets('only a manager acts on the tasks of others', (tester) async {
    server.tasks = [taskJson('t1', by: 'Lucía')];
    await harness.open(tester);
    expect(find.text('Terraza 1 · Lucía'), findsOneWidget);
    expect(button('Entregado'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    harness = Harness()
      ..signedInAs('manager')
      ..server.tasks = [taskJson('t1', by: 'Lucía')];
    await harness.open(tester);
    expect(button('Liberar aviso'), findsOneWidget);
    await tapOn(tester, button('Entregado'));
    expect(find.text('Terraza 1 · Lucía'), findsOneWidget);
    expect(find.text('Deshacer'), findsOneWidget);
    expect(button('Liberar aviso'), findsNothing);
    expect(harness.server.count('POST /tasks/t1/complete'), 0);
    await tester.pump(undoWindow);
    await settle(tester);
    expect(harness.server.count('POST /tasks/t1/complete'), 1);
    expect(find.text('Terraza 1 · Lucía'), findsNothing);
  });

  group('undoing a delivery', () {
    const complete = 'POST /tasks/t1/complete';
    const shift = 'PUT /shift';

    /// Accepted and just marked as delivered.
    Future<void> deliver(WidgetTester tester) async {
      server.tasks = [taskJson('t1', mine: true)];
      await harness.open(tester);
      await tapOn(tester, button('Entregado'));
      expect(tag('Entregado'), findsOneWidget);
      expect(server.count(complete), 0);
    }

    Future<void> endShift(WidgetTester tester) async {
      await tapOn(tester, find.text('En turno'));
      await tapOn(tester, button('Terminar turno'));
      await settle(tester);
    }

    testWidgets('undone in time, nothing is sent', (tester) async {
      await deliver(tester);
      await tapOn(tester, button('Deshacer'));
      await tester.pump(undoWindow * 2);
      await settle(tester);
      expect(server.count(complete), 0);
      expect(button('Entregado'), findsOneWidget);
    });

    testWidgets('a double tap does not undo it', (tester) async {
      server.tasks = [taskJson('t1', mine: true)];
      await harness.open(tester);
      final where = tester.getCenter(button('Entregado'));
      await tester.tapAt(where);
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.getRect(button('Deshacer')).contains(where), isTrue);
      await tester.tapAt(where);
      await tester.pump(undoWindow + const Duration(seconds: 1));
      await settle(tester);
      expect(server.count(complete), 1);
    });

    testWidgets('a poll changes nothing, even if it says it is free', (
      tester,
    ) async {
      server.tasks = [taskJson('t1', mine: true)];
      await harness.open(tester);
      // So that a poll falls inside the window.
      await tester.pump(const Duration(seconds: 3));
      await tapOn(tester, button('Entregado'));
      final height = tester.getSize(find.byType(TaskButtons)).height;
      final polls = server.count('GET /tasks');
      server.tasks = [taskJson('t1')];
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(tag('Entregado'), findsOneWidget);
        expect(button('Aceptar'), findsNothing);
        expect(find.text('Nada por aceptar'), findsOneWidget);
        expect(tester.getSize(find.byType(TaskButtons)).height, height);
      }
      expect(server.count('GET /tasks'), greaterThan(polls));
      expect(server.count(complete), 0);
      expect(harness.device.alerts, 0);
    });

    testWidgets('while it is sent, it does not come back', (tester) async {
      await deliver(tester);
      final answer = Completer<http.Response>();
      server.reply(complete, () => answer.future);
      await tester.pump(undoWindow);
      expect(find.text('Enviando…'), findsOneWidget);
      expect(button('Entregado'), findsNothing);
      server.tasks = [];
      answer.complete(json({'task_id': 't1'}));
      await settle(tester);
      expect(find.text('Terraza 1'), findsNothing);
    });

    testWidgets('if it does not arrive, it comes back and can be repeated', (
      tester,
    ) async {
      await deliver(tester);
      server.reply(complete, offline);
      await tester.pump(undoWindow);
      await settle(tester);
      expect(button('Entregado'), findsOneWidget);
      expect(
        find.textContaining('marcar como entregado lo de Terraza 1'),
        findsOneWidget,
      );
      await tapOn(tester, button('Reintentar'));
      expect(server.count(complete), 2);
      expect(find.text('Terraza 1'), findsNothing);
      expect(button('Reintentar'), findsNothing);
    });

    testWidgets('going to the background sends it at once', (tester) async {
      await deliver(tester);
      await background(tester);
      expect(server.count(complete), 1);
      await foreground(tester);
      await tester.pump(undoWindow);
      await settle(tester);
      expect(server.count(complete), 1, reason: 'and only once');
    });

    testWidgets('leaving the tab sends it at once', (tester) async {
      await deliver(tester);
      await tapOn(tester, find.text('Mesas'));
      expect(server.count(complete), 1);
    });

    testWidgets('closing the app sends it at once', (tester) async {
      await deliver(tester);
      await tester.pumpWidget(const SizedBox());
      expect(server.count(complete), 1);
    });

    testWidgets('signing out sends it first', (tester) async {
      await deliver(tester);
      await tapOn(tester, find.byTooltip('Tu cuenta'));
      await tapOn(tester, button('Salir y seguir en turno'));
      await tester.pumpAndSettle();
      expect(server.routes, containsAllInOrder([complete, 'POST /logout']));
    });

    testWidgets('ending the shift waits for it to arrive', (tester) async {
      await deliver(tester);
      final answer = Completer<http.Response>();
      server.reply(complete, () => answer.future);
      await endShift(tester);
      expect(server.count(complete), 1);
      expect(server.count(shift), 0);
      expect(find.text('Cambiando turno…'), findsOneWidget);
      server.tasks = [];
      answer.complete(json({'task_id': 't1'}));
      await settle(tester);
      expect(server.count(shift), 1);
      expect(find.text('Fuera de turno'), findsOneWidget);
    });

    testWidgets('if it does not arrive, the shift goes on', (tester) async {
      await deliver(tester);
      server.reply(complete, offline);
      await endShift(tester);
      expect(server.count(shift), 0);
      expect(find.text('En turno'), findsOneWidget);
      expect(find.text('Sigues en turno'), findsOneWidget);
      expect(find.textContaining('entregado en Terraza 1'), findsOneWidget);
      await tapOn(tester, button('Reintentar'));
      expect(server.count(complete), 2);
      expect(find.text('Sigues en turno'), findsNothing);
      expect(button('Reintentar'), findsNothing);
      await endShift(tester);
      expect(server.count(shift), 1);
    });

    testWidgets('ending the shift while signing out sends it first', (
      tester,
    ) async {
      await deliver(tester);
      await tapOn(tester, find.byTooltip('Tu cuenta'));
      await tapOn(tester, button('Terminar turno y salir'));
      await tester.pumpAndSettle();
      expect(
        server.routes,
        containsAllInOrder([complete, shift, 'POST /logout']),
      );
    });
  });

  testWidgets('warns of a new phone before accepting and before delivering', (
    tester,
  ) async {
    server.tasks = [taskJson('t1', newPhone: true)];
    await harness.open(tester);
    for (final action in ['Aceptar', 'Entregado']) {
      expect(tag('Primer pedido de un móvil nuevo'), findsOneWidget);
      expect(find.text('Terraza 1'), findsOneWidget);
      expect(find.text('2 × Café'), findsOneWidget);
      expect(
        tester.getBottomLeft(tag('Primer pedido de un móvil nuevo')).dy,
        lessThan(tester.getTopLeft(button(action)).dy),
      );
      await tapOn(tester, button(action));
    }
  });

  testWidgets('says which items are from the new phone, if not all', (
    tester,
  ) async {
    // Without the field, as an older API answers: not new.
    final task = taskJson('t1');
    final items = task['items']! as List<Map<String, Object?>>;
    server.tasks = [
      {
        ...task,
        'items': [
          ...items,
          {
            ...items.single,
            'id': 'x',
            'name': 'Agua',
            'first_order_of_new_phone': true,
          },
        ],
      },
      taskJson('t2', table: 'Terraza 2'),
    ];
    await harness.open(tester);
    expect(tag('Primer pedido de un móvil nuevo'), findsOneWidget);
    // Once as an item and once in the warning.
    expect(find.text('2 × Agua'), findsNWidgets(2));
  });

  testWidgets('accepting shows the items it has now', (tester) async {
    server.tasks = [taskJson('t1')];
    await harness.open(tester);
    server.reply('POST /tasks/t1/claim', () {
      server.always['GET /tasks'] = offline;
      return json(taskJson('t1', mine: true, newPhone: true));
    });
    await tapOn(tester, button('Aceptar'));
    expect(tag('Primer pedido de un móvil nuevo'), findsOneWidget);
  });

  testWidgets('signing out on shift warns and can end it', (tester) async {
    await harness.open(tester);
    await tapOn(tester, find.byTooltip('Tu cuenta'));
    await tester.pumpAndSettle();
    expect(find.text('Sigues en turno'), findsOneWidget);
    await tapOn(tester, button('Terminar turno y salir'));
    await tester.pumpAndSettle();
    expect(server.routes, containsAllInOrder(['PUT /shift', 'POST /logout']));
    expect(find.text('Acceso del personal'), findsOneWidget);
  });

  testWidgets('if the shift cannot be ended, it does not sign out', (
    tester,
  ) async {
    await harness.open(tester);
    await tapOn(tester, find.byTooltip('Tu cuenta'));
    await tester.pumpAndSettle();
    server.reply('PUT /shift', offline);
    await tapOn(tester, button('Terminar turno y salir'));
    await tester.pumpAndSettle();
    expect(server.count('POST /logout'), 0);
    expect(
      find.textContaining('No se ha podido terminar el turno'),
      findsOneWidget,
    );
  });

  testWidgets('signs out without connection', (tester) async {
    harness.signedInAs('waiter', onShift: false);
    await harness.open(tester);
    server.always['POST /logout'] = offline;
    await tapOn(tester, find.byTooltip('Tu cuenta'));
    await tester.pumpAndSettle();
    await tapOn(tester, button('Cerrar sesión'));
    await tester.pumpAndSettle();
    expect(find.text('Acceso del personal'), findsOneWidget);
  });
}
