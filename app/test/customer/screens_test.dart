import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orders_app/customer/ui/customer_app.dart';
import 'package:orders_app/shared/language.dart';

import 'support.dart';

void main() {
  final opened = <String>[];
  late FakeServer server;
  setUp(() {
    server = FakeServer();
    opened.clear();
  });

  // The real font: the one of the tests is much wider and proves nothing.
  setUpAll(() async {
    final loader = FontLoader('Roboto');
    for (final weight in ['Regular', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/Roboto-$weight.ttf'));
    }
    await loader.load();
  });

  Future<void> open(WidgetTester tester, {String? token = qrToken}) async {
    await tester.pumpWidget(
      CustomerApp(
        qrToken: token,
        api: server.api,
        store: server.store,
        openLink: opened.add,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder button(String text) => find.ancestor(
    of: find.text(text),
    matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
  );

  bool enabled(WidgetTester tester, String text) =>
      tester.widget<ButtonStyleButton>(button(text)).enabled;

  testWidgets('without a table, asks to scan the QR', (tester) async {
    await open(tester, token: null);
    expect(find.text('Escanea el QR de tu mesa'), findsOneWidget);
    expect(server.menuRequests, isEmpty);
  });

  for (final (status, code) in [
    (404, 'table_not_found'),
    (400, 'invalid_request'),
  ]) {
    testWidgets('$status $code for the menu: the QR is not valid', (
      tester,
    ) async {
      server.menu = () => apiError(status, code);
      await open(tester);
      expect(find.text('Este QR ya no es válido'), findsOneWidget);
    });
  }

  testWidgets('the menu is loaded when the connection returns', (tester) async {
    server.menu = offline;
    await open(tester);
    expect(find.text('No podemos cargar la carta'), findsOneWidget);
    server.menu = () => json(menuJson());
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Bar La Gaviota Inventada'), findsOneWidget);
  });

  testWidgets('a compulsory option must be chosen before adding', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, find.text('Tinto de verano'));
    expect(find.text('Falta elegir: Mezcla'), findsOneWidget);
    expect(find.text('Añadir 1'), findsNothing);
    await tap(tester, find.text('Con limón'));
    expect(find.text('Falta elegir: Mezcla'), findsNothing);
    expect(enabled(tester, 'Añadir 1'), isTrue);
    await tap(tester, button('Añadir 1'));
    await tap(tester, find.text('Ver cuenta · 1 · 3,50\u00A0€'));
    expect(find.text('Tu cuenta'), findsOneWidget);
  });

  testWidgets('the cart bar is there while the cart has something', (
    tester,
  ) async {
    final bar = find.textContaining('Ver cuenta');
    await open(tester);
    expect(bar, findsNothing);
    await tap(tester, find.text('Agua mineral'));
    await tap(tester, find.byTooltip('Una unidad más de Agua mineral'));
    tester.takeAnnouncements();
    await tap(tester, button('Añadir 2'));
    expect(find.text('Ver cuenta · 2 · 4,00\u00A0€'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Ver cuenta, 2 unidades')), findsOne);
    expect(
      tester.takeAnnouncements().single.message,
      'Agua mineral: añadido a la cuenta. Llevas 2 unidades, 4,00\u00A0€.',
    );

    // It takes its own space instead of covering the menu.
    final menu = find.ancestor(
      of: find.text('Bebidas').last,
      matching: find.byType(SingleChildScrollView),
    );
    expect(
      tester.getRect(menu).bottom,
      lessThanOrEqualTo(
        tester.getRect(button('Ver cuenta · 2 · 4,00\u00A0€')).top,
      ),
    );

    // While the order is on its way, its status takes that place.
    server.orderReplies.add(offline);
    await tap(tester, bar);
    await tester.tap(button('Enviar pedido'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Carta'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Sin conexión. Reintentando…'), findsOneWidget);
    expect(bar, findsNothing);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Pedido recibido'), findsOneWidget);
    expect(bar, findsNothing);
  });

  testWidgets('says before sending whether a waiter has to come', (
    tester,
  ) async {
    const unknown =
        'Si es el primer pedido de la mesa, un camarero vendrá a confirmarlo '
        'antes de prepararlo.';
    const pending =
        'Un camarero vendrá a confirmar los pedidos de la mesa antes de '
        'prepararlos.';
    Future<void> fillCart() async {
      await tap(tester, find.text('Carta'));
      await tap(tester, find.text('Agua mineral'));
      await tap(tester, button('Añadir 1'));
      await tap(tester, find.text('Cuenta'));
    }

    await open(tester);
    await fillCart();
    expect(find.text(unknown), findsOneWidget);
    await tap(tester, button('Enviar pedido'));

    await fillCart();
    expect(find.text(pending), findsOneWidget);
    expect(find.text(unknown), findsNothing);

    server.session = () => json(viewJson(status: 'open'));
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.text(pending), findsNothing);
    expect(find.text(unknown), findsNothing);
    expect(enabled(tester, 'Enviar pedido'), isTrue);
  });

  group('the bill', () {
    Future<void> openTable(WidgetTester tester, String status) async {
      server.join = () => json(viewJson(status: status));
      server.session = server.join;
      await open(tester);
      await tap(tester, find.text('Mesa'));
      await tap(tester, button('Ver el pedido de la mesa'));
    }

    testWidgets('is asked for with a way to pay, which can change', (
      tester,
    ) async {
      await openTable(tester, 'open');
      await tap(tester, button('Pedir la cuenta'));
      await tap(tester, button('Volver'));
      expect(server.bills, isEmpty);

      await tap(tester, button('Pedir la cuenta'));
      await tap(tester, button('Con tarjeta'));
      expect(server.bills, ['{"payment_method":"card"}']);
      expect(find.text('Cuenta pedida'), findsOneWidget);
      expect(find.textContaining('con tarjeta'), findsOneWidget);
      expect(find.text('Pedir la cuenta'), findsNothing);

      server.bill = () =>
          json(viewJson(status: 'bill_requested', payment: 'cash'));
      await tap(tester, button('Cambiar forma de pago'));
      await tap(tester, button('En efectivo'));
      expect(server.bills.last, '{"payment_method":"cash"}');
      expect(find.textContaining('en efectivo'), findsOneWidget);
    });

    testWidgets('is not offered until the table is confirmed', (tester) async {
      await openTable(tester, 'pending');
      expect(find.text('Total de la mesa'), findsOneWidget);
      expect(find.text('Pedir la cuenta'), findsNothing);
    });

    testWidgets('can be asked again if it did not arrive', (tester) async {
      await openTable(tester, 'open');
      final answer = server.bill;
      server.bill = offline;
      await tap(tester, button('Pedir la cuenta'));
      await tap(tester, button('Con tarjeta'));
      expect(find.text('No sabemos si ha llegado'), findsOneWidget);
      server.bill = answer;
      await tap(tester, button('Pedir la cuenta'));
      await tap(tester, button('Con tarjeta'));
      expect(find.text('No sabemos si ha llegado'), findsNothing);
      expect(find.text('Cuenta pedida'), findsOneWidget);
    });

    testWidgets('of a table already closed says so', (tester) async {
      await openTable(tester, 'open');
      server.bill = () => apiError(410, 'session_closed');
      await tap(tester, button('Pedir la cuenta'));
      await tap(tester, button('En efectivo'));
      expect(find.text('La mesa está cerrada'), findsOneWidget);
    });
  });

  testWidgets('food and drinks are shown apart, also from the same section', (
    tester,
  ) async {
    server.menu = () => json(menuJson(drinks: {'spritzer', 'water'}));
    await open(tester);
    expect(find.text('Agua mineral'), findsOneWidget);
    expect(find.text('Café'), findsNothing);
    expect(find.text('Bocadillo de tortilla'), findsNothing);

    await tester.tap(button('Comida'));
    await tester.pumpAndSettle();
    expect(find.text('Agua mineral'), findsNothing);
    expect(find.text('Café'), findsOneWidget);
    expect(find.text('Bocadillo de tortilla'), findsOneWidget);
    expect(
      tester.getSemantics(button('Comida')),
      isSemantics(isSelected: true, isButton: true),
    );
  });

  testWidgets('the index marks the current section and keeps it in sight', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.reset);
    server.menu = () => json(menuJson(shortSections: true));
    await open(tester);
    const names = [
      'Bebidas',
      'Bocadillos y hamburguesas',
      'Postres',
      'Cafés e infusiones',
    ];
    void expectCurrent(String name) {
      for (final other in names) {
        expect(
          tester.getSemantics(button(other)),
          isSemantics(isSelected: other == name, isButton: true),
          reason: other,
        );
      }
      final rect = tester.getRect(button(name));
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(360));
    }

    expectCurrent('Bebidas');
    final menu = find.ancestor(
      of: find.text('Terraza 1').first,
      matching: find.byType(SingleChildScrollView),
    );
    await tester.drag(menu, const Offset(0, -560));
    await tester.pumpAndSettle();
    expectCurrent('Bocadillos y hamburguesas');
    await tester.drag(menu, const Offset(0, -2000));
    await tester.pumpAndSettle();
    expectCurrent('Cafés e infusiones');

    // Neither reaches the top, so the one that was tapped counts.
    await tap(tester, button('Postres'));
    expectCurrent('Postres');
    await tap(tester, button('Cafés e infusiones'));
    expectCurrent('Cafés e infusiones');
    await tap(tester, button('Bebidas'));
    expectCurrent('Bebidas');
  });

  testWidgets('the focus ring is only for the keyboard', (tester) async {
    BorderSide? ring() => tester
        .widget<TextButton>(button('Bebidas'))
        .themeStyleOf(tester.element(button('Bebidas')))!
        .side!
        .resolve({WidgetState.focused});
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    await open(tester);
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTouch;
    expect(ring(), isNull);
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    expect(ring()!.width, 3);
  });

  testWidgets('goes to a missing choice that is off screen', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 480);
    addTearDown(tester.view.reset);
    await open(tester);
    await tap(tester, find.text('Tinto de verano'));
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -1000),
    );
    await tester.pumpAndSettle();
    expect(find.text('Con limón').hitTestable(), findsNothing);
    await tester.tap(button('Falta elegir: Mezcla'));
    await tester.pumpAndSettle();
    expect(find.text('Con limón').hitTestable(), findsOneWidget);
  });

  testWidgets('never says "no allergens" while an option may add one', (
    tester,
  ) async {
    await open(tester);
    const undecided = 'Alérgenos según lo que elijas: leche';
    expect(find.text(undecided), findsOneWidget);
    await tap(tester, find.text('Café'));
    expect(find.text(undecided), findsOneWidget);
    expect(find.textContaining('ninguno'), findsNothing);

    await tap(tester, find.text('Solo'));
    expect(
      find.text(
        'Alérgenos de lo que has elegido: ninguno declarado por el local',
      ),
      findsOneWidget,
    );
    expect(find.text('Otras opciones añaden: leche'), findsOneWidget);
    await tap(tester, find.text('Con leche'));
    expect(find.text('Alérgenos: leche'), findsOneWidget);
  });

  testWidgets('says no allergens for an option that left the menu', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, find.text('Bocadillo de tortilla'));
    await tap(tester, find.text('Queso'));
    await tap(tester, button('Añadir 1'));
    await tap(tester, find.text('Cuenta'));
    expect(find.text('Alérgenos: gluten, huevo, leche'), findsOneWidget);
    server.menu = () => json(menuJson(withCheese: false));
    server.orderReplies.add(
      () => apiError(409, 'menu_changed', {'changes': <Object>[]}),
    );
    await tap(tester, button('Enviar pedido'));
    expect(find.textContaining('Quítalo y añádelo otra vez'), findsOneWidget);
    expect(find.textContaining('Alérgenos:'), findsNothing);
  });

  testWidgets('the price and allergens follow the choice', (tester) async {
    await open(tester);
    await tap(tester, find.text('Bocadillo de tortilla'));
    expect(find.text('Alérgenos: gluten, huevo'), findsOneWidget);
    await tap(tester, find.text('Queso'));
    await tap(tester, find.text('Pimiento frito'));
    // The third one is over the maximum.
    await tap(tester, find.text('Beicon'));
    await tap(
      tester,
      find.byTooltip('Una unidad más de Bocadillo de tortilla'),
    );
    expect(find.text('Alérgenos: gluten, huevo, leche'), findsOneWidget);
    expect(find.text('Añadir 2'), findsOneWidget);
    expect(find.text('14,60\u00A0€'), findsOneWidget);
  });

  testWidgets('a sold-out product can be read but not ordered', (tester) async {
    await open(tester);
    await tap(tester, find.text('Gambas al ajillo'));
    expect(find.text('Agotado. No se puede pedir.'), findsOneWidget);
    expect(find.text('Añadir 1'), findsNothing);
  });

  testWidgets('when not accepting orders, sends to a waiter', (tester) async {
    server.menu = () => json(menuJson(accepting: false));
    await open(tester);
    expect(find.text('Ahora no se puede pedir desde el móvil'), findsOneWidget);
    await tap(tester, find.text('Agua mineral'));
    expect(find.textContaining('Pide a un camarero'), findsOneWidget);
    expect(find.text('Añadir 1'), findsNothing);
  });

  testWidgets('orders without a connection and ends at the table', (
    tester,
  ) async {
    server.orderReplies.add(offline);
    await open(tester);
    await tap(tester, find.text('Agua mineral'));
    await tap(tester, button('Añadir 1'));
    await tap(tester, find.text('Cuenta'));
    await tester.tap(button('Enviar pedido'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Sin conexión. Reintentando…'), findsOneWidget);
    expect(find.text('Enviar pedido'), findsNothing);
    expect(find.text('Quitar'), findsNothing);

    await tap(tester, button('Reintentar ahora'));
    expect(find.text('Pedido recibido'), findsOneWidget);
    expect(
      find.text('Un camarero vendrá a confirmar el pedido'),
      findsOneWidget,
    );
    expect(server.orders, hasLength(2));
    expect(server.orders.toSet(), hasLength(1));
  });

  testWidgets('"received" goes away once the table shows progress', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, find.text('Agua mineral'));
    await tap(tester, button('Añadir 1'));
    await tap(tester, find.text('Cuenta'));
    await tap(tester, button('Enviar pedido'));
    expect(find.text('Pedido recibido'), findsOneWidget);
    expect(find.textContaining('todavía no se está preparando'), findsOne);

    // Not confirmed yet: it stays on the menu, and says so.
    server.session = () => json(viewJson());
    await tap(tester, button('Actualizar'));
    await tap(tester, find.text('Carta'));
    expect(find.text('Pedido recibido'), findsOneWidget);
    expect(find.textContaining('no se empieza a preparar'), findsOneWidget);

    await tap(tester, find.text('Mesa'));
    server.session = () => json(viewJson(status: 'open'));
    await tap(tester, button('Actualizar'));
    expect(find.textContaining('Preparándose'), findsOneWidget);
    expect(find.text('Pedido recibido'), findsNothing);
  });

  testWidgets('not accepting on sending is explained only once', (
    tester,
  ) async {
    server.orderReplies.add(() => apiError(423, 'not_accepting_orders'));
    await open(tester);
    await tap(tester, find.text('Agua mineral'));
    await tap(tester, button('Añadir 1'));
    await tap(tester, find.text('Cuenta'));
    server.menu = () => json(menuJson(accepting: false));
    await tap(tester, button('Enviar pedido'));
    const title = 'Ahora no se puede pedir desde el móvil';
    // The one of the menu is in another tab, which is not on screen.
    expect(find.text(title), findsOneWidget);
    await tap(tester, find.byTooltip('Cerrar aviso'));
    expect(find.text(title), findsOneWidget);
    expect(find.text('Enviar pedido'), findsNothing);
  });

  for (final (cents, title, detail) in [
    (600, 'La carta ha cambiado', 'antes 5,50\u00A0€, ahora 6,00\u00A0€'),
    (550, 'El total ha cambiado', 'Ahora el total es 5,50\u00A0€'),
  ]) {
    testWidgets('menu_changed: says "$title"', (tester) async {
      server.orderReplies.add(
        () => apiError(409, 'menu_changed', {
          'changes': <Object>[],
          'current_total_cents': cents,
        }),
      );
      await open(tester);
      await tap(tester, find.text('Bocadillo de tortilla'));
      await tap(tester, button('Añadir 1'));
      await tap(tester, find.text('Cuenta'));
      server.menu = () => json(menuJson(tortillaCents: cents));
      await tap(tester, button('Enviar pedido'));
      expect(find.text(title), findsOneWidget);
      expect(find.textContaining(detail), findsOneWidget);
    });
  }

  testWidgets('the prices of a phone left open follow the venue', (
    tester,
  ) async {
    server.menu = () => json(menuJson(currency: 'USD'));
    await open(tester);
    await tap(tester, find.text('Agua mineral'));
    await tap(tester, button('Añadir 1'));
    expect(find.text(r'Ver cuenta · 1 · $2.00'), findsOneWidget);
    await tap(tester, find.text('Cuenta'));
    server
      ..menu = (() => json(menuJson(currency: 'MXN')))
      ..orderReplies.add(
        () => apiError(409, 'menu_changed', {
          'changes': <Object>[],
          'current_total_cents': 200,
        }),
      );
    await tap(tester, button('Enviar pedido'));
    expect(find.text('La carta ha cambiado'), findsOneWidget);
    expect(
      find.textContaining('antes \$2.00\u00A0USD, ahora \$2.00\u00A0MXN'),
      findsOneWidget,
    );
    server.session = () => json(viewJson(status: 'open', currency: 'MXN'));
    server.orderReplies.add(
      () => json({
        'order_id': 'order-1',
        'view': viewJson(status: 'open', currency: 'MXN'),
      }, 201),
    );
    await tap(tester, button('Enviar pedido'));
    await tap(tester, find.text('Mesa'));
    expect(find.text(r'$16.00'), findsOneWidget);
  });

  testWidgets('says which currency it is before the prices, not for the euro', (
    tester,
  ) async {
    addTearDown(() => language.value = Language.es);
    await open(tester);
    expect(find.textContaining('Precios en'), findsNothing);
    final euros = tester.getTopLeft(find.text('Alergias')).dy;
    await tester.pumpWidget(const SizedBox());

    server.menu = () => json(menuJson(currency: 'EUR'));
    await open(tester);
    expect(find.textContaining('Precios en'), findsNothing);
    expect(tester.getTopLeft(find.text('Alergias')).dy, euros);
    await tester.pumpWidget(const SizedBox());

    server.menu = () => json(menuJson(currency: 'ARS'));
    await open(tester);
    const note = 'Precios en pesos argentinos (ARS)';
    expect(find.bySemanticsLabel(note), findsOneWidget);
    expect(
      tester.getBottomLeft(find.text(note)).dy,
      lessThan(tester.getTopLeft(find.text('\$\u00A03,50')).dy),
    );
    await tap(tester, find.text('English'));
    expect(find.text('Prices in Argentine pesos (ARS)'), findsOneWidget);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('the longest currency fits 320 px at x$scale', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      server.menu = () => json(menuJson(currency: 'USD'));
      await open(tester);
      final note = find.text('Precios en dólares estadounidenses (USD)');
      final rect = tester.getRect(note);
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(320));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  }

  testWidgets('the table shows the status of everything in words', (
    tester,
  ) async {
    server.join = () => json(viewJson(status: 'open'));
    server.session = server.join;
    await open(tester);
    await tap(tester, find.text('Mesa'));
    await tap(tester, button('Ver el pedido de la mesa'));
    for (final label in [
      'Recibido',
      'Preparándose',
      'Listo para servir',
      'Servido',
      'Cancelado',
      'Pedido desde este móvil',
    ]) {
      expect(find.textContaining(label), findsOneWidget, reason: label);
    }
    expect(find.text('16,00\u00A0€'), findsOneWidget);

    server.session = offline;
    await tap(tester, button('Actualizar'));
    expect(find.text('Sin conexión'), findsOneWidget);
    server.session = () => apiError(410, 'session_closed');
    await tap(tester, button('Actualizar'));
    expect(find.text('La mesa está cerrada'), findsOneWidget);
    expect(find.text('Sin conexión'), findsNothing);
  });

  testWidgets('a closed table can be reviewed, also after a reload', (
    tester,
  ) async {
    const url = 'https://g.page/r/abc/review';
    server.join = () => json(viewJson(status: 'open'));
    server.session = server.join;
    await open(tester);
    await tap(tester, find.text('Mesa'));
    await tap(tester, button('Ver el pedido de la mesa'));
    expect(button('Dejar una reseña'), findsNothing);
    server.session = () => apiError(410, 'session_closed', {'review_url': url});
    await tap(tester, button('Actualizar'));
    await tap(tester, button('Dejar una reseña'));
    expect(opened, [url]);

    await tester.pumpWidget(const SizedBox());
    await open(tester);
    await tap(tester, find.text('Mesa'));
    expect(button('Dejar una reseña'), findsOneWidget);
    // Not while they are at a table again.
    server.session = () => json(viewJson(status: 'open'));
    await tap(tester, button('Ver el pedido de la mesa'));
    expect(button('Dejar una reseña'), findsNothing);
  });

  testWidgets('nothing to review if the venue does not ask for it', (
    tester,
  ) async {
    server.join = () => json(viewJson(status: 'open'));
    server.session = () => apiError(410, 'session_closed');
    await open(tester);
    await tap(tester, find.text('Mesa'));
    await tap(tester, button('Ver el pedido de la mesa'));
    await tap(tester, button('Actualizar'));
    expect(find.text('La mesa está cerrada'), findsOneWidget);
    expect(button('Dejar una reseña'), findsNothing);
  });

  testWidgets('the back button returns to the menu before leaving', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, find.text('Mesa'));
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Bar La Gaviota Inventada'), findsOneWidget);
    expect(await tester.binding.handlePopRoute(), isFalse);
  });

  testWidgets('hiding the page stops asking for the table', (tester) async {
    await open(tester);
    await tap(tester, find.text('Mesa'));
    await tap(tester, button('Ver el pedido de la mesa'));
    final change = tester.binding.handleAppLifecycleStateChanged;
    change(AppLifecycleState.inactive);
    change(AppLifecycleState.hidden);
    final before = server.sessionTokens.length;
    await tester.pump(const Duration(minutes: 1));
    expect(server.sessionTokens, hasLength(before));
    change(AppLifecycleState.inactive);
    change(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(server.sessionTokens, hasLength(before + 1));
  });

  // An overflow fails the test by itself.
  for (final (width, height, scale) in [
    (360.0, 640.0, 1.0),
    (360.0, 640.0, 2.0),
    (640.0, 360.0, 1.0),
    (1280.0, 900.0, 1.0),
  ]) {
    testWidgets('every screen fits ${width.toInt()} px at x$scale', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, height);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      server.session = () => json(viewJson(status: 'open'));
      server.orderReplies.addAll([
        () => apiError(410, 'session_closed'),
        offline,
      ]);
      Future<void> checkAccessibility() async {
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }

      await open(tester);
      await checkAccessibility();
      await tap(tester, find.text('Bocadillo de tortilla'));
      await tap(tester, find.text('Queso'));
      await checkAccessibility();
      await tap(tester, button('Añadir 1'));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      await tap(tester, find.text('Cuenta'));
      await checkAccessibility();
      await tester.tap(button('Enviar pedido'));
      await tester.pumpAndSettle();
      expect(find.text('La mesa se había cerrado'), findsOneWidget);
      // The refusal, the cart bar and the menu fit together.
      await tap(tester, find.text('Carta'));
      expect(find.textContaining('Ver cuenta'), findsOneWidget);
      await checkAccessibility();
      await tap(tester, find.text('Cuenta'));
      await tester.tap(button('Enviar pedido'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Sin conexión. Reintentando…'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Pedido recibido'), findsOneWidget);
      await tap(tester, button('Actualizar'));
      expect(find.text('Total de la mesa'), findsOneWidget);
      await checkAccessibility();
    });
  }
}
