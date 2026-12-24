import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import 'shared/api_client.dart';
import 'shared/key_value_store.dart';
import 'staff/device.dart';
import 'staff/staff_session.dart';
import 'staff/ui/staff_app.dart';

/// Staff app: waiter, kitchen, bar and manager. Android, iOS and web.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Without this, screen readers find an empty page with an English button.
  if (kIsWeb) SemanticsBinding.instance.ensureSemantics();
  // Phones do not check this for Flutter: its sockets ignore the cleartext rules
  // of Android and iOS. Browsers do.
  if (!kIsWeb && kReleaseMode && !isSecureUrl(apiUrl)) {
    runApp(const MisconfiguredApp());
    return;
  }
  // Shorter than for customers: this app asks again every few seconds.
  final client = ApiClient(timeout: const Duration(seconds: 10));
  runApp(
    StaffApp(
      client: client,
      session: StaffSession(client: client, store: sessionStore()),
      device: Device(),
      preferences: BrowserStore(),
    ),
  );
}
