import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../shared/api_client.dart';
import '../../shared/key_value_store.dart';
import '../../shared/spanish.dart';
import '../../shared/theme.dart';
import '../../shared/widgets.dart';
import '../device.dart';
import '../staff_api.dart';
import '../staff_controller.dart';
import '../staff_session.dart';
import 'home_page.dart';
import 'sign_in_page.dart';

bool isSecureUrl(String url) => Uri.tryParse(url)?.scheme == 'https';

class StaffApp extends StatefulWidget {
  const StaffApp({
    super.key,
    required this.client,
    required this.session,
    required this.device,
    required this.preferences,
    this.now,
  });

  final ApiClient client;
  final StaffSession session;
  final Device device;
  final KeyValueStore preferences;
  final DateTime Function()? now;

  @override
  State<StaffApp> createState() => _StaffAppState();
}

class _StaffAppState extends State<StaffApp> {
  final _navigator = GlobalKey<NavigatorState>();
  late final AppLifecycleListener _lifecycle;
  StaffController? _controller;
  bool _visible = true;

  StaffSession get _session => widget.session;

  @override
  void initState() {
    super.initState();
    // On the web, `inactive` is a visible page without focus. On a phone, it is
    // the moment before `hidden`, or a call on top.
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _visible =
            state == AppLifecycleState.resumed ||
            state == AppLifecycleState.inactive;
        _controller?.setVisible(_visible);
      },
    );
    _session.addListener(_followSession);
    unawaited(_session.restore());
  }

  @override
  void dispose() {
    _session.removeListener(_followSession);
    _lifecycle.dispose();
    _controller?.dispose();
    super.dispose();
  }

  /// One controller per person and role.
  void _followSession() {
    final staff = _session.staff;
    final current = _controller;
    if (staff?.id != current?.staffId || staff?.role != current?.role) {
      current?.dispose();
      _controller = staff == null
          ? null
          : (StaffController(
                session: _session,
                api: StaffApi(widget.client, _session),
                device: widget.device,
                preferences: widget.preferences,
                now: widget.now,
              )
              ..setVisible(_visible)
              ..start());
      // A dialog of the previous person must not stay on top.
      _navigator.currentState?.popUntil((route) => route.isFirst);
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => _App(
    navigatorKey: _navigator,
    home: switch (_controller) {
      final controller? => HomePage(
        key: ObjectKey(controller),
        controller: controller,
      ),
      null when !_session.restored => const Scaffold(
        body: MessageScreen(
          icon: Icons.hourglass_top,
          busy: true,
          title: 'Abriendo…',
          body: 'Un momento.',
        ),
      ),
      null => SignInPage(session: _session),
    },
  );
}

class _App extends StatelessWidget {
  const _App({required this.home, this.navigatorKey});

  final Widget home;
  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: navigatorKey,
    title: 'Pedidos',
    debugShowCheckedModeBanner: false,
    theme: buildAppTheme(),
    locale: const Locale('es'),
    supportedLocales: const [Locale('es')],
    localizationsDelegates: spanishDelegates,
    home: home,
  );
}

/// A release build for phones without a secure API address. It never sends a
/// password in the clear.
class MisconfiguredApp extends StatelessWidget {
  const MisconfiguredApp({super.key});

  @override
  Widget build(BuildContext context) => const _App(
    home: Scaffold(
      body: SafeArea(
        child: MessageScreen(
          icon: Icons.lock_open,
          title: 'Esta versión no se puede usar',
          body:
              'No tiene configurada una dirección segura del servidor. Pide '
              'otra versión a quien te la ha dado.',
        ),
      ),
    ),
  );
}
