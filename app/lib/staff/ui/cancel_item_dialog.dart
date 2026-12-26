import 'package:material_ui/material_ui.dart';

import '../../shared/item_status.dart';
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
      title: Text('¿Quitar ${item.name}?'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'No se cobrará, y el cliente lo verá como cancelado. No se puede '
              'deshacer: si lo quiere otra vez, tendrá que volver a pedirlo.',
            ),
            if (several) ...[
              const SizedBox(height: 16),
              Text(
                'Cuántos quitar, de ${item.quantity}',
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
                    ? 'Ya está hecho'
                    : 'Ya lo están preparando',
                body: 'Desaparecerá de su pantalla. Avisa también en $station.',
              ),
            ],
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Volver'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _units),
          style: dangerButton,
          child: Text(several ? 'Quitar $_units' : 'Quitar del pedido'),
        ),
      ],
    );
  }
}
