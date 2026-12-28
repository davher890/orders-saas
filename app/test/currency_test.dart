import 'package:flutter_test/flutter_test.dart';
import 'package:orders_app/shared/currency.dart';
import 'package:orders_app/staff/bill_split.dart';
import 'package:orders_app/staff/manager/manager_models.dart';
import 'package:orders_app/staff/manager/product_draft.dart';
import 'package:orders_app/staff/models.dart';

import 'staff/support.dart';

void main() {
  test('writes the amounts as in each country', () {
    for (final (currency, cents, text) in [
      (Currency.eur, 1150, '11,50\u00A0€'),
      (Currency.eur, 5, '0,05\u00A0€'),
      (Currency.eur, 100000, '1.000,00\u00A0€'),
      (Currency.eur, 123456, '1.234,56\u00A0€'),
      (Currency.eur, -150, '-1,50\u00A0€'),
      (Currency.usd, 123450, r'$1,234.50'),
      (Currency.mxn, 123450, r'$1,234.50'),
      (Currency.mxn, 123456700, r'$1,234,567.00'),
      (Currency.pen, 123450, 'S/\u00A01,234.50'),
      (Currency.cop, 1250000, '\$\u00A012.500'),
      (Currency.clp, 1250000, r'$12.500'),
      (Currency.clp, 0, r'$0'),
      (Currency.clp, -100000, r'-$1.000'),
      (Currency.ars, 123450, '\$\u00A01.234,50'),
      // Not hidden, or the sums would not add up.
      (Currency.clp, 250, r'$2,50'),
      (Currency.cop, 1250005, '\$\u00A012.500,05'),
    ]) {
      expect(currency.format(cents), text);
    }
    expect(Currency.mxn.format(350, withCode: true), '\$3.50\u00A0MXN');
    expect(Currency.eur.format(350, withCode: true), '3,50\u00A0€');
    expect(Currency.pen.format(350, withCode: true), 'S/\u00A03.50');
  });

  test('reads the prices as they are typed in each country', () {
    for (final (currency, text, cents) in [
      (Currency.mxn, '1,234.50', 123450),
      (Currency.mxn, r'$ 1,234.5', 123450),
      (Currency.mxn, '1,234', 123400),
      (Currency.mxn, '2,50', 250),
      (Currency.mxn, '45', 4500),
      (Currency.usd, '3.5', 350),
      (Currency.pen, 'S/ 12.50', 1250),
      (Currency.pen, 'S/. 12.50', 1250),
      (Currency.ars, '1.234,50', 123450),
      (Currency.ars, '2.000.000', 200000000),
      (Currency.ars, '2.50', 250),
      (Currency.clp, '12.500', 1250000),
      (Currency.clp, r'$12500', 1250000),
      (Currency.cop, '5.000.000', 500000000),
      // One thousand times more or less, depending on who has typed it.
      (Currency.mxn, '1.234', null),
      (Currency.mxn, '1.234,50', null),
      (Currency.usd, '12.500', null),
      (Currency.pen, '12.500', null),
      (Currency.ars, '1,234', null),
      (Currency.ars, '1,234.50', null),
      (Currency.clp, '12,500', null),
      (Currency.mxn, '12,34', 1234),
      (Currency.mxn, '1,23,4', null),
      (Currency.mxn, '1 50', null),
      (Currency.mxn, '1,50 €', null),
      (Currency.mxn, '-1', null),
      (Currency.mxn, '', null),
    ]) {
      expect(currency.parse(text), cents, reason: '${currency.code} $text');
    }
    for (final currency in Currency.values) {
      for (final cents in [0, 5, 250, 99900, 123456, 1250000, 500000000]) {
        expect(currency.parse(currency.number(cents)), cents);
        expect(currency.parse(currency.format(cents)), cents);
      }
    }
  });

  test('decimals are refused where nobody uses them', () {
    for (final text in ['12,50', '12.50', '12,5', '12.00', r'$1.250,00']) {
      expect(priceProblem(Currency.clp, text), contains('sin decimales'));
      expect(priceProblem(Currency.cop, text), contains('sin decimales'));
      expect(Currency.eur.refusesDecimalsOf(text), isFalse);
    }
    expect(priceProblem(Currency.clp, '12.500'), isNull);
  });

  test('each one has its own maximum', () {
    for (final (currency, units, text) in [
      (Currency.eur, 1000, '1.000,00\u00A0€'),
      (Currency.usd, 1000, r'$1,000.00'),
      (Currency.pen, 5000, 'S/\u00A05,000.00'),
      (Currency.mxn, 20000, r'$20,000.00'),
      (Currency.ars, 2000000, '\$\u00A02.000.000,00'),
      (Currency.clp, 1000000, r'$1.000.000'),
      (Currency.cop, 5000000, '\$\u00A05.000.000'),
    ]) {
      expect(priceProblem(currency, '$units'), isNull);
      expect(priceProblem(currency, '${units + 1}'), 'El máximo es $text');
      expect(priceProblem(currency, priceExample(currency)), isNull);
    }
  });

  test('without a code it is the euro, and an unknown one is an error', () {
    expect(Currency.fromJson(null), Currency.eur);
    expect(Currency.fromJson('PEN'), Currency.pen);
    expect(() => Currency.fromJson('XXX'), throwsStateError);
    // As it was saved on the phone before.
    final old = StaffMember.fromJson(staffJson());
    expect(old.currency, Currency.eur);
    final now = StaffMember.fromJson({...staffJson(), 'currency': 'COP'});
    expect(StaffMember.fromJson(now.toJson()).currency, Currency.cop);
    expect(now.withShift(null).currency, Currency.cop);
  });

  test('the shares always add up', () {
    for (final currency in Currency.values) {
      for (final cents in [0, 100, 250, 2350, 1000000, 1000025, 99999900]) {
        for (final people in [2, 3, 7, 50]) {
          final (:each, :more, :extra) = shareOut(cents, people, currency);
          expect(each * people + more * extra, cents);
          expect(more, lessThan(people));
          if (currency.wholeOnly && cents % 100 == 0) {
            expect([each % 100, extra], [0, 100]);
          }
        }
      }
    }
  });

  test('the dearest unit has to fit, with what can be chosen together', () {
    final group = groupJson()..['max_choices'] = 2;
    final product = productJson(
      'p1',
      'Menú',
      price: 500000000,
      groups: [group],
    );
    ProductDraft draft(List<int> prices) {
      for (final (index, option) in (group['options']! as List).indexed) {
        (option as Map)['price_delta_cents'] = prices[index];
      }
      final section = MenuSection.fromJson(
        sectionJson('s1', 'Carta', products: [product]),
      );
      return ProductDraft.edit(section, section.products.single, Currency.cop);
    }

    expect(draft([500000000, 500000000]).problems, isEmpty);
    final dear = draft([500000000, 500000000]);
    for (var i = 0; i < 2; i++) {
      dear.groups.add(
        GroupDraft.of(
          OptionGroup.fromJson({...group, 'id': 'g$i'}),
          Currency.cop,
        ),
      );
    }
    expect(dear.problems['price'], contains('opciones más caras'));
  });
}
