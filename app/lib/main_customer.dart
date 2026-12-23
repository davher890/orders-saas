import 'package:flutter/semantics.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:material_ui/material_ui.dart';

import 'customer/customer_api.dart';
import 'customer/saved_state.dart';
import 'customer/ui/customer_app.dart';
import 'shared/api_client.dart';

/// Customer web, opened from the table QR. Built apart from the staff app so
/// that customers never download staff code.
void main() {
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
