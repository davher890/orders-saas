import 'package:flutter_test/flutter_test.dart';
import 'package:orders_app/shared/format.dart';
import 'package:orders_app/staff/entry.dart';
import 'package:orders_app/staff/manager/days.dart';
import 'package:orders_app/staff/manager/manager_place.dart';

void main() {
  test('reads prices as they are typed in Spain', () {
    for (final (text, cents) in [
      ('2', 200),
      ('2,5', 250),
      ('2,50', 250),
      ('2.50', 250),
      (' 2,50 € ', 250),
      ('0', 0),
      ('0,07', 7),
      // It would be 28 as a floating point number.
      ('0,29', 29),
      ('1.234,50', 123450),
      ('1.234', 123400),
    ]) {
      expect(Currency.eur.parse(text), cents, reason: text);
    }
    for (final text in [
      '',
      ' ',
      '-1',
      '+1',
      'dos',
      '2,505',
      '2,',
      ',5,',
      '1,2,3',
      '1.23,4',
      '12.34.5',
      '1e3',
      '0x10',
      '２',
    ]) {
      expect(Currency.eur.parse(text), isNull, reason: text);
    }
  });

  test('finds the invitation in whatever has been pasted', () {
    const token = 'abcDEF-_0123456789abcDEF-_0123456789abcdefg';
    for (final text in [
      token,
      ' $token\n',
      '/invite#$token',
      'https://bar.example/invite#$token',
      'Entra aquí: https://bar.example/invite#$token',
    ]) {
      expect(invitationToken(text), token, reason: text);
    }
    expect(invitationToken('https://bar.example/'), isNull);
    expect(invitationToken('hola'), isNull);
    expect(invitationToken(''), isNull);
  });

  test('every place of the panel has an address that leads back to it', () {
    for (final place in [
      ManagerPlace.home,
      const ManagerPlace(ManagerPage.tables),
      const ManagerPlace.menu(),
      const ManagerPlace.menu('s1'),
      const ManagerPlace.product('s1'),
      const ManagerPlace.product('s1', 'p1'),
      const ManagerPlace(ManagerPage.staff),
      const ManagerPlace(ManagerPage.orders),
      const ManagerPlace.history(),
      ManagerPlace.history(DateTime.utc(2026, 12, 23)),
    ]) {
      expect(ManagerPlace.fromUri(place.uri), place, reason: '${place.uri}');
    }
    expect(ManagerPlace.fromUri(Uri(path: '/tasks')), isNull);
  });

  test('the day is the one in Spain, also when the clocks change', () {
    String day(String time) => dayCode(spainDay(DateTime.parse(time)));
    expect(day('2026-12-23T22:59:00Z'), '2026-12-23');
    expect(day('2026-12-23T23:00:00Z'), '2026-12-24');
    expect(day('2026-07-01T21:59:00Z'), '2026-07-01');
    expect(day('2026-07-01T22:00:00Z'), '2026-07-02');
    expect(dayCode(addDays(parseDay('2026-03-28')!, 1)), '2026-03-29');
    expect(dayCode(addDays(parseDay('2026-03-29')!, 1)), '2026-03-30');
    expect(parseDay('2026-02-30'), isNull);
    expect(parseDay('ayer'), isNull);
  });
}
