import 'package:material_ui/material_ui.dart';

import '../../staff_controller.dart';
import '../manager_controller.dart';
import '../manager_place.dart';
import 'manager_home.dart';
import 'menu_page.dart';
import 'orders_page.dart';
import 'product_form.dart';
import 'staff_page.dart';
import 'stats_page.dart';
import 'tables_page.dart';

/// The page of the panel for the place one is in.
class ManagerView extends StatelessWidget {
  const ManagerView({
    super.key,
    required this.controller,
    required this.manager,
  });

  final StaffController controller;
  final ManagerController manager;

  @override
  Widget build(BuildContext context) {
    final place = manager.place;
    return switch (place.page) {
      ManagerPage.home => ManagerHome(controller: controller, manager: manager),
      ManagerPage.tables => ManagedTablesPage(
        manager: manager,
        merchantName: controller.staff.merchantName,
        device: controller.device,
      ),
      ManagerPage.menu => MenuPage(
        key: ValueKey(place),
        manager: manager,
        device: controller.device,
      ),
      // Its state is what is being typed.
      ManagerPage.product => ProductPage(
        key: ValueKey(place),
        manager: manager,
        device: controller.device,
      ),
      ManagerPage.staff => StaffPage(
        manager: manager,
        device: controller.device,
      ),
      ManagerPage.stats => StatsPage(manager: manager),
      ManagerPage.orders ||
      ManagerPage.history => OrdersPage(key: ValueKey(place), manager: manager),
    };
  }
}
