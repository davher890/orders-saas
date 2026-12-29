import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/api_client.dart';
import '../../shared/key_value_store.dart';
import '../../shared/language.dart';
import '../../shared/side.dart';
import '../../shared/spanish.dart';
import '../../shared/theme.dart';
import '../../shared/widgets.dart';
import '../chosen_language.dart';
import '../device.dart';
import '../entry.dart';
import '../staff_controller.dart';
import '../staff_session.dart';
import 'access_page.dart';
import 'home_page.dart';
import 'invitation_page.dart';
import 'merchants_page.dart';
import 'sign_in_page.dart';
import 'sign_up_page.dart';
import 'staff_localizations.dart';

bool isSecureUrl(String url) => Uri.tryParse(url)?.scheme == 'https';

class StaffApp extends StatefulWidget {
  const StaffApp({
    super.key,
    required this.client,
    required this.session,
    required this.store,
    required this.device,
    required this.preferences,
    this.now,
  });

  final ApiClient client;
  final StaffSession session;

  /// Where [session] is kept.
  final KeyValueStore store;
  final Device device;
  final KeyValueStore preferences;
  final DateTime Function()? now;

  @override
  State<StaffApp> createState() => _StaffAppState();
}

class _StaffAppState extends State<StaffApp> {
  late final AppLifecycleListener _lifecycle;
  late final _entry = Entry(
    client: widget.client,
    session: widget.session,
    store: widget.store,
    device: widget.device,
    preferences: widget.preferences,
    now: widget.now,
  );
  late final _addresses = _Addresses();
  late final _router = _Router(_entry);

  @override
  void initState() {
    super.initState();
    // On the web, `inactive` is a visible page without focus. On a phone, it is
    // the moment before `hidden`, or a call on top.
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) => _entry.setVisible(
        state == AppLifecycleState.resumed ||
            state == AppLifecycleState.inactive,
      ),
    );
    widget.device.pageLanguage = language.value;
    language.addListener(_onLanguage);
    unawaited(_entry.start());
  }

  void _onLanguage() {
    widget.device.pageLanguage = language.value;
    unawaited(writeStaffLanguage(widget.preferences, language.value));
    // Everything is built again where it is, dialogs too: with a new key, what is being
    // typed would be lost.
    void buildAgain(Element element) {
      element.markNeedsBuild();
      element.visitChildren(buildAgain);
    }

    buildAgain(context as Element);
  }

  @override
  void dispose() {
    language.removeListener(_onLanguage);
    _lifecycle.dispose();
    _router.dispose();
    _entry.dispose();
    _addresses.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: _title,
    debugShowCheckedModeBanner: false,
    theme: buildAppTheme(),
    locale: Locale(language.value.name),
    supportedLocales: _locales,
    localizationsDelegates: staffDelegates,
    routeInformationProvider: _addresses,
    routeInformationParser: const _AddressParser(),
    routerDelegate: _router,
    backButtonDispatcher: RootBackButtonDispatcher(),
  );
}

const _title = 'Pedidos';

final _locales = [for (final one in Language.values) Locale(one.name)];

/// Tells the browser where the app is.
class _Addresses extends PlatformRouteInformationProvider {
  _Addresses()
    : super(
        initialRouteInformation: RouteInformation(
          uri: Uri.parse(
            WidgetsBinding.instance.platformDispatcher.defaultRouteName,
          ),
        ),
      );

  @override
  void routerReportsNewRouteInformation(
    RouteInformation routeInformation, {
    RouteInformationReportingType type = RouteInformationReportingType.none,
  }) {
    final from = value.uri, to = routeInformation.uri;
    // The app says where it is every time something changes.
    if (from == to) return;
    super.routerReportsNewRouteInformation(
      routeInformation,
      type: _replaces(from, to) ? RouteInformationReportingType.neglect : type,
    );
  }

  /// "Back" must not return to a sign-in form, to the choice of a venue or to a
  /// form that has been sent. An invitation must not stay in the history, and
  /// neither must `/`, which always leads to [staffEntrance].
  static bool _replaces(Uri from, Uri to) =>
      from.pathSegments.isEmpty ||
      _part(from) != _part(to) ||
      const {'invite', 'enter'}.contains(_part(from)) ||
      from.pathSegments.lastOrNull == 'new';

  static String _part(Uri uri) => switch (uri.pathSegments.firstOrNull) {
    _ when isStaffEntrance(uri.path) => 'sign-in',
    null || '' || 'sign-up' => 'sign-in',
    final part && ('invite' || 'enter' || 'merchants') => part,
    _ => 'inside',
  };
}

class _AddressParser extends RouteInformationParser<Uri> {
  const _AddressParser();

  @override
  Future<Uri> parseRouteInformation(RouteInformation routeInformation) =>
      SynchronousFuture(routeInformation.uri);

  @override
  RouteInformation restoreRouteInformation(Uri configuration) =>
      RouteInformation(uri: configuration);
}

/// Shows the step of [Entry]. There is a single page: dialogs go on top.
class _Router extends RouterDelegate<Uri>
    with ChangeNotifier, PopNavigatorRouterDelegateMixin<Uri> {
  _Router(this._entry) {
    _entry.addListener(_follow);
  }

  final Entry _entry;
  EntryStep? _step;
  StaffController? _controller;

  @override
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey();

  @override
  Uri get currentConfiguration => _entry.address;

  void _follow() {
    // A dialog of the previous person, or venue, must not stay on top.
    if (_entry.controller != _controller || _entry.step != _step) {
      _closeDialogs();
    }
    _controller = _entry.controller;
    _step = _entry.step;
    notifyListeners();
  }

  void _closeDialogs() =>
      navigatorKey.currentState?.popUntil((route) => route.isFirst);

  @override
  Future<void> setInitialRoutePath(Uri configuration) {
    _entry.open(configuration);
    return SynchronousFuture(null);
  }

  @override
  Future<void> setNewRoutePath(Uri configuration) {
    unawaited(_goTo(configuration));
    return SynchronousFuture(null);
  }

  Future<void> _goTo(Uri uri) async {
    _closeDialogs();
    final manager = _entry.controller?.manager;
    if (manager != null) {
      // Until it is decided, the address is still the one of the form.
      notifyListeners();
      if (!await manager.mayLeave()) return;
    }
    _entry.open(uri);
  }

  @override
  void dispose() {
    _entry.removeListener(_follow);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Navigator(
    key: navigatorKey,
    pages: [MaterialPage(child: _Page(_entry))],
    onDidRemovePage: (_) {},
  );
}

class _Page extends StatelessWidget {
  const _Page(this.entry);

  final Entry entry;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: entry,
    builder: (context, _) => switch (entry.step) {
      EntryStep.inside => HomePage(
        key: ObjectKey(entry.controller),
        controller: entry.controller!,
        entry: entry,
      ),
      EntryStep.opening => Scaffold(
        body: MessageScreen(
          icon: Icons.hourglass_top,
          busy: true,
          title: tr('Abriendo…', 'Opening…'),
          body: tr('Un momento.', 'One moment.'),
        ),
      ),
      EntryStep.signIn => SignInPage(entry: entry),
      EntryStep.signUp => SignUpPage(entry: entry),
      EntryStep.name => NamePage(entry: entry),
      EntryStep.invitation => InvitationPage(
        key: ValueKey(entry.invitation),
        entry: entry,
      ),
      EntryStep.access => AccessPage(key: ValueKey(entry.code), entry: entry),
      EntryStep.merchants => MerchantsPage(entry: entry),
      EntryStep.newMerchant => NewMerchantPage(entry: entry),
      EntryStep.entering => EnteringPage(entry: entry),
    },
  );
}

/// A release build for phones without a secure API address. It never sends a
/// password in the clear.
class MisconfiguredApp extends StatelessWidget {
  const MisconfiguredApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: _title,
    debugShowCheckedModeBanner: false,
    theme: buildAppTheme(),
    locale: Locale(language.value.name),
    supportedLocales: _locales,
    localizationsDelegates: spanishDelegates,
    home: Scaffold(
      body: SafeArea(
        child: MessageScreen(
          icon: Icons.lock_open,
          title: tr(
            'Esta versión no se puede usar',
            'This version cannot be used',
          ),
          body: tr(
            'No tiene configurada una dirección segura del servidor. Pide '
                'otra versión a quien te la ha dado.',
            'It has no secure server address set up. Ask whoever gave it to you for another version.',
          ),
        ),
      ),
    ),
  );
}
