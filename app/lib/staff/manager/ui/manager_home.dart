import 'package:material_ui/material_ui.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets.dart';
import '../../staff_controller.dart';
import '../../ui/side_menu.dart';
import '../currency_names.dart';
import '../manager_controller.dart';
import '../manager_place.dart';
import 'currency_dialog.dart';
import 'manager_parts.dart';
import 'review_dialog.dart';
import 'tables_page.dart';

/// The start of the panel: what is missing to take orders, and its areas.
class ManagerHome extends StatelessWidget {
  const ManagerHome({
    super.key,
    required this.controller,
    required this.manager,
  });

  final StaffController controller;
  final ManagerController manager;

  @override
  Widget build(BuildContext context) {
    final hasTables = manager.hasTables, hasMenu = manager.hasMenu;
    final known = hasTables != null && hasMenu != null;
    final onShift = controller.staff.onShift ? true : manager.someoneOnShift;
    return ManagerScaffold(
      title: controller.staff.merchantName,
      children: [
        if (known && !(hasTables && hasMenu)) ...[
          _Guide(
            steps: [
              (
                done: hasTables,
                title: 'Crea las mesas',
                body: 'Cada una tiene su QR para imprimir.',
                label: 'Crear mesas',
                run: () async {
                  await createTables(context, manager);
                  if (manager.hasTables ?? false) {
                    manager.go(const ManagerPlace(ManagerPage.tables));
                  }
                },
              ),
              (
                done: hasMenu,
                title: 'Crea la carta',
                body: 'Una sección con al menos un producto.',
                label: 'Ir a la carta',
                run: () => manager.go(const ManagerPlace.menu()),
              ),
              (
                done: onShift ?? false,
                title: 'Empieza el turno',
                body: 'Sin nadie en turno, los clientes no pueden pedir.',
                label: 'Empezar turno',
                run: controller.changingShift
                    ? null
                    : () => controller.setShift(true),
              ),
            ],
          ),
          const SizedBox(height: 24),
        ] else if (known && onShift == false) ...[
          Notice(
            tone: Tone.waiting,
            icon: Icons.schedule,
            title: 'No hay nadie en turno',
            body: 'Los clientes ven la carta, pero no pueden pedir.',
            actions: [
              FilledButton(
                onPressed: controller.changingShift
                    ? null
                    : () => controller.setShift(true),
                child: const Text('Empezar turno'),
              ),
            ],
          ),
          const SizedBox(height: 24),
        ],
        CardGrid(
          cardWidth: 240,
          children: [
            for (final MapEntry(key: page, value: area) in managerAreas.entries)
              _AreaCard(
                icon: area.icon,
                label: area.label,
                detail: _detail(page),
                onTap: () => manager.go(ManagerPlace(page)),
              ),
            // Not before what there is now is known: it would seem that there is none.
            if (manager.venue.data case final venue?) ...[
              _AreaCard(
                icon: Icons.star_outline,
                label: 'Reseñas en Google',
                detail: venue.reviewUrl == null
                    ? 'Pídelas al cerrar cada mesa'
                    : 'Se piden al cerrar cada mesa',
                onTap: () => editReviewLink(context, manager),
              ),
              _AreaCard(
                icon: Icons.payments_outlined,
                label: 'Divisa',
                detail: currencyName(venue.currency),
                onTap: () => editCurrency(context, manager, venue.currency),
              ),
            ],
          ],
        ),
      ],
    );
  }

  static String _count(int count, String one, String many) =>
      count == 1 ? '1 $one' : '$count $many';

  /// What there is, or what it is for while that is not known.
  String _detail(ManagerPage page) {
    switch (page) {
      case ManagerPage.tables:
        final tables = manager.tables.data;
        if (tables == null) return 'Crear mesas e imprimir su QR';
        return _count(
          tables.where((table) => table.isActive).length,
          'mesa activa',
          'mesas activas',
        );
      case ManagerPage.menu:
        final menu = manager.menu.data;
        if (menu == null) return 'Secciones, productos y agotados';
        return '${_count(menu.active.length, 'sección', 'secciones')} y '
            '${_count(menu.visibleProducts, 'producto', 'productos')}';
      case ManagerPage.staff:
        final staff = manager.staff.data;
        if (staff == null) return 'Invitar y cambiar puestos';
        final active = staff.where((person) => person.isActive);
        return '${_count(active.length, 'persona', 'personas')}, '
            '${active.where((p) => p.onShiftSince != null).length} en turno';
      case ManagerPage.stats:
        return 'Cómo va el día, en todos tus locales';
      default:
        return 'En curso e historial';
    }
  }
}

typedef _Step = ({
  bool done,
  String title,
  String body,
  String label,
  VoidCallback? run,
});

/// The first steps of a new venue. It goes away once there are tables and a menu.
class _Guide extends StatelessWidget {
  const _Guide({required this.steps});

  final List<_Step> steps;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final next = steps.indexWhere((step) => !step.done);
    return ManagerCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Heading('Para empezar a recibir pedidos'),
          for (final (index, step) in steps.indexed) ...[
            const Divider(height: 29),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  step.done ? Icons.check_circle : Icons.circle_outlined,
                  color: step.done ? AppColors.success : AppColors.outline,
                  semanticLabel: step.done ? 'Hecho' : 'Pendiente',
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 16,
                    runSpacing: 10,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(step.title, style: text.titleMedium),
                          Text(step.body, style: text.bodyMedium),
                        ],
                      ),
                      if (!step.done)
                        index == next
                            ? FilledButton(
                                onPressed: step.run,
                                child: Text(step.label),
                              )
                            : OutlinedButton(
                                onPressed: step.run,
                                child: Text(step.label),
                              ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _AreaCard extends StatelessWidget {
  const _AreaCard({
    required this.icon,
    required this.label,
    required this.detail,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return FocusRing(
      child: MergeSemantics(
        child: Semantics(
          button: true,
          child: ManagerCard(
            padding: EdgeInsets.zero,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    ExcludeSemantics(child: Icon(icon, size: 30)),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(label, style: text.titleMedium),
                          Text(detail, style: text.bodySmall),
                        ],
                      ),
                    ),
                    const ExcludeSemantics(child: Icon(Icons.chevron_right)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
