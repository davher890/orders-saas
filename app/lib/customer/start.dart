import 'package:flutter/semantics.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/api_client.dart';
import 'customer_api.dart';
import 'saved_state.dart';
import 'ui/customer_app.dart';

/// Customer web, opened from the QR of a table.
void startCustomer() {
  usePathUrlStrategy();
  final binding = WidgetsFlutterBinding.ensureInitialized();
  // Without this, screen readers find an empty page with an English button.
  SemanticsBinding.instance.ensureSemantics();
  runApp(
    CustomerApp(
      qrToken: qrTokenFromPath(binding.platformDispatcher.defaultRouteName),
      api: CustomerApi(ApiClient()),
      store: BrowserStore(),
    ),
  );
}
