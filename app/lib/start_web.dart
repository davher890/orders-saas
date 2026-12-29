import 'dart:async';

import 'package:web/web.dart' as web;

import 'customer/start.dart' deferred as customer;
import 'shared/side.dart';
import 'staff/start.dart' deferred as staff;

/// Downloads only the side that the address asks for. Until it shows something, the
/// loading message of `index.html` stays.
void start() => unawaited(_start());

Future<void> _start() async {
  try {
    if (isCustomerPath(web.window.location.pathname)) {
      await customer.loadLibrary();
      await customer.startCustomer();
    } else {
      await staff.loadLibrary();
      await staff.startStaff();
    }
  } catch (_) {
    // `index.html` says that it has not been possible, with a button to try again.
    web.window.dispatchEvent(web.Event('app-not-loaded'));
    rethrow;
  }
}
