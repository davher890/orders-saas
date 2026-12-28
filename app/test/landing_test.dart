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
