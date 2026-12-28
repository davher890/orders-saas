import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:orders_app/customer/customer_controller.dart';
import 'package:orders_app/customer/saved_state.dart';
import 'package:orders_app/shared/currency.dart';

import 'support.dart';

/// These use testWidgets only for its fake clock: tester.pump(duration).
void main() {
  late FakeServer server;
  setUp(() => server = FakeServer());

  Future<CustomerController> open(WidgetTester tester) async {
    final controller = server.controller(now: tester.binding.clock.now);
    await controller.start();
    await tester.pump();
    return controller;
  }

  Future<void> add(
    CustomerController controller,
    String productId, {
    Set<String> options = const {},
    int quantity = 1,
    String notes = '',
  }) => controller.addToCart(
    controller.menu!.product(productId)!,
    options,
    quantity: quantity,
    notes: notes,
  );

  Future<CustomerController> openWithCart(WidgetTester tester) async {
    final controller = await open(tester);
    await add(controller, 'water', quantity: 2, notes: ' Sin hielo ');
    return controller;
  }

  testWidgets('saves the key and the exact request before sending', (
    tester,
  ) async {
    final controller = await openWithCart(tester);
    late Map<String, dynamic> saved;
    server.orderReplies.add(() {
      saved = server.store.saved;
      return accepted();
    });
    server.events.clear();
    await controller.sendOrder();

    expect(server.events.take(2), ['save', 'order']);
    final pending = saved['pending'] as Map<String, dynamic>;
    expect(pending['body'], server.orders.single);
    expect(pending['token'], server.orderTokens.single);
    expect(saved['token'], server.orderTokens.single);
    expect(server.orderTokens.single, hasLength(43));
    expect(base64Url.decode('${server.orderTokens.single}='), hasLength(32));
    expect(jsonDecode(server.orders.single), {
      'client_request_id': matches(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      ),
      'currency': 'EUR',
      'expected_total_cents': 400,
      'items': [
        {
          'product_id': 'water',
          'quantity': 2,
          'option_ids': <String>[],
          'notes': 'Sin hielo',
        },
      ],
    });
    expect(controller.phase, SendPhase.received);
    expect(controller.cart, isEmpty);
    expect(server.store.saved['pending'], isNull);
    controller.dispose();
  });

  testWidgets('a second tap does not send again', (tester) async {
    final controller = await openWithCart(tester);
    final reply = Completer<http.Response>();
    server.orderReplies.add(() => reply.future);
    final first = controller.sendOrder();
    final second = controller.sendOrder();
    await tester.pump();
    unawaited(controller.sendOrder());
    unawaited(controller.retryNow());
    await tester.pump();
    expect(controller.phase, SendPhase.sending);
    reply.complete(accepted());
    await Future.wait([first, second]);
    await controller.sendOrder();
    expect(server.orders, hasLength(1));
    controller.dispose();
  });

  testWidgets('retries by itself with the same request, less and less often', (
    tester,
  ) async {
    final controller = await openWithCart(tester);
    server.orderReplies.addAll([
      offline,
      () => http.Response('Bad gateway', 502),
      () => apiError(503, 'try_again'),
      // A captive portal answers 200 with its own page.
      () => http.Response('<html>Wi-Fi</html>', 200),
      // The API never answers: 15 s of timeout.
      () => Completer<http.Response>().future,
    ]);
    await controller.sendOrder();
    expect(controller.phase, SendPhase.retrying);
    expect(controller.serverReached, isFalse);
    expect(controller.cart, hasLength(1), reason: 'only cleared when received');

    await tester.pump(const Duration(milliseconds: 1900));
    expect(server.orders, hasLength(1));
    await tester.pump(const Duration(milliseconds: 100));
    expect(server.orders, hasLength(2));
    expect(controller.serverReached, isTrue);
    for (final seconds in [4, 8, 15]) {
      await tester.pump(Duration(seconds: seconds));
    }
    expect(server.orders, hasLength(5));
    await tester.pump(const Duration(seconds: 15));
    expect(controller.phase, SendPhase.retrying);
    await tester.pump(const Duration(seconds: 15));

    expect(controller.phase, SendPhase.received);
    expect(server.orders, hasLength(6));
    expect(server.orders.toSet(), hasLength(1));
    expect(server.orderTokens.toSet(), hasLength(1));
    controller.dispose();
  });

  testWidgets('after a reload, retries the same request without the menu', (
    tester,
  ) async {
    final before = await openWithCart(tester);
    server.orderReplies.add(offline);
    await before.sendOrder();
    before.dispose();

    server.menu = offline;
    final after = await open(tester);
    expect(server.orders, hasLength(2));
    expect(server.orders.toSet(), hasLength(1));
    expect(server.orderTokens.toSet(), hasLength(1));
    expect(after.phase, SendPhase.received);
    expect(after.cart, isEmpty);
    after.dispose();
  });

  testWidgets('an old order is not sent without asking', (tester) async {
    Future<CustomerController> openNextDay() async {
      final before = await openWithCart(tester);
      server.orderReplies.add(offline);
      await before.sendOrder();
      before.dispose();
      await tester.pump(const Duration(hours: 20));
      return open(tester);
    }

    final first = await openNextDay();
    expect(first.phase, SendPhase.needsConfirmation);
    expect(server.orders, hasLength(1));
    await first.retryNow();
    expect(server.orders, hasLength(2));
    expect(server.orders.toSet(), hasLength(1));
    expect(first.phase, SendPhase.received);
    first.dispose();

    final second = await openNextDay();
    await second.discardPending();
    expect(second.phase, SendPhase.idle);
    expect(second.cart, isEmpty);
    expect(server.store.saved['pending'], isNull);
    expect(server.orders, hasLength(3));
    second.dispose();
  });

  testWidgets('does not send if the phone cannot save the request', (
    tester,
  ) async {
    final controller = await openWithCart(tester);
    server.store.blocked = true;
    await controller.sendOrder();
    expect(server.orders, isEmpty);
    expect(controller.refusal, Refusal.storageBlocked);
    expect(controller.cart, hasLength(1));
    expect(controller.cartLocked, isFalse);
    controller.dispose();
  });

  testWidgets('a tab left behind does not empty the cart of a newer one', (
    tester,
  ) async {
    final oldTab = await openWithCart(tester);
    server.orderReplies.add(offline);
    await oldTab.sendOrder();
    await oldTab.setVisible(false);

    final newTab = await open(tester);
    expect(newTab.phase, SendPhase.received);
    await add(newTab, 'tortilla');
    await tester.pump(const Duration(seconds: 3));
    expect(server.orders, hasLength(3), reason: 'both tabs send the same');
    expect(server.orders.toSet(), hasLength(1));
    expect(server.store.saved['cart'], hasLength(1));
    oldTab.dispose();
    newTab.dispose();
  });

  testWidgets('a retry keeps its key when the table closes meanwhile', (
    tester,
  ) async {
    final controller = await openWithCart(tester);
    await controller.sendOrder();
    await add(controller, 'water');
    server.orderReplies.add(offline);
    server.session = () => apiError(410, 'session_closed');
    await controller.sendOrder();
    await controller.refreshTable();
    expect(controller.tableClosed, isTrue);

    server.orderReplies.add(
      () => json({'order_id': 'o', 'view': viewJson(status: 'closed')}),
    );
    await controller.retryNow();
    expect(server.orderTokens.toSet(), hasLength(1));
    expect(controller.phase, SendPhase.received);
    expect(controller.tableClosed, isTrue);
    controller.dispose();
  });

  group('refused', () {
    testWidgets('409 menu_changed: marks the change and asks again', (
      tester,
    ) async {
      final controller = await open(tester);
      await add(controller, 'tortilla', options: {'pepper'});
      await add(controller, 'water');
      server.menu = () => json(menuJson(tortillaCents: 600));
      server.orderReplies.add(
        () => apiError(409, 'menu_changed', {
          'changes': [
            {'product_id': 'tortilla', 'reason': 'price_changed'},
          ],
          'current_total_cents': 880,
        }),
      );
      await controller.sendOrder();
      expect(controller.canSend, isFalse, reason: 'still the old menu');
      await tester.pump();

      expect(controller.refusal, Refusal.menuChanged);
      expect(server.menuRequests.last.queryParameters, contains('fresh'));
      final [tortilla, water] = controller.cart;
      expect(tortilla.change, LineChange.priceChanged);
      expect(tortilla.line.unitPriceCents, 630);
      expect(tortilla.unitPriceCents, 680);
      expect(water.change, isNull);

      // Nothing is sent until the customer confirms.
      await tester.pump(const Duration(minutes: 1));
      expect(server.orders, hasLength(1));
      await controller.sendOrder();
      expect(server.requestIds.toSet(), hasLength(2));
      expect(jsonDecode(server.orders.last)['expected_total_cents'], 880);
      expect(controller.phase, SendPhase.received);
      controller.dispose();
    });

    testWidgets('409 menu_changed: cannot send until the new menu arrives', (
      tester,
    ) async {
      final controller = await openWithCart(tester);
      server.menu = offline;
      server.orderReplies.add(
        () => apiError(409, 'menu_changed', {'changes': <Object>[]}),
      );
      await controller.sendOrder();
      await tester.pump();
      expect(controller.menuOutdated, isTrue);
      await controller.sendOrder();
      expect(server.orders, hasLength(1));
      server.menu = () => json(menuJson());
      await controller.loadMenu();
      expect(server.menuRequests.last.queryParameters, contains('fresh'));
      expect(controller.canSend, isTrue);
      controller.dispose();
    });

    testWidgets('what can no longer be ordered blocks until removed', (
      tester,
    ) async {
      final controller = await openWithCart(tester);
      await add(controller, 'tortilla');
      await add(controller, 'tortilla', options: {'cheese'});

      server.menu = () => json(menuJson(withCheese: false));
      await controller.loadMenu();
      expect(controller.cart.map((entry) => entry.change), [
        null,
        null,
        LineChange.optionsChanged,
      ]);
      expect(controller.canSend, isFalse);
      await controller.removeLine(controller.cart.last.line.id);
      expect(controller.canSend, isTrue);

      server.menu = () => json(menuJson(tortillaAvailable: false));
      await controller.loadMenu();
      expect(controller.cart.last.change, LineChange.unavailable);
      expect(controller.canSend, isFalse);
      controller.dispose();
    });

    testWidgets('410 session_closed: new key, same cart, and asks again', (
      tester,
    ) async {
      final controller = await openWithCart(tester);
      server.orderReplies.add(() => apiError(410, 'session_closed'));
      await controller.sendOrder();
      expect(controller.refusal, Refusal.sessionClosed);
      expect(controller.cart, hasLength(1));
      expect(controller.tableClosed, isTrue);
      expect(server.store.saved['token'], isNot(server.orderTokens.single));

      await tester.pump(const Duration(minutes: 1));
      expect(server.orders, hasLength(1));
      await controller.sendOrder();
      expect(server.orderTokens.toSet(), hasLength(2));
      expect(server.requestIds.toSet(), hasLength(2));
      expect(controller.tableClosed, isFalse);
      controller.dispose();
    });

    testWidgets('423: keeps the cart and stops ordering', (tester) async {
      final controller = await openWithCart(tester);
      server.menu = () => json(menuJson(accepting: false));
      server.orderReplies.add(() => apiError(423, 'not_accepting_orders'));
      await controller.sendOrder();
      await tester.pump();
      expect(controller.refusal, Refusal.notAccepting);
      expect(controller.canSend, isFalse);
      expect(controller.cart, hasLength(1));
      controller.dispose();
    });

    for (final (status, code, refusal) in [
      (400, 'invalid_request', Refusal.invalidRequest),
      (401, 'missing_token', Refusal.unknown),
      (404, 'table_not_found', Refusal.tableNotFound),
      (409, 'request_conflict', Refusal.requestConflict),
    ]) {
      testWidgets('$status $code: keeps the cart, and the next is new', (
        tester,
      ) async {
        final controller = await openWithCart(tester);
        server.orderReplies.add(() => apiError(status, code));
        await controller.sendOrder();
        await tester.pump(const Duration(minutes: 1));
        expect(controller.refusal, refusal);
        expect(controller.cart, hasLength(1));
        expect(server.orders, hasLength(1));
        await controller.sendOrder();
        expect(server.requestIds.toSet(), hasLength(2));
        controller.dispose();
      });
    }
  });

  group('table', () {
    testWidgets('is polled every 10 s, only while the page is visible', (
      tester,
    ) async {
      final controller = await openWithCart(tester);
      await tester.pump(const Duration(seconds: 30));
      expect(server.sessionTokens, isEmpty, reason: 'nothing ordered yet');
      await controller.sendOrder();
      await tester.pump(const Duration(seconds: 10));
      await tester.pump(const Duration(seconds: 10));
      expect(server.sessionTokens, hasLength(2));

      await controller.setVisible(false);
      await tester.pump(const Duration(minutes: 5));
      expect(server.sessionTokens, hasLength(2));

      await controller.setVisible(true);
      await tester.pump();
      expect(server.sessionTokens, hasLength(3));
      await tester.pump(const Duration(seconds: 10));
      expect(server.sessionTokens, hasLength(4));

      server.session = () => apiError(410, 'session_closed');
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(controller.tableClosed, isTrue);
      expect(server.store.saved['token'], isNot(server.orderTokens.single));
      await tester.pump(const Duration(minutes: 5));
      expect(server.sessionTokens, hasLength(5));
      controller.dispose();
    });

    testWidgets('an older answer does not hide an order just sent', (
      tester,
    ) async {
      final controller = await openWithCart(tester);
      await controller.sendOrder();
      final slow = Completer<http.Response>();
      server.session = () => slow.future;
      final refresh = controller.refreshTable();
      server.orderReplies.add(
        () => json({'order_id': 'o', 'view': viewJson(itemName: 'Nuevo')}),
      );
      await add(controller, 'water');
      await controller.sendOrder();
      slow.complete(json(viewJson(itemName: 'Viejo')));
      await refresh;
      expect(controller.view!.items.first.name, 'Nuevo');
      controller.dispose();
    });

    testWidgets('joining: nothing ordered yet, then the shared order', (
      tester,
    ) async {
      final controller = await open(tester);
      server.join = () => apiError(404, 'no_active_session');
      await controller.joinTable();
      expect(controller.tableNotice, TableNotice.noActiveSession);
      expect(controller.joined, isFalse);

      server.join = () => json(viewJson(status: 'open'));
      await controller.joinTable();
      expect(controller.joined, isTrue);
      expect(controller.view!.items, hasLength(5));
      expect(server.store.saved['joined'], isTrue);
      controller.dispose();
    });
  });

  testWidgets('the cart survives a reload and merges equal lines', (
    tester,
  ) async {
    final before = await open(tester);
    await add(before, 'tortilla', options: {'cheese'});
    await add(before, 'tortilla', options: {'cheese'}, quantity: 2, notes: ' ');
    await add(before, 'tortilla', options: {'cheese'}, notes: 'Poco');
    before.dispose();

    final after = await open(tester);
    expect(after.cart.map((entry) => entry.line.quantity), [3, 1]);
    expect(after.cartTotalCents, 4 * 650);
    after.dispose();
  });

  group('another currency', () {
    testWidgets('a cart from before there were several is in euros', (
      tester,
    ) async {
      (await openWithCart(tester)).dispose();
      final old = server.store.saved;
      ((old['cart'] as List).single as Map).remove('currency');
      server.store.values[storageKey] = jsonEncode(old);

      var controller = await open(tester);
      expect(controller.cart.single.change, isNull);
      expect(controller.cartCurrency, Currency.eur);
      controller.dispose();

      server.menu = () => json(menuJson(currency: 'MXN'));
      controller = await open(tester);
      // The same number, but not the same price.
      expect(controller.cart.single.change, LineChange.priceChanged);
      expect(controller.cart.single.line.currency, Currency.eur);
      expect(controller.cart.single.currency, Currency.mxn);
      await controller.sendOrder();
      final sent = jsonDecode(server.orders.single) as Map;
      expect(sent['currency'], 'MXN');
      expect(sent['expected_total_cents'], 400);
      controller.dispose();
    });

    testWidgets('what cannot be ordered any more is not added up', (
      tester,
    ) async {
      var controller = await openWithCart(tester);
      await add(controller, 'tortilla');
      controller.dispose();
      server.menu = () =>
          json(menuJson(currency: 'MXN', tortillaAvailable: false));
      controller = await open(tester);
      expect(controller.cartTotalCents, 400);
      expect(controller.canSend, isFalse);
      controller.dispose();
    });

    testWidgets('409: nothing is shown in the new one until its menu arrives', (
      tester,
    ) async {
      final controller = await openWithCart(tester);
      server.orderReplies.add(
        () => apiError(409, 'menu_changed', {
          'changes': <Object>[],
          'current_total_cents': 400,
        }),
      );
      final menu = Completer<http.Response>();
      server.menu = () => menu.future;
      await controller.sendOrder();
      expect(controller.refusal, Refusal.menuChanged);
      expect(controller.menuOutdated, isTrue);
      expect(controller.cartCurrency, Currency.eur);
      expect(controller.canSend, isFalse);
      menu.complete(json(menuJson(currency: 'MXN')));
      await tester.pump();
      expect(controller.cartCurrency, Currency.mxn);
      expect(controller.cart.single.change, LineChange.priceChanged);
      await controller.sendOrder();
      expect(server.requestIds.toSet(), hasLength(2));
      expect((jsonDecode(server.orders.last) as Map)['currency'], 'MXN');
      controller.dispose();
    });

    testWidgets('a table in another one brings its menu', (tester) async {
      final controller = await open(tester);
      server
        ..join = (() => json(viewJson(currency: 'COP')))
        ..session = (() => json(viewJson(currency: 'COP')))
        ..menu = () => json(menuJson(currency: 'COP'));
      final before = server.menuRequests.length;
      await controller.joinTable();
      await tester.pump();
      expect(controller.view!.currency, Currency.cop);
      expect(controller.menu!.currency, Currency.cop);
      expect(server.menuRequests, hasLength(before + 1));
      controller.dispose();
    });
  });

  test('damaged saved data is ignored', () async {
    server.store.values[storageKey] = '{"cart": 3';
    final state = await SavedStateRepository(server.store, qrToken).load();
    expect(state.cart, isEmpty);
  });
}
