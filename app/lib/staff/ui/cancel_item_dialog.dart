import 'package:material_ui/material_ui.dart';

import '../../shared/item_status.dart';
import '../../shared/language.dart';
import '../../shared/theme.dart';
import '../../shared/widgets.dart';
import '../models.dart';

/// Returns how many units of [item] to cancel, or null to leave it as it is.
Future<int?> askCancelItem(
  BuildContext context,
  TableItem item, {
  required bool unconfirmed,
}) => showDialog<int>(
  context: context,
  builder: (_) => _CancelItemDialog(item: item, unconfirmed: unconfirmed),
);

class _CancelItemDialog extends StatefulWidget {
  const _CancelItemDialog({required this.item, required this.unconfirmed});

  /// As it was when asked: what changes meanwhile is for the API to say.
  final TableItem item;

  /// Kitchen and bar do not see it yet.
  final bool unconfirmed;

  @override
  State<_CancelItemDialog> createState() => _CancelItemDialogState();
}

class _CancelItemDialogState extends State<_CancelItemDialog> {
  int _units = 1;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final several = item.quantity > 1;
    final station = item.station.label.toLowerCase();
    return AlertDialog(
      scrollable: true,
      actionsOverflowButtonSpacing: 8,
      title: Text(tr('¿Quitar ${item.name}?', 'Remove ${item.name}?')),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                'No se cobrará, y el cliente lo verá como cancelado. No se puede '
                    'deshacer: si lo quiere otra vez, tendrá que volver a pedirlo.',
                'It will not be charged, and the customer will see it as cancelled. This cannot be undone: if they want it again, they will have to order it again.',
              ),
            ),
            if (several) ...[
              const SizedBox(height: 16),
              Text(
                tr(
                  'Cuántos quitar, de ${item.quantity}',
                  'How many to remove, out of ${item.quantity}',
                ),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              QuantityStepper(
                quantity: _units,
                max: item.quantity,
                itemName: item.name,
                onChanged: (difference) => setState(() => _units += difference),
              ),
            ],
            if (!widget.unconfirmed && item.status != ItemStatus.pending) ...[
              const SizedBox(height: 16),
              Notice(
                tone: Tone.waiting,
                icon: Icons.campaign_outlined,
                title: item.status == ItemStatus.ready
                    ? tr('Ya está hecho', 'It is already done')
                    : tr(
                        'Ya lo están preparando',
                        'It is already being prepared',
                      ),
                body: tr(
                  'Desaparecerá de su pantalla. Avisa también en $station.',
                  'It will disappear from their screen. Tell the $station as well.',
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Volver', 'Back')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _units),
          style: dangerButton,
          child: Text(
            several
                ? tr('Quitar $_units', 'Remove $_units')
                : tr('Quitar del pedido', 'Remove from the order'),
          ),
        ),
      ],
    );
  }
}
