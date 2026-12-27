import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../shared/spanish.dart';
import '../../shared/theme.dart';
import '../customer_api.dart';
import '../customer_controller.dart';
import '../saved_state.dart';
import 'home_page.dart';
import 'widgets.dart';
import '../../shared/language.dart';

/// The `{qr_token}` of `/t/{qr_token}`, or null for any other path.
String? qrTokenFromPath(String path) =>
    RegExp(r'^/t/([A-Za-z0-9_-]{8,128})/?$')
        .firstMatch(Uri.parse(path).path)
        ?.group(1);

class CustomerApp extends StatefulWidget {
  const CustomerApp({
    super.key,
    required this.qrToken,
    required this.api,
    required this.store,
    required this.openLink,
  });

  /// Null when the page was not opened from the QR of a table.
  final String? qrToken;
  final CustomerApi api;
  final KeyValueStore store;

  /// Opens another page, without leaving this one.
  final ValueChanged<String> openLink;

  @override
  State<CustomerApp> createState() => _CustomerAppState();
}

class _CustomerAppState extends State<CustomerApp> {
  CustomerController? _controller;
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    final qrToken = widget.qrToken;
    if (qrToken == null) return;
    final controller = _controller = CustomerController(
      qrToken: qrToken,
      api: widget.api,
      store: widget.store,
    );
    unawaited(controller.start());
    // On the web, `inactive` is a visible page without focus.
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) => controller.setVisible(
        state == AppLifecycleState.resumed ||
            state == AppLifecycleState.inactive,
      ),
    );
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _controller?.dispose();
    super.dispose();
  }

  Route<void> _route(RouteSettings settings) => MaterialPageRoute(
    settings: settings,
    builder: (context) => switch (_controller) {
      null => Scaffold(
        body: SafeArea(
          child: MessageScreen(
            icon: Icons.qr_code_scanner,
            title: tr(
              'Escanea el QR de tu mesa',
              'Scan the QR code on your table',
            ),
            body: tr(
              'Abre la cámara del móvil y apunta al código QR de la mesa '
                  'para ver la carta y pedir.',
              'Open the camera of your phone and point it at the QR code on the table to see the menu and order.',
            ),
          ),
        ),
      ),
      final controller => HomePage(
        controller: controller,
        openLink: widget.openLink,
      ),
    },
  );

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: language,
    builder: (context, current, _) => _app(current),
  );

  Widget _app(Language current) => MaterialApp(
    title: tr('Carta', 'Menu'),
    debugShowCheckedModeBanner: false,
    theme: buildAppTheme(),
    locale: Locale(current.name),
    supportedLocales: [for (final each in Language.values) Locale(each.name)],
    // Flutter adds the English ones by itself.
    localizationsDelegates: spanishDelegates,
    // One route for the whole path. By default `/t/x` opens `/`, `/t` and `/t/x`.
    onGenerateInitialRoutes: (name) => [_route(RouteSettings(name: name))],
    onGenerateRoute: _route,
  );
}
