import 'package:flutter_test/flutter_test.dart';
import 'package:orders_app/customer/format.dart';
import 'package:orders_app/customer/menu.dart';
import 'package:orders_app/customer/ui/customer_app.dart';
import 'package:orders_app/customer/ui/product_page.dart';

import 'support.dart';

void main() {
  final menu = Menu.fromJson(menuJson());

  test('formats prices in Spanish', () {
    expect(formatEuros(1150), '11,50\u00A0€');
    expect(formatEuros(5), '0,05\u00A0€');
    expect(formatEuros(100000), '1.000,00\u00A0€');
  });

  test('adds the price and the allergens of the chosen options', () {
    final tortilla = menu.product('tortilla')!;
    expect(tortilla.unitPriceCents({}), 550);
    expect(tortilla.unitPriceCents({'cheese', 'pepper'}), 730);
    expect(allergenNames(tortilla.allergensWith({})), 'gluten, huevo');
    expect(
      allergenNames(tortilla.allergensWith({'cheese'})),
      'gluten, huevo, leche',
    );
  });

  test('tells which allergens depend on the options', () {
    final tortilla = menu.product('tortilla')!;
    expect(tortilla.allergensOtherOptionsAdd({}), {'milk'});
    expect(tortilla.allergensOtherOptionsAdd({'cheese'}), isEmpty);
  });

  test('never hides an allergen it does not know', () {
    expect(allergenNames(['something_new', 'milk']), 'leche, something_new');
  });

  test('checks the limits of each group and what is sold out', () {
    final spritzer = menu.product('spritzer')!;
    expect(spritzer.accepts({}), isFalse);
    expect(spritzer.accepts({'lemon'}), isTrue);
    expect(spritzer.accepts({'lemon', 'soda'}), isFalse);
    final tortilla = menu.product('tortilla')!;
    expect(tortilla.accepts({}), isTrue);
    expect(tortilla.accepts({'cheese', 'pepper', 'bacon'}), isFalse);
    expect(tortilla.accepts({'egg'}), isFalse, reason: 'sold out');
    expect(tortilla.accepts({'other'}), isFalse, reason: 'not offered');
  });

  test('reads the QR key only from /t/{qr_token}', () {
    expect(qrTokenFromPath('/t/$qrToken'), qrToken);
    expect(qrTokenFromPath('/t/$qrToken/?utm=x'), qrToken);
    for (final path in ['/', '/t', '/t/', '/t/a b', '/t/$qrToken/x', '/x/1']) {
      expect(qrTokenFromPath(path), isNull, reason: path);
    }
  });

  test('cuts notes at 200 code points without breaking an emoji', () {
    String type(String text) => const NoteLengthFormatter()
        .formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: text))
        .text;
    expect(type('a' * 300), 'a' * 200);
    expect(type('😀' * 201), '😀' * 200);
    // One visible character, three code points.
    expect(type('${'a' * 198}👩‍🍳'), 'a' * 198);
  });
}
