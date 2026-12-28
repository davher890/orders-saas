import 'package:material_ui/material_ui.dart';

import '../../shared/format.dart';
import '../../shared/item_status.dart';
import '../../shared/theme.dart';
import '../../shared/widgets.dart';
import '../bill_split.dart';
import '../close_table.dart';
import '../models.dart';
import '../staff_controller.dart';
import 'bill_summary.dart';
import 'cancel_item_dialog.dart';
import 'move_table_dialog.dart';
import 'parts.dart';
import 'split_bill.dart';

/// One table: its orders, and confirming, rejecting or closing it.
class TablePage extends StatelessWidget {
  const TablePage({super.key, required this.controller});

  final StaffController controller;

  @override
  Widget build(BuildContext context) {
    final feed = controller.openedTable!;
    final table = feed.data;
    final gone = feed.refusal?.code == 'session_not_found';
    final buttons = !gone && table != null && table.status != TableStatus.closed
        ? _Buttons(controller: controller, table: table)
        : null;
    return LayoutBuilder(
      builder: (context, constraints) => _build(
        context,
        gone: gone,
        buttons: buttons,
        // Always at hand, unless there would be no room left for the order.
        fixedButtons: constraints.maxHeight > 260 * _scaleOf(context),
      ),
    );
  }

  double _scaleOf(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(1);

  Widget _build(
    BuildContext context, {
    required bool gone,
    required Widget? buttons,
    required bool fixedButtons,
  }) {
    final feed = controller.openedTable!;
    final table = feed.data;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
            child: ContentWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: controller.closeTableDetail,
                      style: linkButton,
                      icon: const Icon(Icons.arrow_back),
                      label: const Text('Todas las mesas'),
                    ),
                  ),
                  if (gone)
                    const Notice(
                      tone: Tone.info,
                      icon: Icons.search_off,
                      title: 'Esta mesa ya no está activa',
                      body: 'Vuelve a la lista para ver cómo está ahora.',
                    )
                  else if (table == null)
                    SizedBox(
                      height: 320,
                      child: FeedPlaceholder(feed: feed, what: 'la mesa'),
                    )
                  else
                    ..._details(context, table),
                  if (buttons != null && !fixedButtons) ...[
                    const SizedBox(height: 18),
                    buttons,
                  ],
                ],
              ),
            ),
          ),
        ),
        if (buttons != null && fixedButtons)
          DecoratedBox(
            decoration: const BoxDecoration(
              color: AppColors.paper,
              border: Border(top: BorderSide(color: AppColors.line)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: ContentWidth(child: buttons),
            ),
          ),
      ],
    );
  }

  Future<void> _cancelItem(
    BuildContext context,
    TableDetail table,
    TableItem item,
  ) async {
    final units = await askCancelItem(
      context,
      item,
      unconfirmed: table.status == TableStatus.pending,
    );
    if (units != null) await controller.cancelItem(table, item, units);
  }

  Future<void> _move(BuildContext context, TableDetail table) async {
    final to = await askFreeTable(context, controller, table.label);
    if (to != null) await controller.moveTable(table, to);
  }

  List<Widget> _details(BuildContext context, TableDetail table) {
    final text = Theme.of(context).textTheme;
    return [
      const SizedBox(height: 4),
      Heading.page(table.label),
      const SizedBox(height: 14),
      switch (table.status) {
        TableStatus.pending => const Notice(
          tone: Tone.waiting,
          icon: Icons.hourglass_top,
          title: 'Por confirmar',
          body:
              'Comprueba que hay alguien en la mesa y que el pedido es suyo. '
              'Hasta que la confirmes, no se prepara nada.',
        ),
        TableStatus.closed => const Notice(
          tone: Tone.info,
          icon: Icons.lock_outline,
          title: 'Mesa cerrada',
          body: 'Su pedido ya no está activo.',
        ),
        TableStatus.open when table.billRequested => Notice(
          tone: Tone.info,
          icon: Icons.receipt_long_outlined,
          title: [
            'Cuenta pedida',
            ?table.paymentMethod?.label.toLowerCase(),
          ].join(' · '),
          body:
              'Cobra ${table.currency.format(table.totalCents)} y cierra la mesa. Si '
              'piden algo más, volverá a estar abierta.',
        ),
        TableStatus.open => const Align(
          alignment: Alignment.centerLeft,
          child: Tag(
            icon: Icons.groups_outlined,
            label: 'Abierta',
            color: AppColors.ink,
          ),
        ),
      },
      if (table.status != TableStatus.closed)
        Wrap(
          children: [
            TextButton.icon(
              onPressed: controller.isTableBusy(table.sessionId)
                  ? null
                  : () => _move(context, table),
              icon: const Icon(Icons.swap_horiz),
              label: const Text('Cambiar de mesa'),
            ),
            if (table.status == TableStatus.open && table.billLines.isNotEmpty)
              TextButton.icon(
                onPressed: () => showSplitBill(context, controller, table),
                icon: const Icon(Icons.call_split),
                label: const Text('Dividir la cuenta'),
              ),
          ],
        ),
      for (final order in table.orders) ...[
        const SizedBox(height: 20),
        Heading(
          'Pedido de las ${formatTime(order.first.orderedAt)}',
          style: text.titleLarge,
        ),
        const SizedBox(height: 8),
        if (order.any(
          (item) => item.firstOrderOfNewPhone && item.isUnserved,
        )) ...[
          const Notice(
            tone: Tone.info,
            icon: Icons.smartphone,
            title: newPhoneTitle,
            body:
                'Suele ser alguien que ha llegado más tarde. Antes de servirlo, '
                'pregunta en la mesa si es suyo.',
          ),
          const SizedBox(height: 8),
        ],
        Sheet(
          children: [
            for (final item in order)
              _ItemRow(
                item: item,
                currency: table.currency,
                unconfirmed: table.status == TableStatus.pending,
                onCancel: item.isUnserved && table.status != TableStatus.closed
                    ? () => _cancelItem(context, table, item)
                    : null,
                busy: controller.isTableBusy(table.sessionId),
              ),
          ],
        ),
      ],
      const SizedBox(height: 18),
      NameAndPrice(
        name: 'Total de la mesa',
        price: table.currency.format(table.totalCents),
        style: text.headlineSmall,
      ),
    ];
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({
    required this.item,
    required this.currency,
    required this.unconfirmed,
    required this.onCancel,
    required this.busy,
  });

  final TableItem item;
  final Currency currency;
  final bool unconfirmed;

  /// Null when it can no longer be cancelled.
  final VoidCallback? onCancel;
  final bool busy;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      MergeSemantics(child: _content(context)),
      if (onCancel != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 6, 6),
          child: TextButton(
            onPressed: busy ? null : onCancel,
            child: Text(
              'Quitar',
              semanticsLabel: 'Quitar ${item.name}',
              style: actionText,
            ),
          ),
        ),
    ],
  );

  Widget _content(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(14, 14, 14, onCancel == null ? 14 : 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OrderedItem(
          quantity: item.quantity,
          name: item.name,
          options: item.options,
          notes: item.notes,
        ),
        const SizedBox(height: 6),
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 14,
            children: [
              ItemStatusTag(item.status, unconfirmed: unconfirmed),
              // A cancelled item is not part of the total.
              if (item.status != ItemStatus.cancelled)
                Text(
                  currency.format(item.totalCents),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Buttons extends StatelessWidget {
  const _Buttons({required this.controller, required this.table});

  final StaffController controller;
  final TableDetail table;

  Future<void> _reject(BuildContext context) async {
    if (await askReject(context, table.label)) {
      await controller.rejectTable(table.sessionId, table.label);
    }
  }

  Future<void> _close(BuildContext context) async {
    final flow = controller.closeTable(table);
    final closed = await showDialog<bool>(
      context: context,
      builder: (_) => CloseTableDialog(
        flow: flow,
        table: table,
        split: controller.splitOf(table.sessionId),
      ),
    );
    flow.dispose();
    // Unless they have moved on to another one meanwhile.
    if ((closed ?? false) &&
        controller.openedTable?.data?.sessionId == table.sessionId) {
      controller.closeTableDetail();
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = controller.isTableBusy(table.sessionId);
    return Wrap(
      spacing: 16,
      runSpacing: 8,
      children: table.status == TableStatus.pending
          ? [
              FilledButton.icon(
                onPressed: busy
                    ? null
                    : () =>
                          controller.confirmTable(table.sessionId, table.label),
                icon: const Icon(Icons.check),
                label: const Text('Confirmar mesa'),
              ),
              OutlinedButton(
                onPressed: busy ? null : () => _reject(context),
                child: const Text('Rechazar'),
              ),
            ]
          : [
              if (table.billRequested)
                FilledButton.icon(
                  onPressed: busy ? null : () => _close(context),
                  icon: const Icon(Icons.check),
                  label: const Text('Cobrada: cerrar mesa'),
                )
              else
                OutlinedButton.icon(
                  onPressed: busy ? null : () => _close(context),
                  icon: const Icon(Icons.lock_outline),
                  label: const Text('Cerrar mesa'),
                ),
              if (table.billLines.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => showBillSummary(context, controller, table),
                  icon: const Icon(Icons.receipt_long_outlined),
                  label: const Text('Resumen para el TPV'),
                ),
            ],
    );
  }
}

/// Follows [CloseTableFlow]. Pops with true once the table is closed.
class CloseTableDialog extends StatefulWidget {
  const CloseTableDialog({
    super.key,
    required this.flow,
    required this.table,
    required this.split,
  });

  final CloseTableFlow flow;
  final TableDetail table;
  final BillSplit split;

  @override
  State<CloseTableDialog> createState() => _CloseTableDialogState();
}

class _CloseTableDialogState extends State<CloseTableDialog> {
  Future<void> _submit() async {
    await widget.flow.submit();
    if (mounted && widget.flow.done) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.flow,
    builder: (context, _) {
      final flow = widget.flow;
      final unserved = flow.unserved;
      final label = widget.table.label;
      final unpaid = widget.split.unpaidCents(widget.table);
      // Leaving in the middle would hide whether it was closed.
      return PopScope(
        canPop: !flow.sending,
        child: AlertDialog(
          scrollable: true,
          actionsOverflowButtonSpacing: 8,
          title: Text(
            unserved.isEmpty ? '¿Cerrar $label?' : 'Quedan cosas sin servir',
          ),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!widget.split.isEmpty && unpaid > 0) ...[
                Notice(
                  tone: Tone.waiting,
                  icon: Icons.call_split,
                  title:
                      'Falta por cobrar ${widget.table.currency.format(unpaid)}',
                  body: 'Es lo que queda en «Dividir la cuenta».',
                ),
                const SizedBox(height: 14),
              ],
              if (unserved.isEmpty)
                Text(
                  'Total: ${widget.table.currency.format(widget.table.totalCents)}. Desde sus '
                  'móviles ya no podrán ver ni añadir nada a este pedido.',
                )
              else ...[
                if (flow.listChanged) ...[
                  const Notice(
                    tone: Tone.waiting,
                    icon: Icons.update,
                    title: 'La lista ha cambiado',
                    body: 'No se ha cerrado nada. Revísala otra vez.',
                  ),
                  const SizedBox(height: 14),
                ],
                Text('Si cierras $label, se cancelará:'),
                for (final item in unserved) ...[
                  const SizedBox(height: 12),
                  Text(
                    '${item.quantity} × ${item.name}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  ItemStatusTag(item.status),
                ],
              ],
              if (flow.problem case final problem?) ...[
                const SizedBox(height: 16),
                ProblemNotice(problem),
              ],
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: flow.sending
                  ? null
                  : () => Navigator.pop(context, false),
              child: const Text('Volver'),
            ),
            // The second tap of a double tap would accept a list nobody has read.
            SteadyTaps(
              fromStart: true,
              order: [
                [for (final item in unserved) item.id].join(' '),
              ],
              child: FilledButton(
                onPressed: flow.sending ? null : _submit,
                style: unserved.isEmpty ? null : dangerButton,
                child: Text(
                  flow.sending
                      ? 'Cerrando…'
                      : flow.problem != null
                      ? 'Reintentar'
                      : unserved.isEmpty
                      ? 'Cerrar mesa'
                      : 'Cancelarlo y cerrar',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
