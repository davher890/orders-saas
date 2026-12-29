import 'package:material_ui/material_ui.dart';

import '../../../shared/language.dart';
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
                title: tr('Crea las mesas', 'Create the tables'),
                body: tr(
                  'Cada una tiene su QR para imprimir.',
                  'Each one has its own QR code to print.',
                ),
                label: tr('Crear mesas', 'Create tables'),
                run: () async {
                  await createTables(context, manager);
                  if (manager.hasTables ?? false) {
                    manager.go(const ManagerPlace(ManagerPage.tables));
                  }
                },
              ),
              (
                done: hasMenu,
                title: tr('Crea la carta', 'Create the menu'),
                body: tr(
                  'Una sección con al menos un producto.',
                  'A section with at least one product.',
                ),
                label: tr('Ir a la carta', 'Go to the menu'),
                run: () => manager.go(const ManagerPlace.menu()),
              ),
              (
                done: onShift ?? false,
                title: tr('Empieza el turno', 'Start your shift'),
                body: tr(
                  'Sin nadie en turno, los clientes no pueden pedir.',
                  'With nobody on shift, customers cannot order.',
                ),
                label: tr('Empezar turno', 'Start shift'),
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
            title: tr('No hay nadie en turno', 'Nobody is on shift'),
            body: tr(
              'Los clientes ven la carta, pero no pueden pedir.',
              'Customers can see the menu, but cannot order.',
            ),
            actions: [
              FilledButton(
                onPressed: controller.changingShift
                    ? null
                    : () => controller.setShift(true),
                child: Text(tr('Empezar turno', 'Start shift')),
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
                label: area.label.shown,
                detail: _detail(page),
                onTap: () => manager.go(ManagerPlace(page)),
              ),
            // Not before what there is now is known: it would seem that there is none.
            if (manager.venue.data case final venue?) ...[
              _AreaCard(
                icon: Icons.star_outline,
                label: tr('Reseñas en Google', 'Google reviews'),
                detail: venue.reviewUrl == null
                    ? tr(
                        'Pídelas al cerrar cada mesa',
                        'Ask for them when a table is closed',
                      )
                    : tr(
                        'Se piden al cerrar cada mesa',
                        'Asked for when a table is closed',
                      ),
                onTap: () => editReviewLink(context, manager),
              ),
              _AreaCard(
                icon: Icons.payments_outlined,
                label: tr('Divisa', 'Currency'),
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
        if (tables == null) {
          return tr(
            'Crear mesas e imprimir su QR',
            'Create tables and print their QR codes',
          );
        }
        return _count(
          tables.where((table) => table.isActive).length,
          tr('mesa activa', 'active table'),
          tr('mesas activas', 'active tables'),
        );
      case ManagerPage.menu:
        final menu = manager.menu.data;
        if (menu == null) {
          return tr(
            'Secciones, productos y agotados',
            'Sections, products and what is sold out',
          );
        }
        return tr(
          '${_count(menu.active.length, 'sección', 'secciones')} y '
              '${_count(menu.visibleProducts, 'producto', 'productos')}',
          '${_count(menu.active.length, 'section', 'sections')} and ${_count(menu.visibleProducts, 'product', 'products')}',
        );
      case ManagerPage.staff:
        final staff = manager.staff.data;
        if (staff == null) {
          return tr(
            'Invitar y cambiar puestos',
            'Invite people and change roles',
          );
        }
        final active = staff.where((person) => person.isActive);
        return tr(
          '${_count(active.length, 'persona', 'personas')}, '
              '${active.where((p) => p.onShiftSince != null).length} en turno',
          '${_count(active.length, 'person', 'people')}, ${active.where((p) => p.onShiftSince != null).length} on shift',
        );
      case ManagerPage.stats:
        return tr(
          'Cómo va el día, en todos tus locales',
          'How the day is going, at all your venues',
        );
      default:
        return tr('En curso e historial', 'In progress and history');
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
          Heading(
            tr('Para empezar a recibir pedidos', 'To start taking orders'),
          ),
          for (final (index, step) in steps.indexed) ...[
            const Divider(height: 29),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  step.done ? Icons.check_circle : Icons.circle_outlined,
                  color: step.done ? AppColors.success : AppColors.outline,
                  semanticLabel: step.done
                      ? tr('Hecho', 'Done')
                      : tr('Pendiente', 'To do'),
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
