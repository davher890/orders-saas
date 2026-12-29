import 'package:material_ui/material_ui.dart';

import '../../shared/language.dart';
import '../../shared/widgets.dart';
import '../models.dart';
import '../staff_controller.dart';

/// What to type into the till: the same things together, whoever ordered them.
Future<void> showBillSummary(
  BuildContext context,
  StaffController controller,
  TableDetail table,
) => showDialog<void>(
  context: context,
  builder: (_) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      // They can still order while the waiter is reading it.
      final now = controller.openedTable?.data;
      return _BillSummary(
        table: now?.sessionId == table.sessionId ? now! : table,
      );
    },
  ),
);

class _BillSummary extends StatelessWidget {
  const _BillSummary({required this.table});

  final TableDetail table;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final unserved = table.unserved.fold(0, (sum, item) => sum + item.quantity);
    return AlertDialog(
      scrollable: true,
      title: Text(
        tr(
          '${table.label}: resumen para el TPV',
          '${table.label}: summary for the till',
        ),
      ),
      content: SizedBox(
        width: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (unserved > 0) ...[
              Notice(
                tone: Tone.waiting,
                icon: Icons.hourglass_top,
                title: unserved == 1
                    ? tr(
                        'Incluye 1 artículo sin servir',
                        'Includes 1 unserved item',
                      )
                    : tr(
                        'Incluye $unserved artículos sin servir',
                        'Includes $unserved unserved items',
                      ),
                body: tr(
                  'Si no se va a servir, quítalo antes de cobrar.',
                  'If it is not going to be served, remove it before charging.',
                ),
              ),
              const SizedBox(height: 14),
            ],
            Sheet(
              children: [
                for (final line in table.billLines)
                  MergeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          NameAndPrice(
                            name: '${line.quantity} × ${line.name}',
                            price: table.currency.format(line.totalCents),
                          ),
                          if (line.options.isNotEmpty)
                            Text(
                              line.options.join(', '),
                              style: text.bodyMedium,
                            ),
                          if (line.quantity > 1)
                            Text(
                              tr(
                                '${table.currency.format(line.unitPriceCents)} por unidad',
                                '${table.currency.format(line.unitPriceCents)} each',
                              ),
                              style: text.bodyMedium,
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            NameAndPrice(
              name: tr('Total', 'Total'),
              price: table.currency.format(table.totalCents),
              style: text.headlineSmall,
            ),
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Volver', 'Back')),
        ),
      ],
    );
  }
}
