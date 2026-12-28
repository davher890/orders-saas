import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orders_app/shared/side.dart';
import 'package:orders_app/staff/staff_session.dart';

/// `web/landing.html` cannot import anything, so what it repeats is checked here.
void main() {
  final page = File('web/landing.html').readAsStringSync();

  test('it looks for the session where the app keeps it', () {
    final keys = RegExp(r"localStorage\.getItem\('([^']+)'\)");
    expect(
      [for (final match in keys.allMatches(page)) match[1]],
      [StaffSession.storageKey],
    );
  });

  test('it sends the staff to their way in', () {
    final jump = RegExp(r"location\.replace\('([^']+)'\)");
    expect(
      [for (final match in jump.allMatches(page)) match[1]],
      [staffEntrance],
    );
    expect(page, contains('href="$staffEntrance"'));
  });

  test('every link to a section, also an old one, reaches it', () {
    final ids = {
      for (final match in RegExp(r'\bid="([^"]+)"').allMatches(page)) match[1],
    };
    final links = {
      for (final match in RegExp(r'href="#([^"]+)"').allMatches(page)) match[1],
    };
    expect(links, isNotEmpty);
    expect(ids, containsAll(links));

    final list = RegExp(r'const renamed = \{(.*?)\};', dotAll: true);
    final renamed = {
      for (final match in RegExp(
        r"'([a-z-]+)': '([a-z-]+)'",
      ).allMatches(list.firstMatch(page)![1]!))
        match[1]: match[2],
    };
    expect(renamed, hasLength(13));
    expect(ids, containsAll(renamed.values));
    // An old address that is in use again would lead to the wrong section.
    expect(ids.intersection(renamed.keys.toSet()), isEmpty);
  });

  test('every file it uses exists, and none comes from outside', () {
    final files = {
      for (final match in RegExp(r'/landing/[\w./-]+\.\w+').allMatches(page))
        match[0]!,
    };
    expect(files, isNotEmpty);
    for (final file in files) {
      expect(File('web$file').existsSync(), isTrue, reason: file);
    }
    expect(
      RegExp(r'''(src|srcset)="https?:|url\(["']?https?:''').hasMatch(page),
      isFalse,
    );
  });
}
