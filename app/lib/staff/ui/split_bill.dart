import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../shared/format.dart';
import '../../shared/widgets.dart';
import '../bill_split.dart';
import '../models.dart';
import '../staff_controller.dart';

/// Works out what each one pays. It charges nothing: that is for the till.
Future<void> showSplitBill(
  BuildContext context,
  StaffController controller,
  TableDetail table,
) => showDialog<void>(
  context: context,
  builder: (_) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      // They can still order while they are paying.
      final now = controller.openedTable?.data;
      return _SplitBill(
        table: now?.sessionId == table.sessionId ? now! : table,
        split: controller.splitOf(table.sessionId),
      );
    },
  ),
);

enum _Way { people, items }

class _SplitBill extends StatefulWidget {
  const _SplitBill({required this.table, required this.split});

  final TableDetail table;
  final BillSplit split;

  @override
  State<_SplitBill> createState() => _SplitBillState();
}

class _SplitBillState extends State<_SplitBill> {
  static const _maxPeople = 50;

  late _Way _way = widget.split.isEmpty ? _Way.people : _Way.items;
  int _people = 2;

  /// What the one paying now has had.
  final Map<BillKey, int> _chosen = {};

  Currency get _currency => widget.table.currency;

  int _units(BillLine line) => min(_chosen[line.key] ?? 0, line.quantity);

  @override
  Widget build(BuildContext context) {
    final BillSplit(:isEmpty, :parts) = widget.split;
    final text = Theme.of(context).textTheme;
    final left = widget.split.unpaid(widget.table);
    final leftCents = widget.split.unpaidCents(widget.table);
    final refund = widget.split.refundCents(widget.table);
    final chosen = left.fold(
      0,
      (sum, line) => sum + line.unitPriceCents * _units(line),
    );
    return AlertDialog(
      scrollable: true,
      actionsOverflowButtonSpacing: 8,
      title: Text('${widget.table.label}: dividir la cuenta'),
      content: SizedBox(
        width: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NameAndPrice(
              name: isEmpty ? 'Total de la mesa' : 'Falta por cobrar',
              price: _currency.format(leftCents),
              style: text.titleLarge,
            ),
            if (!isEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '${parts == 1 ? 'Ha pagado 1 persona' : 'Han pagado $parts personas'}: '
                '${_currency.format(widget.split.paidCents)}',
                style: text.bodyMedium,
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(widget.split.undoLast),
                  icon: const Icon(Icons.undo),
                  label: Text(
                    'Deshacer el último (${_currency.format(widget.split.lastCents)})',
                  ),
                ),
              ),
            ],
            if (refund > 0) ...[
              const SizedBox(height: 8),
              Notice(
                tone: Tone.waiting,
                icon: Icons.update,
                title: 'Hay que devolver ${_currency.format(refund)}',
                body: 'Se ha quitado de la mesa algo que ya estaba pagado.',
              ),
            ],
            const SizedBox(height: 14),
            if (left.isEmpty)
              const Notice(
                tone: Tone.info,
                icon: Icons.check_circle_outline,
                title: 'Está todo cobrado',
                body: 'Ya puedes cerrar la mesa.',
              )
            else ...[
              SegmentedButton<_Way>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: _Way.people,
                    label: Text('Por personas'),
                  ),
                  ButtonSegment(
                    value: _Way.items,
                    label: Text('Por artículos'),
                  ),
                ],
                selected: {_way},
                onSelectionChanged: (chosen) =>
                    setState(() => _way = chosen.single),
              ),
              const SizedBox(height: 16),
              ...switch (_way) {
                _Way.people => _byPeople(text, leftCents),
                _Way.items => _byItems(text, left),
              },
            ],
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Volver'),
        ),
        // Here it is always in sight, however long the bill is.
        if (_way == _Way.items && left.isNotEmpty)
          FilledButton(
            onPressed: left.any((line) => _units(line) > 0)
                ? () => setState(() {
                    widget.split.pay(widget.table, _chosen);
                    _chosen.clear();
                  })
                : null,
            child: Text('Ha pagado ${_currency.format(chosen)}'),
          ),
      ],
    );
  }

  List<Widget> _byPeople(TextTheme text, int cents) {
    final (:each, :more, :extra) = shareOut(cents, _people, _currency);
    String pay(int people, int cents) =>
        '${people == 1 ? '1 paga' : '$people pagan'} ${_currency.format(cents)}';
    return [
      Text(
        widget.split.isEmpty
            ? 'Entre cuántos se reparte'
            : 'Entre cuántos se reparte lo que falta',
        style: text.titleMedium,
      ),
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: QuantityStepper(
          quantity: _people,
          min: 2,
          max: _maxPeople,
          itemName: 'persona',
          onChanged: (difference) => setState(() => _people += difference),
        ),
      ),
      const SizedBox(height: 16),
      Semantics(
        liveRegion: true,
        child: Text(
          more == 0
              ? 'Cada uno paga ${_currency.format(each)}'
              : '${pay(more, each + extra)} y ${pay(_people - more, each)}',
          style: text.titleLarge,
        ),
      ),
    ];
  }

  List<Widget> _byItems(TextTheme text, List<BillLine> left) {
    return [
      Text('Marca lo que paga esta persona', style: text.titleMedium),
      const SizedBox(height: 8),
      Sheet(
        children: [
          for (final line in left)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NameAndPrice(
                    name: line.name,
                    price: _currency.format(line.unitPriceCents),
                  ),
                  if (line.options.isNotEmpty)
                    Text(line.options.join(', '), style: text.bodyMedium),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      QuantityStepper(
                        quantity: _units(line),
                        min: 0,
                        max: line.quantity,
                        itemName: line.name,
                        onChanged: (difference) => setState(
                          () => _chosen[line.key] = _units(line) + difference,
                        ),
                      ),
                      Text('de ${line.quantity}', style: text.bodyMedium),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    ];
  }
}
