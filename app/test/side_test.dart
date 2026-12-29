import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orders_app/shared/side.dart';

void main() {
  test('only /t belongs to customers', () {
    for (final path in ['/t', '/t/', '/t/abc', '/t/abc/']) {
      expect(isCustomerPath(path), isTrue, reason: path);
    }
    for (final path in [
      '/',
      staffEntrance,
      '/entrar',
      '/tasks',
      '/tables',
      '/invite',
      '/enter',
      '/manage/t/x',
    ]) {
      expect(isCustomerPath(path), isFalse, reason: path);
    }
  });

  test('the web and its worker open the way in of the staff', () {
    expect(staffEntrance, '/login');
    expect(
      File('web/manifest.json').readAsStringSync(),
      // With another id, the web apps already installed would be a different one.
      allOf(contains('"start_url": "$staffEntrance"'), contains('"id": "/"')),
    );
    expect(
      File('web/push-sw.js').readAsStringSync(),
      contains("ENTRANCE = '$staffEntrance'"),
    );
  });

  test('the alerts are read in the language that the server says', () {
    final worker = File('web/push-sw.js').readAsStringSync();
    expect(worker, contains("lang: lang === 'en' ? 'en' : 'es'"));
  });

  test('the old way in of the staff still leads to the new one', () {
    expect(isStaffEntrance('/entrar'), isTrue);
    expect(
      File('web/_redirects').readAsLinesSync(),
      containsAll([
        '/entrar $staffEntrance 301',
        '/entrar/ $staffEntrance 301',
      ]),
    );
  });

  // Otherwise, each side would download the code of the other.
  test('customer, staff and shared code are kept apart', () {
    for (final (folder, others) in [
      ('customer', ['staff']),
      ('staff', ['customer']),
      ('shared', ['staff', 'customer']),
    ]) {
      for (final file in Directory(
        'lib/$folder',
      ).listSync(recursive: true).whereType<File>()) {
        for (final line in file.readAsLinesSync()) {
          if (!RegExp('^(import|export) ').hasMatch(line)) continue;
          for (final other in others) {
            expect(line, isNot(contains('$other/')), reason: file.path);
          }
        }
      }
    }
  });

  // On a phone of the staff, its worker also covers the pages of the customers.
  test('customers have nothing to do with the alerts of the staff', () {
    final push = RegExp('push-sw|serviceWorker|PushManager|Notification\\b');
    for (final file in [
      File('web/landing.html'),
      for (final folder in ['customer', 'shared'])
        ...Directory('lib/$folder').listSync(recursive: true).whereType<File>(),
    ]) {
      expect(file.readAsStringSync(), isNot(contains(push)), reason: file.path);
    }
    final worker = File('web/push-sw.js').readAsStringSync();
    expect(
      worker,
      isNot(matches(RegExp(r"addEventListener\('fetch'|caches\."))),
    );
    // It would replace that worker on every visit.
    expect(
      File('web/index.html').readAsStringSync(),
      isNot(contains('{{flutter_bootstrap_js}}')),
    );
  });

  // They share the storage of the browser.
  test('what each side keeps has its own prefix', () {
    final keys = RegExp(r"\b\w*[kK]ey = '([^']+)'");
    for (final folder in ['customer', 'staff']) {
      final found = [
        for (final file in Directory(
          'lib/$folder',
        ).listSync(recursive: true).whereType<File>())
          for (final match in keys.allMatches(file.readAsStringSync()))
            match[1],
      ];
      expect(found, isNotEmpty);
      expect(found, everyElement(startsWith('$folder.')));
    }
  });
}
