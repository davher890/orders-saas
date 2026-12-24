import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:orders_app/shared/api_client.dart';
import 'package:orders_app/staff/feed.dart';
import 'package:orders_app/staff/models.dart';

import 'support.dart';

class Numbered implements Snapshot {
  Numbered(this.number);

  final int number;
  @override
  DateTime get serverTime => DateTime.utc(2026);
}

void main() {
  late List<Completer<Numbered>> requests;
  late Feed<Numbered> feed;

  // testWidgets only for its clock.
  void feedTest(String name, Future<void> Function(WidgetTester) body) =>
      testWidgets(name, (tester) async {
        requests = [];
        feed = Feed(() {
          requests.add(Completer());
          return requests.last.future;
        }, now: tester.binding.clock.now);
        await body(tester);
        feed.dispose();
      });

  feedTest('one request at a time, 5 s after the last answer', (tester) async {
    feed.active = true;
    await tester.pump(const Duration(seconds: 12));
    unawaited(feed.refresh());
    expect(requests, hasLength(1));
    requests.last.complete(Numbered(1));
    await tester.pump(const Duration(milliseconds: 4900));
    expect(requests, hasLength(1));
    await tester.pump(const Duration(milliseconds: 200));
    expect(requests, hasLength(2));
  });

  feedTest('stops when hidden and loads at once when shown', (tester) async {
    feed.active = true;
    requests.last.complete(Numbered(1));
    await tester.pump();
    feed.active = false;
    await tester.pump(const Duration(minutes: 5));
    expect(requests, hasLength(1));
    expect(feed.outdated, isTrue);
    feed.active = true;
    expect(requests, hasLength(2));
  });

  feedTest('slows down while it fails, and keeps the last data', (
    tester,
  ) async {
    feed.active = true;
    requests.last.complete(Numbered(1));
    await tester.pump(const Duration(seconds: 5));
    for (final delay in Feed.retryDelays) {
      final before = requests.length;
      requests.last.completeError(const ApiUnavailable());
      await tester.pump();
      expect(feed.failure, isNotNull);
      expect(feed.data!.number, 1);
      await tester.pump(delay - const Duration(milliseconds: 1));
      expect(requests, hasLength(before));
      await tester.pump(const Duration(milliseconds: 1));
      expect(requests, hasLength(before + 1));
    }
    requests.last.complete(Numbered(2));
    await tester.pump(const Duration(seconds: 5));
    expect(feed.failure, isNull);
    expect(feed.data!.number, 2);
  });

  feedTest('an answer older than an action is ignored and asked again', (
    tester,
  ) async {
    feed.active = true;
    requests.last.complete(Numbered(1));
    await tester.pump(const Duration(seconds: 5));
    feed.update((_) => Numbered(100));
    feed.invalidate();
    expect(requests, hasLength(2), reason: 'never two at a time');
    requests.last.complete(Numbered(1));
    await tester.pump();
    expect(feed.data!.number, 100);
    expect(requests, hasLength(3));
    requests.last.complete(Numbered(101));
    await tester.pump();
    expect(feed.data!.number, 101);
  });

  testWidgets('the app polls only while it is visible', (tester) async {
    final harness = Harness()..signedInAs('waiter');
    await harness.open(tester);
    await background(tester);
    final before = harness.server.requests.length;
    await tester.pump(const Duration(minutes: 10));
    expect(harness.server.requests, hasLength(before));
    await foreground(tester);
    expect(harness.server.count('GET /tasks'), 2);
    expect(harness.server.count('GET /me'), 2);
  });
}
