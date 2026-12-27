import 'package:material_ui/material_ui.dart';

import '../../shared/theme.dart';
import '../customer_controller.dart';
import '../format.dart';
import '../session_view.dart';
import 'cart_tab.dart';
import 'menu_tab.dart';
import 'order_status.dart';
import 'table_tab.dart';
import 'widgets.dart';
import '../../shared/language.dart';

/// Menu, cart and table, with the state of the last order always in sight.
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.controller, required this.openLink});

  final CustomerController controller;
  final ValueChanged<String> openLink;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const _menuTab = 0;
  static const _cartTab = 1;
  static const _tableTab = 2;

  int _tab = _menuTab;
  SendPhase _lastPhase = SendPhase.idle;

  /// The table as it was when the last order was received.
  SessionView? _viewWhenReceived;

  CustomerController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_followOrder);
  }

  @override
  void dispose() {
    _controller.removeListener(_followOrder);
    super.dispose();
  }

  /// Once the order is in, the cart is empty: show where the order is now.
  void _followOrder() {
    final phase = _controller.phase;
    if (phase != _lastPhase) {
      _lastPhase = phase;
      _viewWhenReceived = null;
      if (phase == SendPhase.received && _tab == _cartTab) _open(_tableTab);
    }
    if (phase != SendPhase.received) return;
    _viewWhenReceived ??= _controller.view;
    if (_tab == _tableTab) _dropOldNews();
  }

  /// "Received" is old news once the table shows that the order has moved on.
  void _dropOldNews() {
    final before = _viewWhenReceived;
    final now = _controller.view;
    if (_controller.phase != SendPhase.received || before == null) return;
    if (now == null || identical(before, now)) return;
    final statuses = {for (final item in now.items) item.id: item.status};
    if (before.status != now.status ||
        before.items.any((item) => statuses[item.id] != item.status)) {
      _controller.dismissOutcome();
    }
  }

  void _open(int tab) {
    // "The cart is full" would cover the button that sends the order.
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    final leavingTable = _tab == _tableTab && tab != _tableTab;
    setState(() => _tab = tab);
    if (tab == _tableTab) _dropOldNews();
    // Already seen with the rest of the table. While nobody has confirmed it, it
    // stays, because it says that nothing is being prepared.
    if (leavingTable &&
        _controller.phase == SendPhase.received &&
        !(_controller.view?.isPending ?? true)) {
      _controller.dismissOutcome();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    // The language changes every text, and this page stays when it does.
    listenable: Listenable.merge([_controller, language]),
    builder: (context, _) {
      final menu = _controller.menu;
      final cartBar = _tab == _menuTab && MenuTab.showsCartBar(_controller);
      return Title(
        title: menu == null
            ? tr('Carta', 'Menu')
            : '${menu.merchantName} · ${_controller.tableLabel}',
        color: AppColors.ink,
        // The back button of the phone returns to the menu before leaving.
        child: PopScope(
          canPop: _tab == _menuTab,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _open(_menuTab);
          },
          child: Scaffold(
            body: SafeArea(
              child: Column(
                children: [
                  Expanded(child: menu == null ? _withoutMenu() : _tabs()),
                  OrderStatus(
                    controller: _controller,
                    maxHeightFactor: cartBar ? 0.35 : 0.5,
                    onOpenCart: menu == null || _tab == _cartTab || cartBar
                        ? null
                        : () => _open(_cartTab),
                    onOpenTable: menu == null || _tab == _tableTab
                        ? null
                        : () => _open(_tableTab),
                  ),
                ],
              ),
            ),
            bottomNavigationBar: menu == null ? null : _navigation(),
          ),
        ),
      );
    },
  );

  Widget _withoutMenu() => switch (_controller.menuProblem) {
    MenuProblem.tableNotFound => MessageScreen(
      icon: Icons.qr_code_scanner,
      title: tr('Este QR ya no es válido', 'This QR code is no longer valid'),
      body: tr(
        'Escanea de nuevo el código de tu mesa. Si vuelve a pasar, avisa a '
            'un camarero.',
        'Scan the code on your table again. If it still fails, tell a waiter.',
      ),
    ),
    MenuProblem.offline => MessageScreen(
      icon: Icons.wifi_off,
      title: tr('No podemos cargar la carta', 'We cannot load the menu'),
      body: tr(
        'Parece que no hay buena conexión. Lo seguimos intentando; si tarda, '
            'pide la carta a un camarero.',
        'The connection seems poor. We are still trying; if it takes long, ask a waiter for the menu.',
      ),
      action: FilledButton(
        onPressed: _controller.loadingMenu ? null : _controller.loadMenu,
        child: Text(
          _controller.loadingMenu
              ? tr('Reintentando…', 'Trying again…')
              : tr('Reintentar ahora', 'Try again now'),
        ),
      ),
    ),
    null => MessageScreen(
      icon: Icons.restaurant_menu,
      busy: true,
      title: tr('Cargando la carta…', 'Loading the menu…'),
      body: tr(
        'Con poca cobertura puede tardar unos segundos.',
        'With a weak signal it may take a few seconds.',
      ),
    ),
  };

  Widget _tabs() => IndexedStack(
    index: _tab,
    sizing: StackFit.expand,
    children: [
      MenuTab(controller: _controller, onOpenCart: () => _open(_cartTab)),
      CartTab(controller: _controller, onOpenMenu: () => _open(_menuTab)),
      TableTab(
        controller: _controller,
        onOpenCart: () => _open(_cartTab),
        openLink: widget.openLink,
      ),
    ],
  );

  Widget _navigation() {
    final units = _controller.cartUnits;
    Widget cartIcon(IconData icon, {bool selected = false}) => Badge(
      isLabelVisible: units > 0,
      backgroundColor: selected ? AppColors.accentSoft : AppColors.accent,
      textColor: selected ? AppColors.ink : AppColors.paper,
      // Beside the icon, not on top of it.
      offset: const Offset(13, -5),
      label: Text(
        '$units',
        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
        semanticsLabel: unitsText(units),
      ),
      child: Icon(icon),
    );
    return NavigationBar(
      selectedIndex: _tab,
      onDestinationSelected: _open,
      destinations: [
        FocusRing(
          child: NavigationDestination(
            icon: Icon(Icons.restaurant_menu),
            label: tr('Carta', 'Menu'),
          ),
        ),
        FocusRing(
          child: NavigationDestination(
            icon: cartIcon(Icons.shopping_basket_outlined),
            selectedIcon: cartIcon(Icons.shopping_basket, selected: true),
            label: tr('Cuenta', 'Basket'),
          ),
        ),
        FocusRing(
          child: NavigationDestination(
            icon: Icon(Icons.table_bar_outlined),
            selectedIcon: Icon(Icons.table_bar),
            label: tr('Mesa', 'Table'),
          ),
        ),
      ],
    );
  }
}
