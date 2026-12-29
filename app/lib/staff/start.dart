import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/api_client.dart';
import '../shared/key_value_store.dart';
import '../shared/language.dart';
import 'chosen_language.dart';
import 'device.dart';
import 'staff_session.dart';
import 'ui/staff_app.dart';

/// Staff app: waiter, kitchen, bar and manager. Android, iOS and web.
Future<void> startStaff() async {
  // Invitations carry their token after the `#`, which no server receives.
  setUrlStrategy(PathUrlStrategy(BrowserPlatformLocation(), true));
  WidgetsFlutterBinding.ensureInitialized();
  // Without this, screen readers find an empty page with an English button.
  if (kIsWeb) SemanticsBinding.instance.ensureSemantics();
  final preferences = BrowserStore();
  language.value = await readStaffLanguage(preferences);
  // Phones do not check this for Flutter: its sockets ignore the cleartext rules
  // of Android and iOS. Browsers do.
  if (!kIsWeb && kReleaseMode && !isSecureUrl(apiUrl)) {
    runApp(const MisconfiguredApp());
    return;
  }
  // Shorter than for customers: this app asks again every few seconds.
  final client = ApiClient(timeout: const Duration(seconds: 10));
  final store = sessionStore();
  runApp(
    StaffApp(
      client: client,
      session: StaffSession(client: client, store: store),
      store: store,
      device: Device(),
      preferences: preferences,
    ),
  );
}
