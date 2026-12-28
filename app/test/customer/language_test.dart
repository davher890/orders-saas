import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orders_app/customer/format.dart';
import 'package:orders_app/customer/saved_state.dart';
import 'package:orders_app/customer/ui/customer_app.dart';
import 'package:orders_app/shared/language.dart';
import 'package:orders_app/shared/photo.dart';

import 'support.dart';

void main() {
  late FakeServer server;

  setUp(() => server = FakeServer());
  tearDown(() => language.value = Language.es);

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      CustomerApp(
        qrToken: qrToken,
        api: server.api,
        store: server.store,
        openLink: (_) {},
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('everything changes at once, what is in the cart too', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, find.text('Café'));
    await tap(tester, find.text('Con leche'));
    await tap(tester, find.textContaining('Añadir 1'));
    await tap(tester, find.text('English'));

    expect(find.text('Coffee'), findsOneWidget);
    // Without a translation, in Spanish.
    expect(find.text('Agua mineral'), findsOneWidget);
    expect(find.text('Allergies'), findsOneWidget);
    expect(find.text('Alergias'), findsNothing);
    await tap(tester, find.text('Basket'));
    expect(find.text('Your basket'), findsOneWidget);
    expect(find.text('With milk'), findsOneWidget);
    expect(find.text('Allergens: milk'), findsOneWidget);
    expect(await readLanguage(server.store), Language.en);

    await tap(tester, find.text('Menu'));
    await tap(tester, find.text('Español'));
    expect(find.text('Café'), findsOneWidget);
    expect(await readLanguage(server.store), Language.es);
  });

  testWidgets('what is still to be chosen is said in English too', (
    tester,
  ) async {
    language.value = Language.en;
    await open(tester);
    await tap(tester, find.text('Tinto de verano'));
    // The group has no translation.
    expect(find.text('Still to choose: Mezcla'), findsOneWidget);
    expect(find.textContaining('Falta elegir'), findsNothing);
  });

  testWidgets('what has been ordered has the names of the menu', (
    tester,
  ) async {
    language.value = Language.en;
    server.join = () => json(
      viewJson(
        status: 'open',
        items: [
          viewItemJson(
            'a',
            product: 'coffee',
            options: {'Tipo': 'Con leche', 'Otro': 'Ya no está'},
          ),
        ],
      ),
    );
    server.session = server.join;
    await open(tester);
    await tap(tester, find.text('Table'));
    await tap(tester, find.text('See the order of the table'));
    // An option that has left the menu is only known as it was ordered.
    expect(find.text('With milk, Ya no está'), findsOneWidget);
    await tap(tester, find.text('Ask for the bill'));
    expect(find.text('By card'), findsOneWidget);
  });

  testWidgets('a round chosen in English is repeated by its Spanish names', (
    tester,
  ) async {
    language.value = Language.en;
    server.join = () => json(
      viewJson(
        status: 'open',
        items: [
          viewItemJson('a', product: 'coffee', options: {'Tipo': 'Con leche'}),
        ],
      ),
    );
    server.session = server.join;
    await open(tester);
    await tap(tester, find.text('Table'));
    await tap(tester, find.text('See the order of the table'));
    await tap(tester, find.text('Repeat drinks'));
    expect(find.text('Coffee'), findsWidgets);
    expect(find.text('With milk'), findsWidgets);
  });

  testWidgets('photos are asked for only when they are near', (tester) async {
    await open(tester);
    expect(find.byType(ProductPhoto), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    await tester.pumpWidget(
      const MaterialApp(
        home: SingleChildScrollView(
          child: Column(
            children: [
              SizedBox(height: 3000),
              ProductPhoto('far', width: 80, height: 80),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNothing);
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -2400),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
  });

  test('the language of the phone decides until one is chosen', () async {
    expect([
      for (final code in ['es', 'ca', 'eu', 'gl']) languageFor(code),
    ], everyElement(Language.es));
    expect([languageFor('en'), languageFor('de')], everyElement(Language.en));
    expect(await readLanguage(server.store), isNull);
    server.store.values['customer.v1.language'] = 'xx';
    expect(await readLanguage(server.store), isNull);
  });

  test('the currency of the menu is named in both, except the euro', () {
    List<String?> notes() => Currency.values.map(currencyNote).toList();
    expect(notes(), [
      null,
      'Precios en dólares estadounidenses (USD)',
      'Precios en pesos mexicanos (MXN)',
      'Precios en pesos colombianos (COP)',
      'Precios en pesos chilenos (CLP)',
      'Precios en pesos argentinos (ARS)',
      'Precios en soles peruanos (PEN)',
    ]);
    language.value = Language.en;
    expect(notes(), [
      null,
      'Prices in US dollars (USD)',
      'Prices in Mexican pesos (MXN)',
      'Prices in Colombian pesos (COP)',
      'Prices in Chilean pesos (CLP)',
      'Prices in Argentine pesos (ARS)',
      'Prices in Peruvian soles (PEN)',
    ]);
  });

  test('every allergen has its English name', () {
    language.value = Language.en;
    final english = allergenNames(allergensByCode.keys).split(', ');
    expect(english, hasLength(allergensByCode.length));
    expect(english, contains('tree nuts'));
  });
}
