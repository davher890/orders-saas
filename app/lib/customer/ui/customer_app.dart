import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../shared/spanish.dart';
import '../../shared/theme.dart';
import '../customer_api.dart';
import '../customer_controller.dart';
import '../saved_state.dart';
import 'home_page.dart';
import 'widgets.dart';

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
  });

  /// Null when the page was not opened from the QR of a table.
  final String? qrToken;
  final CustomerApi api;
  final KeyValueStore store;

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
      null => const Scaffold(
        body: SafeArea(
          child: MessageScreen(
            icon: Icons.qr_code_scanner,
            title: 'Escanea el QR de tu mesa',
            body:
                'Abre la cámara del móvil y apunta al código QR de la mesa '
                'para ver la carta y pedir.',
          ),
        ),
      ),
      final controller => HomePage(controller: controller),
    },
  );

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Carta',
    debugShowCheckedModeBanner: false,
    theme: buildAppTheme(),
    locale: const Locale('es'),
    supportedLocales: const [Locale('es')],
    localizationsDelegates: spanishDelegates,
    // One route for the whole path. By default `/t/x` opens `/`, `/t` and `/t/x`.
    onGenerateInitialRoutes: (name) => [_route(RouteSettings(name: name))],
    onGenerateRoute: _route,
  );
}
