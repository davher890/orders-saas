import 'package:flutter/semantics.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import '../shared/api_client.dart';
import '../shared/language.dart';
import 'customer_api.dart';
import 'saved_state.dart';
import 'ui/customer_app.dart';

/// Customer web, opened from the QR of a table.
Future<void> startCustomer() async {
  usePathUrlStrategy();
  final binding = WidgetsFlutterBinding.ensureInitialized();
  // Without this, screen readers find an empty page with an English button.
  SemanticsBinding.instance.ensureSemantics();
  final store = BrowserStore();
  language.value =
      await readLanguage(store) ??
      languageFor(binding.platformDispatcher.locale.languageCode);
  // For screen readers and for the translator of the browser.
  void tellBrowser() =>
      web.document.documentElement?.setAttribute('lang', language.value.name);
  language.addListener(tellBrowser);
  tellBrowser();
  runApp(
    CustomerApp(
      qrToken: qrTokenFromPath(binding.platformDispatcher.defaultRouteName),
      api: CustomerApi(ApiClient()),
      store: store,
      openLink: _openLink,
    ),
  );
}

/// A link that is clicked is not taken for an unwanted window.
void _openLink(String url) {
  web.HTMLAnchorElement()
    ..href = url
    ..target = '_blank'
    ..rel = 'noopener'
    ..click();
}
