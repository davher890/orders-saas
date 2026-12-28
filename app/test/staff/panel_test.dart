import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:orders_app/staff/manager/ui/qr_view.dart';
import 'package:orders_app/staff/manager/manager_models.dart';
import 'package:orders_app/staff/manager/table_qr.dart';
import 'package:zxing2/qrcode.dart';

import 'support.dart';

/// What a phone reads, looking at [squares] drawn with [scale] pixels each.
String scan(QrSquares squares, {int scale = 4}) {
  final side = squares.size * scale;
  final pixels = Int32List(side * side);
  for (var y = 0; y < side; y++) {
    for (var x = 0; x < side; x++) {
      pixels[y * side + x] = squares.isDark(y ~/ scale, x ~/ scale)
          ? 0xFF000000
          : 0xFFFFFFFF;
    }
  }
  final source = RGBLuminanceSource(side, side, pixels);
  return QRCodeReader().decode(BinaryBitmap(HybridBinarizer(source))).text;
}

Finder field(String label) => find.widgetWithText(TextField, label);

void main() {
  late Harness harness;
  late FakeServer server;
  late FakePanel panel;

  setUp(() {
    harness = Harness()..signedInAs('manager');
    server = harness.server;
    panel = server.panel;
  });

  /// Tall enough for a whole form: what is under test is not the scrolling.
  Future<void> open(WidgetTester tester, String address) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(800, 2400);
    addTearDown(tester.view.reset);
    await harness.open(tester);
    await goTo(tester, address);
  }

  Future<void> choose(WidgetTester tester, String of, String action) async {
    await tapOn(tester, find.byTooltip('Más acciones de $of'));
    await tester.pumpAndSettle();
    await tapOn(tester, find.text(action).last);
    await tester.pumpAndSettle();
  }

  group('access', () {
    for (final role in ['waiter', 'station']) {
      testWidgets('$role has no panel, not even by its address', (
        tester,
      ) async {
        harness = Harness()..signedInAs(role);
        await harness.open(tester);
        expect(find.text('Gestión'), findsNothing);
        await goTo(tester, '/manage/menu');
        expect(find.text('Carta'), findsNothing);
        expect(
          harness.server.routes.where((route) => route.contains('/manager/')),
          isEmpty,
        );
      });
    }

    testWidgets('a manager whose role is changed is taken out of it', (
      tester,
    ) async {
      await open(tester, '/manage/tables');
      expect(find.text('Mesas y QR'), findsWidgets);
      server
        ..member = staffJson()
        ..always['GET /manager/tables'] = (() => apiError(403, 'forbidden'))
        ..always['POST /manager/tables'] = () => apiError(403, 'forbidden');
      await background(tester);
      await foreground(tester);
      expect(find.text('Mesas y QR'), findsNothing);
      expect(find.text('Nada por aceptar'), findsOneWidget);
    });
  });

  group('guide', () {
    testWidgets('says what is missing and goes away by itself', (tester) async {
      harness.signedInAs('manager', onShift: false);
      panel.staff = [personJson('me', 'Ana', role: 'manager', me: true)];
      await open(tester, '/manage');
      expect(find.text('Para empezar a recibir pedidos'), findsOneWidget);
      await tapOn(tester, button('Crear mesas'));
      await tester.enterText(field('Nombre común'), 'Mesa');
      await settle(tester);
      await tapOn(tester, button('Crear 10 mesas'));
      await tester.pumpAndSettle();
      expect(panel.tables, hasLength(10));

      panel.sections = [
        sectionJson('s1', 'Bebidas', products: [productJson('p1', 'Café')]),
      ];
      await goTo(tester, '/manage/menu');
      await goTo(tester, '/manage');
      expect(find.text('Para empezar a recibir pedidos'), findsNothing);
      expect(find.text('No hay nadie en turno'), findsOneWidget);
      await tapOn(tester, button('Empezar turno'));
      expect(find.text('No hay nadie en turno'), findsNothing);
      expect(server.venues('PUT /shift'), ['m1']);
    });
  });

  group('tables', () {
    testWidgets('several at once, with their names beforehand', (tester) async {
      panel.tables = [managedTableJson('t2', 'Terraza 2')];
      await open(tester, '/manage/tables');
      await tapOn(tester, button('Crear mesas'));
      await tester.enterText(field('Nombre común'), 'Terraza');
      await tester.enterText(field('Al número'), '4');
      await settle(tester);
      expect(find.text('Terraza 1 · Terraza 3 · Terraza 4'), findsOneWidget);
      expect(find.text('1 ya existe y se queda como está.'), findsOneWidget);
      // The answer is lost: they are not created twice.
      server.reply('POST /manager/tables', () {
        for (var i = 1; i <= 4; i++) {
          if (i != 2) panel.tables.add(managedTableJson('n$i', 'Terraza $i'));
        }
        return offline();
      });
      await tapOn(tester, button('Crear 3 mesas'));
      expect(find.text('Sin conexión'), findsOneWidget);
      await tapOn(tester, find.byType(FilledButton).last);
      await tester.pumpAndSettle();
      expect(server.bodies('POST /manager/tables').first, {
        'labels': ['Terraza 1', 'Terraza 2', 'Terraza 3', 'Terraza 4'],
      });
      expect(panel.tables, hasLength(4));
      expect(find.text('Terraza 4'), findsOneWidget);
    });

    testWidgets('a range that makes no sense is not sent', (tester) async {
      await open(tester, '/manage/tables');
      await tapOn(tester, button('Crear mesas').first);
      await tester.enterText(field('Nombre común'), 'Terraza');
      for (final (last, error) in [
        ('0', 'El último número no puede ser menor que el primero'),
        ('101', 'Crea como mucho 100 mesas cada vez'),
        ('', 'Escribe dos números, por ejemplo del 1 al 12'),
      ]) {
        await tester.enterText(field('Al número'), last);
        await settle(tester);
        expect(find.textContaining(error), findsOneWidget, reason: last);
        await tapOn(tester, button('Crear mesas').last);
      }
      expect(server.count('POST /manager/tables'), 0);
    });

    testWidgets('rename, retire, restore and renew', (tester) async {
      panel.tables = [
        managedTableJson('t1', 'Terraza 1', status: 'open'),
        managedTableJson('t2', 'Terraza 2'),
        managedTableJson('t3', 'Terraza 3', active: false),
      ];
      await open(tester, '/manage/tables');

      await choose(tester, 'Terraza 2', 'Cambiar nombre');
      server.reply(
        'PUT /manager/tables/t2',
        () => apiError(409, 'label_taken'),
      );
      await tester.enterText(field('Nombre de la mesa'), 'Terraza 1');
      await tapOn(tester, button('Guardar'));
      expect(
        find.text('Ya hay una mesa activa con ese nombre'),
        findsOneWidget,
      );
      await tester.enterText(field('Nombre de la mesa'), 'Barra');
      await tapOn(tester, button('Guardar'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Más acciones de Barra'), findsOneWidget);

      await choose(tester, 'Terraza 1', 'Retirar mesa');
      server.reply(
        'POST /manager/tables/t1/retire',
        () => apiError(409, 'table_in_use'),
      );
      await tapOn(tester, button('Retirar mesa'));
      await tester.pumpAndSettle();
      expect(panel.tables.first['is_active'], isTrue);
      expect(find.textContaining('Terraza 1'), findsWidgets);

      await choose(tester, 'Barra', 'Renovar QR');
      expect(
        find.textContaining('dejará de servir en este momento'),
        findsOneWidget,
      );
      await tapOn(tester, button('Renovar QR'));
      await tester.pumpAndSettle();
      expect(server.bodies('POST /manager/tables/t2/renew-qr'), [
        {'current_qr_token': 'token-t2'},
      ]);

      await tapOn(tester, find.textContaining('Mesas retiradas'));
      for (final code in ['label_taken', 'too_many_tables']) {
        server.reply(
          'POST /manager/tables/t3/restore',
          () => apiError(409, code),
        );
        await tapOn(tester, button('Restaurar'));
        await tester.pumpAndSettle();
        expect(panel.tables.last['is_active'], isFalse);
      }
      await tapOn(tester, button('Restaurar'));
      await tester.pumpAndSettle();
      expect(panel.tables.last['is_active'], isTrue);
    });

    test('the QR says exactly the link of the table', () {
      const token = 'Zx81_abc-DEF0123456789xyzABCDEF0123456789ab';
      final link = tableLink(
        token,
        FakeDevice()..webAddress = 'https://pedir.example.test/',
      );
      expect(link, 'https://pedir.example.test/t/$token');
      final squares = QrSquares(link);
      expect(scan(squares), link);
      for (var i = 0; i < squares.size; i++) {
        for (var margin = 0; margin < 4; margin++) {
          expect(squares.isDark(margin, i), isFalse);
          expect(squares.isDark(i, margin), isFalse);
          expect(squares.isDark(squares.size - 1 - margin, i), isFalse);
          expect(squares.isDark(i, squares.size - 1 - margin), isFalse);
        }
      }
    });

    test('links lead to the web that is open, or to WEB_URL on a phone', () {
      final device = FakeDevice()..webAddress = 'http://localhost:8080';
      expect(tableLink('abc', device), 'http://localhost:8080/t/abc');
      expect(invitationLink('abc', device), 'http://localhost:8080/invite#abc');
      device.webAddress = null;
      expect(tableLink('abc', device), 'http://localhost:8080/t/abc');
    });

    testWidgets('prints one or all of the active ones', (tester) async {
      panel.tables = [
        managedTableJson('t1', 'Terraza <1>'),
        managedTableJson('t2', 'Terraza 2'),
        managedTableJson('t3', 'Vieja', active: false),
      ];
      await open(tester, '/manage/tables');
      await tapOn(tester, button('Imprimir todos los QR'));
      final sheet = harness.device.printed.single;
      expect('<svg'.allMatches(sheet), hasLength(2));
      expect(sheet, contains('Terraza &lt;1&gt;'));
      expect(sheet, isNot(contains('Vieja')));
      expect(sheet, contains('Bar La Gaviota Inventada'));
      expect(sheet, contains('Escanea para ver la carta y pedir'));
      final table = ManagedTable.fromJson(panel.tables[1]);
      expect(
        sheet,
        contains(QrSquares(tableLink(table.qrToken, harness.device)).svg),
      );

      harness.device.canPrint = false;
      await tapOn(tester, button('Imprimir todos los QR'));
      await tester.pumpAndSettle();
      expect(find.text('No se puede imprimir desde aquí'), findsOneWidget);
    });
  });

  group('menu', () {
    setUp(() {
      panel.sections = [
        sectionJson(
          's1',
          'Bebidas',
          products: [
            productJson('p1', 'Café', groups: [groupJson()]),
            productJson('p2', 'Agua'),
          ],
        ),
        sectionJson('s2', 'Raciones'),
      ];
    });

    testWidgets('sections are under what their products are', (tester) async {
      final food = {...productJson('p3', 'Bravas'), 'category': 'food'};
      panel.sections = [
        sectionJson('s1', 'Vinos', products: [productJson('p1', 'Tinto')]),
        sectionJson('s2', 'Raciones', products: [food]),
        sectionJson('s3', 'Postres'),
        sectionJson(
          's4',
          'Desayunos',
          products: [productJson('p4', 'Té'), food],
        ),
      ];
      await open(tester, '/manage/menu');
      final tops = [
        for (final text in ['Bebida', 'Comida', 'Sin productos', 'Variado'])
          tester.getTopLeft(find.text(text).first).dy,
      ];
      expect(tops, [...tops]..sort());
      expect(
        tester.getTopLeft(find.text('Raciones').first).dy,
        greaterThan(tops[1]),
      );
    });

    testWidgets('creates a section', (tester) async {
      await open(tester, '/manage/menu');
      await tapOn(tester, button('Crear sección'));
      await tester.enterText(field('Nombre de la sección'), 'Postres');
      await tapOn(tester, button('Crear sección').last);
      await tester.pumpAndSettle();
      expect(panel.sections.last['name'], 'Postres');
    });

    testWidgets('reorders with buttons, and says if it has changed', (
      tester,
    ) async {
      await open(tester, '/manage/menu/s1');
      await tapOn(tester, find.textContaining('Ordenar'));
      await tester.pumpAndSettle();
      await tapOn(tester, find.byTooltip('Subir Agua'));
      server.reply(
        'PUT /manager/sections/s1/products/order',
        () => apiError(409, 'menu_changed'),
      );
      await tapOn(tester, button('Guardar orden'));
      expect(find.text('La carta ha cambiado'), findsOneWidget);
      await tapOn(tester, find.byTooltip('Bajar Café'));
      await tapOn(tester, button('Guardar orden'));
      await tester.pumpAndSettle();
      expect(server.bodies('PUT /manager/sections/s1/products/order').last, {
        'ids': ['p2', 'p1'],
      });
      expect([for (final p in panel.products) p['id']], ['p2', 'p1']);
    });

    testWidgets('sold out from the list, also the options', (tester) async {
      await open(tester, '/manage/menu/s1');
      await tapOn(tester, find.text('Disponible').last);
      expect(panel.product('p2')['is_available'], isFalse);
      expect(find.text('Agotado'), findsOneWidget);

      await choose(tester, 'Café', 'Opciones agotadas');
      final dialog = find.byType(AlertDialog);
      Finder available() =>
          find.descendant(of: dialog, matching: find.text('Disponible'));
      await tapOn(tester, available().first);
      await tapOn(tester, available().first);
      expect(tag('Así no se puede pedir este producto'), findsOneWidget);
      await tapOn(tester, button('Cerrar'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('No se puede pedir: en «Tipo»'),
        findsOneWidget,
      );
    });

    testWidgets('retires and restores a section', (tester) async {
      await open(tester, '/manage/menu/s1');
      await choose(tester, 'Bebidas', 'Retirar sección');
      expect(find.textContaining('con sus 2 productos'), findsOneWidget);
      await tapOn(tester, button('Retirar sección'));
      await tester.pumpAndSettle();
      expect(panel.sections.first['is_active'], isFalse);
      await tapOn(tester, find.textContaining('Secciones retiradas'));
      await tapOn(tester, button('Restaurar'));
      await tester.pumpAndSettle();
      expect(panel.sections.first['is_active'], isTrue);
    });

    testWidgets('translates one after another what is missing', (tester) async {
      await open(tester, '/manage/menu');
      await tapOn(tester, button('Traducir al inglés (3)'));
      expect(find.text('Bebidas en inglés (1 de 3)'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('s1')), 'Drinks');
      await tapOn(tester, button('Guardar'));
      await tester.pumpAndSettle();
      expect(find.text('Café en inglés (2 de 3)'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('p1')), 'Coffee');
      await tester.enterText(find.byKey(const ValueKey('o2')), ' With milk ');
      await tapOn(tester, button('Guardar'));
      await tester.pumpAndSettle();
      expect(server.bodies('PUT /manager/products/p1/english'), [
        {
          'version': 3,
          'name_en': 'Coffee',
          'description_en': null,
          'option_groups': [
            {'id': 'g1', 'name_en': null},
          ],
          'options': [
            {'id': 'o1', 'name_en': null},
            {'id': 'o2', 'name_en': 'With milk'},
          ],
        },
      ]);
      expect(find.text('Agua en inglés (3 de 3)'), findsOneWidget);
      await tapOn(tester, button('Volver'));
      await tester.pumpAndSettle();
      // The coffee still has two without it.
      expect(button('Traducir al inglés (2)'), findsOneWidget);
    });

    testWidgets('a translation of something changed meanwhile is explained', (
      tester,
    ) async {
      await open(tester, '/manage/menu/s1');
      await choose(tester, 'Agua', 'Textos en inglés');
      server.reply(
        'PUT /manager/products/p2/english',
        () => apiError(409, 'product_changed'),
      );
      await tester.enterText(find.byKey(const ValueKey('p2')), 'Water');
      await tapOn(tester, button('Guardar'));
      expect(find.text('Alguien ha cambiado este producto'), findsOneWidget);
    });

    testWidgets('adds, changes and removes a photo', (tester) async {
      const route = 'PUT /manager/products/p2/photo';
      await open(tester, '/manage/menu/s1');
      await choose(tester, 'Agua', 'Añadir foto');
      // Nothing chosen, and something that is not an image.
      await tapOn(tester, button('Elegir foto'));
      harness.device.photo = Uint8List(0);
      await tapOn(tester, button('Elegir foto'));
      expect(find.textContaining('No se ha podido abrir'), findsOneWidget);
      harness.device.photo = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
      );
      await tapOn(tester, button('Elegir foto'));
      server.reply(route, offline);
      await tapOn(tester, button('Guardar'));
      await tapOn(tester, button('Reintentar'));
      await tester.pumpAndSettle();
      final sent = server.bodies(route);
      expect(sent, hasLength(2));
      expect(sent.first, sent.last);
      expect(
        sent.first,
        containsPair('image', base64Encode(harness.device.photo!)),
      );
      expect(panel.product('p2')['photo_id'], isNotNull);

      await choose(tester, 'Agua', 'Cambiar foto');
      await tapOn(tester, button('Quitar foto'));
      await tapOn(tester, button('Guardar'));
      await tester.pumpAndSettle();
      expect(panel.product('p2')['photo_id'], isNull);
    });
  });

  group('product form', () {
    setUp(() {
      panel.sections = [
        sectionJson(
          's1',
          'Bebidas',
          products: [
            productJson('p1', 'Café', groups: [groupJson()]),
          ],
        ),
        sectionJson('s2', 'Raciones'),
      ];
    });

    Future<void> fill(WidgetTester tester) async {
      await tester.enterText(field('Nombre'), 'Tortilla');
      await tester.enterText(field('Precio, con impuestos'), '8,5');
      await tapOn(tester, button('Comida'));
      await settle(tester);
    }

    Map<String, Object?> sent(int index) {
      final puts = [
        for (final request in server.requests)
          if (request.method == 'PUT' &&
              request.url.path.startsWith('/v1/manager/products/'))
            request,
      ];
      return {
        'path': puts[index].url.path,
        ...jsonDecode(puts[index].body) as Map<String, Object?>,
      };
    }

    int puts() => server.routes
        .where((route) => route.startsWith('PUT /manager/products/'))
        .length;

    testWidgets('does not save until the allergens have been said', (
      tester,
    ) async {
      await open(tester, '/manage/menu/s2/new');
      await fill(tester);
      expect(find.text('Se guardará como 8,50\u00A0€'), findsOneWidget);
      await tapOn(tester, button('Guardar'));
      expect(puts(), 0);
      expect(
        find.textContaining('Marca los que tiene, o «No tiene ninguno»'),
        findsOneWidget,
      );
      // Marking one and unmarking it is not saying that there are none.
      await tapOn(tester, button('Huevo'));
      await tapOn(tester, button('Huevo'));
      await tapOn(tester, button('Guardar'));
      expect(puts(), 0);

      await tapOn(tester, button('Huevo'));
      await tapOn(tester, button('Guardar'));
      expect(sent(0), {
        'path': startsWith('/v1/manager/products/'),
        'version': null,
        'section_id': 's2',
        'name': 'Tortilla',
        'description': null,
        'category': 'food',
        // Suggested by what it is.
        'station': 'kitchen',
        'currency': 'EUR',
        'price_cents': 850,
        'allergens': ['eggs'],
        'option_groups': <Object>[],
      });
      expect(find.text('Tortilla'), findsOneWidget);
      expect(find.text('Tortilla guardado'), findsOneWidget);
      expect(harness.device.warns, isFalse);
    });

    testWidgets('saying that there are none does not wipe what is marked', (
      tester,
    ) async {
      await open(tester, '/manage/menu/s2/new');
      await fill(tester);
      await tapOn(tester, button('Pescado'));
      await tester.tap(button('No tiene ninguno'), warnIfMissed: false);
      await settle(tester);
      await tapOn(tester, button('Guardar'));
      expect(sent(0)['allergens'], ['fish']);
    });

    testWidgets('several in a row keep what is usually the same', (
      tester,
    ) async {
      await open(tester, '/manage/menu/s2/new');
      await fill(tester);
      await tapOn(tester, button('Barra'));
      await tapOn(tester, button('Huevo'));
      await tapOn(tester, button('Añadir opciones'));
      await tapOn(tester, find.byTooltip('Quitar grupo 1'));
      await tapOn(tester, button('Guardar y crear otro'));
      await settle(tester);
      expect(find.text('Tortilla guardado'), findsOneWidget);
      expect(find.text('Crear producto'), findsOneWidget);
      expect(find.text('8,5'), findsNothing);
      expect(harness.device.warns, isFalse);

      // Ready to type the next one. Its allergens have to be said again.
      tester.testTextInput.enterText('Croquetas');
      await settle(tester);
      expect(
        tester.widget<TextField>(field('Nombre')).controller!.text,
        'Croquetas',
      );
      await tester.enterText(field('Precio, con impuestos'), '9');
      await tapOn(tester, button('Guardar y crear otro'));
      expect(puts(), 1);
      expect(find.textContaining('Marca los que tiene'), findsOneWidget);
      await tapOn(tester, button('No tiene ninguno'));

      // It is still to go on with another one after trying again.
      panel.losesSaves = true;
      await tapOn(tester, button('Guardar y crear otro'));
      expect(button('Guardar y crear otro'), findsNothing);
      panel.losesSaves = false;
      await tapOn(tester, button('Reintentar'));
      await settle(tester);
      expect(find.text('Croquetas guardado'), findsOneWidget);
      expect(find.text('Crear producto'), findsOneWidget);
      expect(sent(1)['path'], isNot(sent(0)['path']));
      expect(sent(2)['path'], sent(1)['path']);
      expect(
        [sent(1)['section_id'], sent(1)['category'], sent(1)['station']],
        ['s2', 'food', 'bar'],
      );

      await tapOn(tester, button('Terminar'));
      await tester.pumpAndSettle();
      expect(find.text('¿Salir sin guardar?'), findsNothing);
      expect(find.text('Croquetas'), findsOneWidget);
    });

    testWidgets('goes to what is wrong, also with the keyboard', (
      tester,
    ) async {
      await open(tester, '/manage/menu/s2/new');
      await tester.enterText(field('Nombre'), 'Tortilla');
      await tapOn(tester, button('Guardar'));
      await settle(tester);
      tester.testTextInput.enterText('8,5');
      await settle(tester);
      expect(find.text('Se guardará como 8,50\u00A0€'), findsOneWidget);
    });

    testWidgets('a group with options is not removed by accident', (
      tester,
    ) async {
      await open(tester, '/manage/menu/s1/p1');
      await tapOn(tester, find.byTooltip('Quitar Tipo'));
      await tester.pumpAndSettle();
      await tapOn(tester, button('Volver'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Quitar Tipo'), findsOneWidget);
      await tapOn(tester, find.byTooltip('Quitar Tipo'));
      await tester.pumpAndSettle();
      await tapOn(tester, button('Quitar grupo'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Quitar Tipo'), findsNothing);
    });

    testWidgets('the first product says what comes next', (tester) async {
      panel
        ..sections = [sectionJson('s2', 'Raciones')]
        ..tables = [];
      await open(tester, '/manage');
      await goTo(tester, '/manage/menu/s2/new');
      await fill(tester);
      await tapOn(tester, button('No tiene ninguno'));
      await tapOn(tester, button('Guardar'));
      await settle(tester);
      expect(find.text('Lo siguiente es crear las mesas.'), findsOneWidget);
      await tapOn(tester, button('Ir a las mesas'));
      await tapOn(tester, button('Crear mesas'));
      await tester.enterText(field('Nombre común'), 'Mesa');
      await settle(tester);
      await tapOn(tester, button('Crear 10 mesas'));
      await tester.pumpAndSettle();
      expect(find.textContaining('haya alguien en turno'), findsOneWidget);
      await tapOn(tester, button('Ver el resumen'));
      await tester.pumpAndSettle();
      expect(button('Ver el resumen'), findsNothing);
      expect(find.text('10 mesas activas'), findsOneWidget);
    });

    testWidgets('the options need theirs too', (tester) async {
      await open(tester, '/manage/menu/s2/new');
      await fill(tester);
      await tapOn(tester, button('No tiene ninguno'));
      await tapOn(tester, button('Añadir opciones'));
      await tester.enterText(field('Nombre del grupo'), 'Extras');
      await tester.enterText(field('Opción 1'), 'Con cebolla');
      await tester.enterText(field('Opción 2'), 'Con queso');
      await tester.enterText(field('Suplemento').last, '1');
      await tapOn(tester, button('Opcional'));
      await tapOn(tester, find.byTooltip('Cuántas como máximo: más'));
      await tapOn(tester, button('Guardar'));
      expect(puts(), 0);
      expect(find.textContaining('Marca los que añade'), findsNWidgets(2));
      await tapOn(tester, button('No añade alérgenos').first);
      await tapOn(tester, button('Marcar cuáles añade').last);
      await tapOn(tester, button('Leche').last);
      await tapOn(tester, button('Guardar'));
      final group = (sent(0)['option_groups']! as List).single as Map;
      expect(group['name'], 'Extras');
      expect([group['min_choices'], group['max_choices']], [0, 2]);
      final [onion, cheese] = group['options'] as List;
      expect(onion['allergens'], isEmpty);
      expect(onion['price_delta_cents'], 0);
      expect(cheese['allergens'], ['milk']);
      expect(cheese['price_delta_cents'], 100);
      expect({group['id'], onion['id'], cheese['id']}, hasLength(3));
    });

    testWidgets('a price that makes no sense is not sent', (tester) async {
      await open(tester, '/manage/menu/s1/p1');
      for (final price in ['', 'gratis', '2,505', '1000,01']) {
        await tester.enterText(field('Precio, con impuestos'), price);
        await tapOn(tester, button('Guardar'));
      }
      expect(puts(), 0);
    });

    testWidgets('the form follows the currency of the venue', (tester) async {
      panel.currency = 'CLP';
      panel.product('p1')['price_cents'] = 250;
      await open(tester, '/manage/menu/s1/p1');
      final price = field('Precio, con impuestos');
      // From before the change: neither hidden nor rounded, but not saved again.
      expect(tester.widget<TextField>(price).controller!.text, '2,50');
      expect(tester.widget<TextField>(price).decoration!.prefixText, r'$');
      expect(tester.widget<TextField>(price).decoration!.suffixText, isNull);
      expect(
        tester.widget<TextField>(price).keyboardType,
        const TextInputType.numberWithOptions(),
      );
      for (final (typed, error) in [
        ('2,50', 'En CLP los precios van sin decimales. Por ejemplo, 12.500'),
        ('12.50', 'En CLP los precios van sin decimales. Por ejemplo, 12.500'),
        ('12,500', 'Escribe un precio, por ejemplo 12.500'),
        ('1.000.001', r'El máximo es $1.000.000'),
      ]) {
        await tester.enterText(price, typed);
        await tapOn(tester, button('Guardar'));
        // The supplement of 20 cents has the first of them too.
        expect(find.text(error), findsWidgets, reason: typed);
      }
      expect(puts(), 0);
      await tester.enterText(price, '12.500');
      await settle(tester);
      expect(find.text(r'Se guardará como $12.500'), findsOneWidget);
      // The supplement of 20 cents is still there: it has to be corrected too.
      await tapOn(tester, button('Guardar'));
      expect(puts(), 0);
      await tester.enterText(field('Suplemento').last, '200');
      await tapOn(tester, button('Guardar'));
      expect(sent(0)['price_cents'], 1250000);
      expect(sent(0)['currency'], 'CLP');
    });

    testWidgets(
      'a price typed in another currency is never sent as if it were',
      (tester) async {
        await open(tester, '/manage/menu/s1/p1');
        await tester.enterText(field('Nombre'), 'Cortado');
        await tester.enterText(field('Precio, con impuestos'), '1,80');
        panel.currency = 'MXN';
        await tapOn(tester, button('Guardar'));
        await settle(tester);
        expect(puts(), 1);
        expect(find.text('La divisa del local ha cambiado'), findsOneWidget);
        expect(find.text('Cortado'), findsOneWidget);
        expect(find.text('1,80'), findsOneWidget);
        // Not until somebody has said what to do with them.
        await tapOn(tester, button('Guardar'));
        expect(puts(), 1);
        await tapOn(tester, button('Seguir en MXN'));
        expect(find.text('La divisa del local ha cambiado'), findsNothing);
        expect(find.text('Cortado'), findsOneWidget);
        expect(find.text('1.80'), findsOneWidget);
        expect(find.text('0.20'), findsOneWidget);
        expect(find.text(r'Se guardará como $1.80'), findsOneWidget);
        await tapOn(tester, button('Guardar'));
        expect(sent(1)['currency'], 'MXN');
        expect(panel.product('p1')['price_cents'], 180);
        expect(panel.product('p1')['name'], 'Cortado');
      },
    );

    testWidgets('trying again after losing the answer duplicates nothing', (
      tester,
    ) async {
      await open(tester, '/manage/menu/s2/new');
      await fill(tester);
      await tapOn(tester, button('No tiene ninguno'));
      // It arrives, but nobody knows.
      panel.losesSaves = true;
      await tapOn(tester, button('Guardar'));
      expect(find.text('Sin conexión'), findsOneWidget);
      panel.losesSaves = false;
      // And now it is changed before trying again.
      await tester.enterText(field('Precio, con impuestos'), '9');
      await tapOn(tester, button('Reintentar'));
      await settle(tester);
      expect(sent(1)['path'], sent(0)['path']);
      final saved = panel.products.where((p) => p['name'] == 'Tortilla');
      expect(saved.single['price_cents'], 900);
      expect(find.text('Tortilla guardado'), findsOneWidget);
    });

    testWidgets('somebody else saved it: nothing is lost', (tester) async {
      await open(tester, '/manage/menu/s1/p1');
      expect(find.text('1,50'), findsOneWidget);
      await tester.enterText(field('Precio, con impuestos'), '1,80');
      panel.product('p1')
        ..['version'] = 4
        ..['name'] = 'Café solo';
      await tapOn(tester, button('Guardar'));
      expect(find.text('Otra persona lo ha guardado antes'), findsOneWidget);
      expect(find.text('Guardado ahora: Café solo'), findsOneWidget);
      expect(find.text('Lo tuyo: 1,80\u00A0€'), findsOneWidget);
      expect(find.text('1,80'), findsOneWidget);
      expect(panel.product('p1')['name'], 'Café solo');

      await tapOn(tester, button('Guardar lo mío encima').first);
      expect(sent(1)['version'], 4);
      expect(panel.product('p1')['name'], 'Café');
      expect(panel.product('p1')['price_cents'], 180);
    });

    testWidgets('or it is discarded for theirs', (tester) async {
      await open(tester, '/manage/menu/s1/p1');
      await tester.enterText(field('Precio, con impuestos'), '1,80');
      panel.product('p1')
        ..['version'] = 4
        ..['name'] = 'Café solo';
      await tapOn(tester, button('Guardar'));
      await tapOn(tester, button('Descartar lo mío'));
      expect(find.text('Café solo'), findsOneWidget);
      expect(find.text('1,50'), findsOneWidget);
      expect(harness.device.warns, isFalse);
    });

    testWidgets('leaving with changes asks first', (tester) async {
      await open(tester, '/manage/menu/s1/p1');
      expect(harness.device.warns, isFalse);
      await tester.enterText(field('Nombre'), 'Cortado');
      await settle(tester);
      expect(harness.device.warns, isTrue);
      for (final leave in <Future<void> Function()>[
        () => tapOn(tester, button('Cancelar')),
        () => tapOn(tester, find.text('Avisos')),
        () => tester.binding.handlePopRoute().then((_) {}),
        () => goTo(tester, '/tables'),
      ]) {
        await leave();
        await tester.pumpAndSettle();
        expect(find.text('¿Salir sin guardar?'), findsOneWidget);
        await tapOn(tester, button('Seguir editando'));
        await tester.pumpAndSettle();
        expect(find.text('Cortado'), findsOneWidget);
      }
      await tapOn(tester, button('Cancelar'));
      await tester.pumpAndSettle();
      await tapOn(tester, button('Salir sin guardar'));
      await tester.pumpAndSettle();
      expect(find.text('Editar producto'), findsNothing);
      expect(puts(), 0);
    });

    testWidgets('it is sent once, however many taps', (tester) async {
      await open(tester, '/manage/menu/s1/p1');
      final answer = Completer<http.Response>();
      server.reply('PUT /manager/products/p1', () => answer.future);
      await tapOn(tester, button('Guardar'));
      await tester.tap(button('Guardando…'), warnIfMissed: false);
      await settle(tester);
      expect(puts(), 1);
      answer.complete(json({'id': 'p1', 'version': 4}));
      await settle(tester);
    });
  });

  group('staff', () {
    setUp(() {
      panel.staff = [
        personJson('me', 'Ana', role: 'manager', me: true, onShift: true),
        personJson('luis', 'Luis', onShift: true, tasks: 2),
        personJson('gone', null, active: false),
        personJson('eva', 'Eva', active: false),
      ];
      panel.invitations = [invitationJson('i1', 'station')];
    });

    testWidgets('changes the role and the access', (tester) async {
      await open(tester, '/manage/staff');
      expect(find.text('Cuenta borrada'), findsOneWidget);
      expect(find.byTooltip('Más acciones de Cuenta borrada'), findsNothing);

      await choose(tester, 'Luis', 'Cambiar puesto');
      await tapOn(tester, find.text('Encargado/a').last);
      await tapOn(tester, button('Cambiar puesto'));
      await tester.pumpAndSettle();
      expect(server.bodies('PUT /manager/staff/luis'), [
        {'role': 'manager', 'is_active': true},
      ]);

      await choose(tester, 'Luis', 'Desactivar');
      expect(find.textContaining('su turno terminará'), findsOneWidget);
      // A link they were given would let them in again.
      expect(find.textContaining('1 invitación pendiente'), findsOneWidget);
      await tapOn(tester, button('Desactivar'));
      await tester.pumpAndSettle();
      expect(panel.staff[1]['is_active'], isFalse);

      await choose(tester, 'Eva', 'Reactivar');
      expect(server.bodies('PUT /manager/staff/eva'), [
        {'role': 'waiter', 'is_active': true},
      ]);
    });

    testWidgets('adds somebody without an email, with a QR', (tester) async {
      await open(tester, '/manage/staff');
      await tapOn(tester, button('Añadir con QR'));
      await tester.pumpAndSettle();
      // A manager needs an account.
      expect(find.text('Encargado/a'), findsNothing);
      await tapOn(tester, button('Crear QR'));
      expect(find.text('Escribe su nombre'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Marta');
      server.reply('POST /manager/staff', offline);
      await tapOn(tester, button('Crear QR'));
      await tapOn(tester, button('Crear QR'));
      final sent = server.bodies('POST /manager/staff');
      expect(sent, hasLength(2));
      expect(sent.first, sent.last);
      expect(find.text('QR de Marta'), findsOneWidget);
      expect(find.byType(QrView), findsOneWidget);

      panel.staff.last['access'] = 'active';
      await tester.pump(const Duration(seconds: 3));
      await settle(tester);
      expect(find.text('Marta ya ha entrado'), findsOneWidget);
      await tapOn(tester, button('Hecho'));
      await tester.pumpAndSettle();

      // Another one leaves the phone they use now out, so it asks first.
      await choose(tester, 'Marta', 'Cambiar de móvil');
      expect(find.textContaining('dejará de funcionar'), findsOneWidget);
      final id = panel.staff.last['id'];
      expect(server.count('POST /manager/staff/$id/access'), 1);
      await tapOn(tester, button('Dar otro QR'));
      await tester.pumpAndSettle();
      expect(server.count('POST /manager/staff/$id/access'), 2);
      await tapOn(tester, button('Hecho'));
      await tester.pumpAndSettle();
      expect(tag('QR sin usar'), findsOneWidget);
    });

    testWidgets('the last manager is explained', (tester) async {
      await open(tester, '/manage/staff');
      server.reply(
        'PUT /manager/staff/me',
        () => apiError(409, 'last_manager'),
      );
      await choose(tester, 'Ana', 'Cambiar puesto');
      await tapOn(tester, find.text('Camarero/a').last);
      expect(find.text('Dejarás de administrar este bar'), findsOneWidget);
      await tapOn(tester, button('Cambiar puesto'));
      await tester.pumpAndSettle();
      expect(panel.staff.first['role'], 'manager');
      expect(find.textContaining('encargad'), findsWidgets);
    });

    testWidgets('an invitation shows its link once, to copy or share', (
      tester,
    ) async {
      harness.device.canShare = true;
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await open(tester, '/manage/staff');
      await tapOn(tester, button('Invitar'));
      await tester.pumpAndSettle();
      server.reply(
        'POST /manager/invitations',
        () => apiError(409, 'too_many_invitations'),
      );
      await tapOn(tester, button('Crear enlace'));
      await tapOn(tester, button('Crear enlace'));
      final id = panel.invitations.last['id'];
      final link = 'https://staff.example.test/invite#secret-$id';
      expect(find.text(link), findsOneWidget);
      await tapOn(tester, button('Copiar enlace'));
      expect(copied, [link]);
      expect(button('Copiado'), findsOneWidget);
      await tapOn(tester, button('Compartir'));
      expect(harness.device.shared, [link]);
      await tapOn(tester, button('Hecho'));
      await tester.pumpAndSettle();
      expect(find.text(link), findsNothing);

      // Closing it without having copied it would lose it.
      await tapOn(tester, button('Invitar'));
      await tester.pumpAndSettle();
      await tapOn(tester, button('Crear enlace'));
      await tapOn(tester, button('Hecho'));
      await tester.pumpAndSettle();
      expect(find.text('¿Cerrar sin copiar el enlace?'), findsOneWidget);
      await tapOn(tester, button('Volver'));
      await tester.pumpAndSettle();
      expect(button('Copiar enlace'), findsOneWidget);
      await tapOn(tester, button('Hecho'));
      await tester.pumpAndSettle();
      await tapOn(tester, button('Cerrar'));
      await tester.pumpAndSettle();
      expect(button('Copiar enlace'), findsNothing);

      await tapOn(tester, button('Anular').first);
      await tester.pumpAndSettle();
      await tapOn(tester, button('Anular invitación'));
      await tester.pumpAndSettle();
      expect(server.count('DELETE /manager/invitations/i1'), 1);
    });
  });

  group('statistics', () {
    const route = 'GET /manager/stats';
    void twoVenues() {
      server.account = {
        'name': 'Ana',
        'merchants': [
          merchantJson('m1', 'Bar Uno', 'manager'),
          merchantJson('m2', 'Bar Dos', 'manager'),
          merchantJson('m3', 'Bar Ajeno'),
        ],
      };
      panel.stats = {
        'm1': statsJson(
          sales: 24000,
          tables: 12,
          now: nowJson(),
          weekAgo: 20000,
        ),
        'm2': statsJson(
          sales: 10000,
          tables: 4,
          now: nowJson(onShift: 0, late: 2),
        ),
      };
    }

    testWidgets('of one venue, with the week before', (tester) async {
      panel.stats = {
        'm1': statsJson(
          sales: 24000,
          tables: 12,
          now: nowJson(),
          weekAgo: 20000,
        ),
      };
      await open(tester, '/manage/stats');
      expect(find.text('Todos tus locales'), findsNothing);
      expect(find.text('240,00\u00A0€'), findsOneWidget);
      expect(find.textContaining('20 % más que el'), findsOneWidget);
      expect(find.text('20,00\u00A0€'), findsOneWidget);
      expect(find.text('45 s'), findsOneWidget);
      expect(find.text('14 min'), findsOneWidget);
      // The hours in between are not skipped.
      expect(find.text('14 h'), findsOneWidget);
      expect(find.text('16 h'), findsNothing);
      expect(
        find.text('14 × Bocadillo de calamares con alioli'),
        findsOneWidget,
      );

      final before = server.count(route);
      await tester.pump(const Duration(minutes: 1));
      expect(server.count(route), before + 1);
      // A day that is over does not change.
      await tapOn(tester, find.byTooltip('Día anterior'));
      final then = server.count(route);
      await tester.pump(const Duration(minutes: 3));
      expect(server.count(route), then);
      await goTo(tester, '/manage/staff');
      await tester.pump(const Duration(minutes: 3));
      expect(server.count(route), then);
    });

    testWidgets('a change that is too big to mean anything is not compared', (
      tester,
    ) async {
      final comparison = find.textContaining('que el');
      panel.stats = {'m1': statsJson(sales: 10990, tables: 12, weekAgo: 1000)};
      await open(tester, '/manage/stats');
      expect(find.textContaining('999 % más que el'), findsOneWidget);
      panel.stats = {'m1': statsJson(sales: 11000, tables: 12, weekAgo: 1000)};
      await tapOn(tester, button('Actualizar'));
      await settle(tester);
      expect(find.text('110,00\u00A0€'), findsOneWidget);
      expect(comparison, findsNothing);
      expect(find.textContaining('Sin ventas'), findsNothing);
    });

    /// From the choice of venue, without entering each of them.
    Future<void> openAll(WidgetTester tester) async {
      await harness.session.restore();
      await harness.session.loadAccount();
      await open(tester, '/merchants');
      await tapOn(tester, button('Ver cómo van mis locales'));
      await settle(tester);
    }

    testWidgets('of all the venues one manages, and only those', (
      tester,
    ) async {
      twoVenues();
      await openAll(tester);
      expect(server.venues(route).toSet(), {'m1', 'm2'});
      expect(find.text('Bar Ajeno'), findsNothing);
      expect(find.text('340,00\u00A0€'), findsOneWidget);
      expect(tag('2 avisos con retraso'), findsOneWidget);
      expect(tag('Nadie en turno'), findsOneWidget);
      expect(find.text('75,00\u00A0€'), findsNothing);
      await tapOn(tester, find.text('Bar Dos'));
      // At 15 h, only in its detail.
      expect(find.text('75,00\u00A0€'), findsOneWidget);
      expect(tag('2 avisos con retraso'), findsNWidgets(2));
    });

    testWidgets('never adds up different currencies', (tester) async {
      twoVenues();
      server.account = {
        'name': 'Ana',
        'merchants': [
          for (final id in ['m1', 'm2', 'm3', 'm4'])
            merchantJson(id, 'Bar $id', 'manager'),
        ],
      };
      panel.stats = {
        'm1': statsJson(sales: 24000, tables: 12, now: nowJson()),
        'm2': statsJson(sales: 10000, tables: 4, currency: 'MXN'),
        'm3': statsJson(sales: 50000, tables: 5, currency: 'MXN'),
        'm4': statsJson(sales: 9000000, tables: 3, currency: 'CLP'),
      };
      await openAll(tester);
      // The euros, in the total, in the card of its venue and in its detail.
      expect(find.text('240,00\u00A0€'), findsNWidgets(3));
      expect(
        find.text(
          r'$600.00'
          '\u00A0MXN',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          r'$100.00'
          '\u00A0MXN',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          r'$90.000'
          '\u00A0CLP',
        ),
        findsNWidgets(2),
      );
      expect(
        find.textContaining(
          r'$30.000'
          '\u00A0CLP por mesa',
        ),
        findsOne,
      );
      expect(find.textContaining('9 mesas cobradas'), findsOneWidget);
      await tapOn(tester, find.text('Bar m2'));
      expect(
        find.text(
          r'$75.00'
          '\u00A0MXN',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a long amount gets a wider card, not smaller digits', (
      tester,
    ) async {
      twoVenues();
      panel.stats = {
        'm1': statsJson(sales: 24000, tables: 12),
        'm2': statsJson(sales: 1452000000, tables: 6, currency: 'ARS'),
      };
      await openAll(tester);
      tester.view.physicalSize = const Size(375, 2400);
      await settle(tester);
      double top(String label) => tester.getTopLeft(find.text(label)).dy;
      expect(top('Cobrado'), top('Mesas cobradas'));
      await tapOn(tester, find.text('Bar Dos'));
      expect(top('Cobrado'), lessThan(top('Mesas cobradas')));
    });

    testWidgets('one currency for all is written without its code', (
      tester,
    ) async {
      twoVenues();
      for (final stats in panel.stats.values) {
        stats['currency'] = 'ARS';
      }
      await openAll(tester);
      expect(find.text('\$\u00A0340,00'), findsOneWidget);
      expect(find.textContaining('ARS'), findsNothing);
    });

    testWidgets('one that fails does not hide the others', (tester) async {
      twoVenues();
      server.always[route] = offline;
      await openAll(tester);
      expect(find.text('No hemos podido cargarlo'), findsNWidgets(2));
      expect(find.text('Faltan 2 locales por cargar.'), findsOneWidget);
      server.always.clear();
      server
        ..reply(route, () => json(panel.stats['m1']!))
        ..reply(route, () => apiError(403, 'not_staff'));
      await tapOn(tester, button('Actualizar'));
      await settle(tester);
      expect(find.text('No hemos podido cargarlo'), findsNothing);
      expect(find.text('240,00\u00A0€'), findsOneWidget);
      // It has been removed from the second, not from the open one.
      expect(find.text('Estadísticas'), findsWidgets);
      expect(find.text('Bar Dos'), findsNothing);
    });
  });

  group('orders', () {
    testWidgets('those in progress are polled only while seen', (tester) async {
      panel.active = [orderSessionJson('a', 'Terraza 1', status: 'open')];
      await open(tester, '/manage/orders');
      expect(find.text('Terraza 1'), findsOneWidget);
      expect(find.textContaining('por Marta'), findsOneWidget);
      expect(find.textContaining('Muy caliente'), findsOneWidget);
      expect(find.textContaining('TPV'), findsOneWidget);
      const route = 'GET /manager/orders/active';
      final before = server.count(route);
      await tester.pump(const Duration(seconds: 5));
      expect(server.count(route), before + 1);
      server.always[route] = offline;
      await tester.pump(const Duration(seconds: 5));
      await settle(tester);
      expect(find.text('Terraza 1'), findsOneWidget);
      expect(find.text('Puede que esto no esté al día'), findsOneWidget);
      await goTo(tester, '/manage/staff');
      final then = server.count(route);
      await tester.pump(const Duration(seconds: 30));
      expect(server.count(route), then);
    });

    testWidgets('dates what did not happen on the day it was closed', (
      tester,
    ) async {
      panel.history = {
        null: (
          sessions: [
            {
              ...orderSessionJson('a', 'Mesa 5'),
              'created_at': '2014-12-30T21:05:00Z',
              'closed_at': '2015-01-01T10:00:00Z',
            },
          ],
          next: null,
        ),
      };
      await open(tester, '/manage/orders/history');
      expect(
        find.textContaining('Primer pedido el 30 de diciembre a las'),
        findsOneWidget,
      );
      expect(find.textContaining('Cerrada a las'), findsOneWidget);
    });

    testWidgets(
      'looks for a table in the whole day, not only in what is seen',
      (tester) async {
        const route = 'GET /manager/orders/history';
        panel.history = {
          null: (sessions: [orderSessionJson('a', 'Mesa 1')], next: 'two'),
          'two': (sessions: [orderSessionJson('b', 'Mesa 2')], next: 'three'),
          'three': (sessions: [orderSessionJson('c', 'Terraza 5')], next: null),
        };
        await open(tester, '/manage/orders/history?day=2026-12-23');
        expect(server.count(route), 1);
        await tester.enterText(field('Buscar una mesa'), 'terraza');
        await settle(tester);
        expect(server.count(route), 3);
        expect(find.text('Terraza 5'), findsOneWidget);
        expect(find.text('Mesa 1'), findsNothing);
        expect(find.text('1 de las 3 mesas de ese día.'), findsOneWidget);

        // The next day too, and a failure is never taken for "there is none".
        server.reply(route, offline);
        await tapOn(tester, find.byTooltip('Día anterior'));
        await settle(tester);
        expect(find.text('Reintentar ahora'), findsOneWidget);
        await tapOn(tester, button('Reintentar ahora'));
        await settle(tester);
        expect(find.text('Terraza 5'), findsOneWidget);
        await tester.enterText(field('Buscar una mesa'), 'patio');
        await settle(tester);
        expect(
          find.text('Ninguna mesa con ese nombre ese día'),
          findsOneWidget,
        );
        await tapOn(tester, find.byTooltip('Ver todas las mesas'));
        await settle(tester);
        expect(find.text('Mesa 1'), findsOneWidget);
      },
    );

    testWidgets('the history goes by pages', (tester) async {
      panel.history = {
        null: (sessions: [orderSessionJson('a', 'Terraza 1')], next: 'more'),
        'more': (
          sessions: [
            // Closed meanwhile, so it comes again.
            orderSessionJson('a', 'Terraza 1'),
            orderSessionJson('b', 'Terraza 2', rejected: true),
          ],
          next: null,
        ),
      };
      const route = 'GET /manager/orders/history';
      await open(tester, '/manage/orders/history?day=2026-12-23');
      expect(server.requests.last.url.queryParameters['day'], '2026-12-23');
      expect(find.textContaining('por Luis'), findsOneWidget);
      server.reply(route, offline);
      await tapOn(tester, button('Cargar más'));
      expect(find.text('Terraza 1'), findsOneWidget);
      expect(find.text('No hemos podido cargar más'), findsOneWidget);
      await tapOn(tester, button('Reintentar'));
      expect(find.text('Terraza 1'), findsOneWidget);
      expect(find.text('Terraza 2'), findsOneWidget);
      expect(tag('Rechazada'), findsOneWidget);
      expect(button('Cargar más'), findsNothing);
      expect(find.text('Muy caliente'), findsNothing);
      await tapOn(tester, button('2 artículos').first);
      expect(find.textContaining('Muy caliente'), findsOneWidget);
    });
  });

  testWidgets('the names of the bar and of oneself', (tester) async {
    await open(tester, '/manage');
    await tapOn(tester, find.byTooltip('Tu cuenta'));
    await tester.pumpAndSettle();
    await tapOn(tester, button('Cambiar el nombre del bar'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Nombre del bar'), 'Bar Nuevo');
    server.member = {...server.member, 'merchant_name': 'Bar Nuevo'};
    await tapOn(tester, button('Guardar'));
    await tester.pumpAndSettle();
    expect(server.bodies('PUT /manager/merchant'), [
      {'name': 'Bar Nuevo'},
    ]);
    expect(find.textContaining('Bar Nuevo'), findsWidgets);
  });

  testWidgets('the link for reviews on Google', (tester) async {
    const route = 'PUT /manager/merchant/review-url';
    await open(tester, '/manage');
    await tapOn(tester, find.text('Reseñas en Google'));
    await tester.pumpAndSettle();
    final link = field('Enlace para reseñas');
    for (final wrong in ['http://g.page/r/a', 'https://example.com/g.page']) {
      await tester.enterText(link, wrong);
      await tapOn(tester, button('Guardar'));
      expect(find.textContaining('No es un enlace de Google'), findsOneWidget);
    }
    await tester.enterText(link, ' g.page/r/abc/review ');
    await tapOn(tester, button('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('Se piden al cerrar cada mesa'), findsOneWidget);
    await tapOn(tester, find.text('Reseñas en Google'));
    await tester.pumpAndSettle();
    await tester.enterText(link, '');
    await tapOn(tester, button('Guardar'));
    await tester.pumpAndSettle();
    expect(server.bodies(route), [
      {'google_review_url': 'https://g.page/r/abc/review'},
      {'google_review_url': null},
    ]);
    expect(find.text('Pídelas al cerrar cada mesa'), findsOneWidget);
  });

  group('currency', () {
    const route = 'PUT /manager/merchant/currency';
    Future<void> choose(WidgetTester tester, String name) async {
      await tapOn(tester, find.text('Divisa'));
      await tester.pumpAndSettle();
      await tapOn(tester, find.text(name).last);
    }

    testWidgets('says what changes with it before saving', (tester) async {
      panel.sections = [
        sectionJson('s1', 'Bebidas', products: [productJson('p1', 'Café')]),
      ];
      await open(tester, '/manage');
      expect(find.text('Euro (EUR)'), findsOneWidget);
      await choose(tester, 'Peso mexicano (MXN)');
      await tapOn(tester, button('Continuar'));
      expect(server.count(route), 0);
      expect(find.text('Los precios no se convierten'), findsOneWidget);
      expect(
        find.textContaining('3,50\u00A0€ pasa a ser \$3.50.'),
        findsOneWidget,
      );
      expect(find.textContaining('El historial'), findsOneWidget);
      expect(find.textContaining('sin decimales'), findsNothing);
      expect(find.textContaining('«Pausar pedidos»'), findsOneWidget);

      await tapOn(tester, button('Volver'));
      await tapOn(tester, find.text('Peso chileno (CLP)'));
      await tapOn(tester, button('Continuar'));
      expect(find.textContaining('sin decimales'), findsOneWidget);
      final menus = server.count('GET /manager/menu');
      final me = server.count('GET /me');
      await tapOn(tester, button('Cambiar la divisa'));
      await tester.pumpAndSettle();
      expect(server.bodies(route), [
        {'currency': 'CLP'},
      ]);
      expect(find.text('Peso chileno (CLP)'), findsOneWidget);
      expect(server.count('GET /manager/menu'), menus + 1);
      expect(server.count('GET /me'), me + 1);
      await goTo(tester, '/manage/menu/s1');
      expect(find.text(r'$1,50'), findsOneWidget);
    });

    testWidgets('two with the same symbol are told apart', (tester) async {
      panel.currency = 'USD';
      await open(tester, '/manage');
      await choose(tester, 'Peso mexicano (MXN)');
      await tapOn(tester, button('Continuar'));
      expect(
        find.textContaining('\$3.50\u00A0USD pasa a ser \$3.50\u00A0MXN'),
        findsOneWidget,
      );
    });

    testWidgets('not with a table open, and the same one sends nothing', (
      tester,
    ) async {
      panel.tables = [managedTableJson('t1', 'Terraza 1', status: 'open')];
      await open(tester, '/manage');
      await choose(tester, 'Euro (EUR)');
      await tapOn(tester, button('Guardar'));
      await tester.pumpAndSettle();
      expect(server.count(route), 0);

      await choose(tester, 'Sol peruano (PEN)');
      await tapOn(tester, button('Continuar'));
      await tapOn(tester, button('Cambiar la divisa'));
      expect(find.text('Hay mesas sin cerrar'), findsOneWidget);
      panel.tables = [managedTableJson('t1', 'Terraza 1')];
      // The answer is lost, and trying again is safe.
      server.reply(route, offline);
      await tapOn(tester, button('Cambiar la divisa'));
      await tapOn(tester, button('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text('Sol peruano (PEN)'), findsOneWidget);
    });

    testWidgets('a double tap does not skip the warning', (tester) async {
      await open(tester, '/manage');
      await choose(tester, 'Peso mexicano (MXN)');
      final target = tester.getCenter(button('Continuar'));
      await tester.tapAt(target);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(button('Cambiar la divisa'));
      await settle(tester);
      expect(server.count(route), 0);
      expect(find.text('Los precios no se convierten'), findsOneWidget);
      await tapOn(tester, button('Cambiar la divisa'));
      expect(server.count(route), 1);
    });

    testWidgets('on a small screen, each step and the refusal are in sight', (
      tester,
    ) async {
      panel.tables = [managedTableJson('t1', 'Terraza 1', status: 'open')];
      await open(tester, '/manage');
      tester.view.physicalSize = const Size(812, 375);
      await settle(tester);
      await choose(tester, 'Sol peruano (PEN)');
      await tapOn(tester, button('Continuar'));
      expect(find.textContaining('¿Cambiar a').hitTestable(), findsOneWidget);
      // Without `tapOn`, which would scroll.
      await tester.tap(button('Cambiar la divisa'));
      await tester.pumpAndSettle();
      expect(find.text('Hay mesas sin cerrar').hitTestable(), findsOneWidget);
    });

    testWidgets('after losing the answer, the one of before is sent too', (
      tester,
    ) async {
      await open(tester, '/manage');
      await choose(tester, 'Peso mexicano (MXN)');
      await tapOn(tester, button('Continuar'));
      server.reply(route, offline);
      await tapOn(tester, button('Cambiar la divisa'));
      await tapOn(tester, button('Volver'));
      // The problem was of the step that has been left.
      expect(button('Reintentar'), findsNothing);
      await tapOn(tester, find.text('Euro (EUR)').last);
      await tapOn(tester, button('Guardar'));
      await tester.pumpAndSettle();
      expect(server.bodies(route).last, {'currency': 'EUR'});
      expect(find.text('Divisa'), findsOneWidget);
      expect(find.text('Euro (EUR)'), findsOneWidget);
    });

    testWidgets('going back returns to the choice, and from there it closes', (
      tester,
    ) async {
      final choice = find.textContaining('Es la de la carta');
      final warning = find.text('Los precios no se convierten');
      await open(tester, '/manage');
      await choose(tester, 'Peso mexicano (MXN)');
      for (final (name, back) in <(String, Future<void> Function())>[
        ('button', () => tester.tap(button('Volver'))),
        ('Escape', () => tester.sendKeyEvent(LogicalKeyboardKey.escape)),
        ('system', () => tester.binding.handlePopRoute()),
        ('outside', () => tester.tapAt(const Offset(4, 4))),
      ]) {
        await tapOn(tester, button('Continuar'));
        await tester.pumpAndSettle();
        expect(warning, findsOneWidget, reason: name);
        await back();
        await tester.pumpAndSettle();
        expect(warning, findsNothing, reason: name);
        // With what was chosen still there.
        expect(choice, findsOneWidget, reason: name);
        expect(button('Continuar'), findsOneWidget, reason: name);
      }
      await tester.pump(const Duration(milliseconds: 400));
      await tapOn(tester, button('Volver'));
      await tester.pumpAndSettle();
      expect(choice, findsNothing);
      expect(server.count(route), 0);
    });

    testWidgets('a double tap on going back does not close it', (tester) async {
      await open(tester, '/manage');
      await choose(tester, 'Peso mexicano (MXN)');
      await tapOn(tester, button('Continuar'));
      await tester.tap(button('Volver'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(button('Volver'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Es la de la carta'), findsOneWidget);
    });

    testWidgets('there is no way back while it is being saved', (tester) async {
      await open(tester, '/manage');
      await choose(tester, 'Peso mexicano (MXN)');
      await tapOn(tester, button('Continuar'));
      await tester.pump(const Duration(milliseconds: 400));
      final answer = Completer<http.Response>();
      server.reply(route, () => answer.future);
      await tester.tap(button('Cambiar la divisa'));
      await tester.pump();
      expect(
        tester.widget<ButtonStyleButton>(button('Volver')).enabled,
        isFalse,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.binding.handlePopRoute();
      await tester.tapAt(const Offset(4, 4));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Los precios no se convierten'), findsOneWidget);
      expect(find.text('Cambiando…'), findsOneWidget);
      answer.complete(json({'currency': 'MXN'}));
      await tester.pumpAndSettle();
      expect(find.text('Los precios no se convierten'), findsNothing);
      expect(server.count(route), 1);
    });

    testWidgets('the history is shown in the one of now', (tester) async {
      panel
        ..currency = 'PEN'
        ..history = {
          null: (sessions: [orderSessionJson('a', 'Mesa 1')], next: null),
        };
      await open(tester, '/manage/orders/history?day=2026-12-23');
      expect(find.text('S/\u00A03.40'), findsOneWidget);
    });
  });
}
