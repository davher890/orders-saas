import 'package:material_ui/material_ui.dart';

import '../../shared/language.dart';
import '../../shared/theme.dart';
import '../../shared/widgets.dart';
import '../manager/manager_place.dart';
import '../staff_controller.dart';

const staffTabs = {
  StaffView.tasks: (
    label: LocalText('Avisos', 'Alerts'),
    icon: Icons.notifications_none,
    selected: Icons.notifications,
  ),
  StaffView.tables: (
    label: LocalText('Mesas', 'Tables'),
    icon: Icons.table_bar_outlined,
    selected: Icons.table_bar,
  ),
  StaffView.kitchen: (
    label: LocalText('Cocina', 'Kitchen'),
    icon: Icons.soup_kitchen_outlined,
    selected: Icons.soup_kitchen,
  ),
  StaffView.bar: (
    label: LocalText('Barra', 'Bar'),
    icon: Icons.local_bar_outlined,
    selected: Icons.local_bar,
  ),
  StaffView.manage: (
    label: LocalText('Gestión', 'Manage'),
    icon: Icons.storefront_outlined,
    selected: Icons.storefront,
  ),
};

/// The areas of the panel.
const managerAreas = {
  ManagerPage.tables: (
    label: LocalText('Mesas y QR', 'Tables and QR codes'),
    icon: Icons.qr_code_2,
  ),
  ManagerPage.menu: (
    label: LocalText('Carta', 'Menu'),
    icon: Icons.menu_book_outlined,
  ),
  ManagerPage.staff: (
    label: LocalText('Personal', 'Staff'),
    icon: Icons.group_outlined,
  ),
  ManagerPage.orders: (
    label: LocalText('Pedidos', 'Orders'),
    icon: Icons.receipt_long_outlined,
  ),
  ManagerPage.stats: (
    label: LocalText('Estadísticas', 'Statistics'),
    icon: Icons.bar_chart,
  ),
};

/// The icon of a view, with how many tasks nobody has accepted.
class StaffViewIcon extends StatelessWidget {
  const StaffViewIcon(
    this.view, {
    super.key,
    required this.openTasks,
    this.selected = false,
  });

  final StaffView view;
  final int openTasks;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final tab = staffTabs[view]!;
    final icon = Icon(selected ? tab.selected : tab.icon);
    if (view != StaffView.tasks || openTasks == 0) return icon;
    return Badge(
      backgroundColor: selected ? AppColors.gold : AppColors.accent,
      textColor: selected ? AppColors.ink : AppColors.paper,
      // Beside the icon, not on top of it.
      offset: const Offset(13, -5),
      label: Text(
        '$openTasks',
        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
        semanticsLabel: tr('$openTasks por aceptar', '$openTasks to accept'),
      ),
      child: icon,
    );
  }
}

/// On a computer, a manager has everything at hand: the service and the panel.
class SideMenu extends StatelessWidget {
  const SideMenu({
    super.key,
    required this.controller,
    required this.onShow,
    required this.onGo,
  });

  static const _width = 232.0;

  /// Whether it leaves enough room for the page.
  static bool fits(BuildContext context) =>
      MediaQuery.sizeOf(context).width >=
      1000 * MediaQuery.textScalerOf(context).scale(1);

  final StaffController controller;
  final ValueChanged<StaffView> onShow;
  final ValueChanged<ManagerPlace> onGo;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final place = controller.view == StaffView.manage
        ? controller.manager!.place
        : null;
    final area = switch (place?.page) {
      ManagerPage.product => ManagerPage.menu,
      ManagerPage.history => ManagerPage.orders,
      final page => page,
    };
    Widget group(String label) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 20, 12, 6),
      child: Heading(
        label,
        style: text.labelMedium?.copyWith(color: AppColors.inkSoft),
      ),
    );
    return ColoredBox(
      color: AppColors.paper,
      child: SizedBox(
        width: _width * MediaQuery.textScalerOf(context).scale(1),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Text(
                  controller.staff.merchantName,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleLarge,
                ),
              ),
              group(tr('Servicio', 'Service')),
              for (final view in controller.views)
                if (view != StaffView.manage)
                  _Item(
                    icon: StaffViewIcon(
                      view,
                      openTasks: controller.openTasks,
                      selected: controller.view == view,
                    ),
                    label: staffTabs[view]!.label.shown,
                    selected: controller.view == view,
                    onTap: () => onShow(view),
                  ),
              group(tr('Gestión', 'Manage')),
              _Item(
                icon: const Icon(Icons.storefront_outlined),
                label: tr('Resumen', 'Overview'),
                selected: area == ManagerPage.home,
                onTap: () => onGo(ManagerPlace.home),
              ),
              for (final MapEntry(key: page, value: tab)
                  in managerAreas.entries)
                _Item(
                  icon: Icon(tab.icon),
                  label: tab.label.shown,
                  selected: area == page,
                  onTap: () => onGo(ManagerPlace(page)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Widget icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.paper : AppColors.ink;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: FocusRing(
        child: MergeSemantics(
          child: Semantics(
            button: true,
            selected: selected,
            child: Material(
              color: selected ? AppColors.ink : AppColors.paper,
              borderRadius: BorderRadius.circular(AppSizes.radius),
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(AppSizes.radius),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: IconTheme.merge(
                      data: IconThemeData(color: color),
                      child: Row(
                        children: [
                          icon,
                          const SizedBox(width: 20),
                          Expanded(
                            child: Text(
                              label,
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(color: color),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
