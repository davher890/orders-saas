import 'package:material_ui/material_ui.dart';

import '../../shared/format.dart';
import '../../shared/item_status.dart';
import '../../shared/language.dart';
import '../../shared/theme.dart';
import '../../shared/widgets.dart';
import '../models.dart';
import '../staff_controller.dart';
import 'parts.dart';

/// All the tables, in the order of the venue, with their state at a glance.
class TablesTab extends StatelessWidget {
  const TablesTab({super.key, required this.controller});

  final StaffController controller;

  static const _cardWidth = 300.0;
  static const _gap = 12.0;

  @override
  Widget build(BuildContext context) {
    final list = controller.tables.data;
    if (list == null) {
      return FeedPlaceholder(
        feed: controller.tables,
        what: tr('las mesas', 'the tables'),
      );
    }
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = (constraints.maxWidth / (_cardWidth * scale))
            .floor()
            .clamp(1, 5);
        final width =
            (constraints.maxWidth - _gap * (columns + 1)) / columns - 0.01;
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(_gap, 16, _gap, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Heading.page(tr('Mesas', 'Tables')),
              const SizedBox(height: 12),
              if (list.tables.isEmpty)
                Text(
                  tr(
                    'Este local todavía no tiene mesas.',
                    'This venue has no tables yet.',
                  ),
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              Wrap(
                spacing: _gap,
                runSpacing: _gap,
                children: [
                  for (final table in list.tables)
                    SizedBox(
                      key: ValueKey(table.id),
                      width: width,
                      child: switch (table.session) {
                        null => _FreeTable(table.label),
                        final session => _BusyTable(
                          label: table.label,
                          session: session,
                          currency: list.currency,
                          controller: controller,
                        ),
                      },
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _FreeTable extends StatelessWidget {
  const _FreeTable(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppSizes.radius),
        border: Border.all(color: AppColors.line, width: 2),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(color: AppColors.inkSoft),
          ),
          Tag(
            icon: Icons.circle_outlined,
            label: tr('Libre', 'Free'),
            color: AppColors.inkSoft,
          ),
        ],
      ),
    ),
  );
}

class _BusyTable extends StatelessWidget {
  const _BusyTable({
    required this.label,
    required this.session,
    required this.currency,
    required this.controller,
  });

  final String label;
  final TableSession session;
  final Currency currency;
  final StaffController controller;

  /// `1 pendiente · 2 listos`
  String get _counts {
    String many(ItemStatus status, String one, String more) =>
        switch (session.counts[status]!) {
          0 => '',
          1 => '1 $one',
          final count => '$count $more',
        };
    return [
      many(
        ItemStatus.pending,
        tr('pendiente', 'pending'),
        tr('pendientes', 'pending'),
      ),
      many(
        ItemStatus.preparing,
        tr('preparándose', 'being prepared'),
        tr('preparándose', 'being prepared'),
      ),
      many(ItemStatus.ready, tr('listo', 'ready'), tr('listos', 'ready')),
      many(
        ItemStatus.served,
        tr('servido', 'served'),
        tr('servidos', 'served'),
      ),
    ].where((part) => part.isNotEmpty).join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final pending = session.isPending;
    final counts = _counts;
    return FocusRing(
      child: MergeSemantics(
        child: Semantics(
          button: true,
          child: Material(
            color: pending ? AppColors.waitingSoft : AppColors.paper,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppSizes.radius),
              side: BorderSide(
                color: pending ? AppColors.waitingBright : AppColors.ink,
                width: 2,
              ),
            ),
            child: InkWell(
              onTap: () => controller.openTable(session.id),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        children: [
                          Text(label, style: text.headlineSmall),
                          pending
                              ? Tag(
                                  icon: Icons.hourglass_top,
                                  label: tr('Por confirmar', 'To be confirmed'),
                                  color: AppColors.waiting,
                                )
                              : session.billRequested
                              ? Tag(
                                  icon: Icons.receipt_long_outlined,
                                  label: tr('Cuenta pedida', 'Bill requested'),
                                  color: AppColors.info,
                                )
                              : Tag(
                                  icon: Icons.groups_outlined,
                                  label: tr('Abierta', 'Open'),
                                  color: AppColors.ink,
                                ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (counts.isNotEmpty) Text(counts, style: text.bodyLarge),
                    const SizedBox(height: 2),
                    NameAndPrice(
                      name: tr('Total', 'Total'),
                      price: currency.format(session.totalCents),
                    ),
                    if (session.lastOrderAt case final lastOrderAt?)
                      Text(
                        tr(
                          'Último pedido: '
                              '${ageText(controller.tables.ageOf(lastOrderAt))}',
                          'Last order: ${ageText(controller.tables.ageOf(lastOrderAt))}',
                        ),
                        style: text.bodyMedium,
                      ),
                    if (session.waitingTasks > 0)
                      Tag(
                        icon: Icons.notifications_none,
                        label: session.waitingTasks == 1
                            ? tr('1 aviso sin terminar', '1 unfinished alert')
                            : tr(
                                '${session.waitingTasks} avisos sin terminar',
                                '${session.waitingTasks} unfinished alerts',
                              ),
                        color: AppColors.info,
                      ),
                    if (session.hasNewPhoneOrder)
                      Tag(
                        icon: Icons.smartphone,
                        label: tr(
                          'Pedido de un móvil nuevo',
                          'Order from a new phone',
                        ),
                        color: AppColors.info,
                      ),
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
