import 'package:material_ui/material_ui.dart';

import '../../shared/theme.dart';
import '../customer_controller.dart';
import '../format.dart';
import '../session_view.dart';
import 'widgets.dart';

/// The shared order of the table, whoever ordered it.
class TableTab extends StatelessWidget {
  const TableTab({super.key, required this.controller});

  final CustomerController controller;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 20, 12, 32),
      child: ContentWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Heading.page(controller.menu!.tableLabel),
            const SizedBox(height: 14),
            if (controller.joined)
              ..._order(controller.view, text)
            else
              ..._notJoined(text),
          ],
        ),
      ),
    );
  }

  List<Widget> _notJoined(TextTheme text) => [
    if (controller.tableClosed) ...[
      const Notice(
        tone: Tone.info,
        icon: Icons.lock_outline,
        title: 'La mesa está cerrada',
        body:
            'El local la ha cerrado y su pedido ya no está activo. Si sigues '
            'aquí y quieres algo más, haz un pedido nuevo desde la carta o '
            'avisa a un camarero.',
      ),
      const SizedBox(height: 20),
    ],
    Text(
      controller.tableClosed
          ? 'Si alguien de tu mesa ya ha vuelto a pedir, puedes ver ese pedido.'
          : 'Desde este móvil todavía no has pedido. Si alguien de tu mesa ya '
                'lo ha hecho, puedes ver aquí el pedido de todos.',
      style: text.bodyLarge,
    ),
    const SizedBox(height: 14),
    FilledButton(
      onPressed: controller.joining ? null : controller.joinTable,
      child: Text(
        controller.joining ? 'Buscando…' : 'Ver el pedido de la mesa',
      ),
    ),
    if (_joinNotice case final notice?) ...[const SizedBox(height: 14), notice],
  ];

  Widget? get _joinNotice => switch (controller.tableNotice) {
    null => null,
    TableNotice.noActiveSession => const Notice(
      tone: Tone.info,
      icon: Icons.info_outline,
      title: 'Esta mesa todavía no ha pedido',
      body: 'Elige algo de la carta para hacer el primer pedido.',
    ),
    TableNotice.offline => const Notice(
      tone: Tone.waiting,
      icon: Icons.wifi_off,
      title: 'Sin conexión',
      body: 'No hemos podido consultar la mesa. Inténtalo otra vez.',
    ),
    TableNotice.tableNotFound => const Notice(
      tone: Tone.danger,
      icon: Icons.qr_code_scanner,
      title: 'Este QR ya no es válido',
      body: 'Escanea de nuevo el código de tu mesa o avisa a un camarero.',
    ),
    TableNotice.unknown => const Notice(
      tone: Tone.danger,
      icon: Icons.error_outline,
      title: 'No hemos podido ver la mesa',
      body: 'Inténtalo otra vez o pregunta a un camarero.',
    ),
  };

  List<Widget> _order(SessionView? view, TextTheme text) => [
    if (controller.tableNotice == TableNotice.offline) ...[
      Notice(
        tone: Tone.waiting,
        icon: Icons.wifi_off,
        title: 'Sin conexión',
        body: view == null
            ? 'Todavía no hemos podido cargar el pedido de la mesa.'
            : 'Esto es lo último que sabemos. Puede haber cambiado.',
      ),
      const SizedBox(height: 14),
    ],
    if (view == null)
      Text('Cargando el pedido de la mesa…', style: text.bodyLarge)
    else ...[
      if (view.isPending) ...[
        const Notice(
          tone: Tone.waiting,
          icon: Icons.hourglass_top,
          title: 'Un camarero vendrá a confirmar el pedido',
          body:
              'Es el primero de la mesa y todavía no se está preparando. Si '
              'tarda en venir, avísale: no hace falta repetir el pedido.',
        ),
        const SizedBox(height: 14),
      ],
      Sheet(
        children: [
          for (final item in view.items)
            _ItemRow(item: item, sessionPending: view.isPending),
          Padding(
            padding: const EdgeInsets.all(14),
            child: NameAndPrice(
              name: 'Total de la mesa',
              price: formatEuros(view.totalCents),
              style: text.titleLarge,
            ),
          ),
        ],
      ),
    ],
    const SizedBox(height: 14),
    Wrap(
      spacing: 14,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton(
          onPressed: controller.refreshing ? null : controller.refreshTable,
          child: const Text('Actualizar'),
        ),
        if (controller.viewLoadedAt case final loadedAt? when view != null)
          Text(
            'Actualizado a las ${formatTime(loadedAt)}',
            style: text.bodyMedium,
          ),
      ],
    ),
  ];
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item, required this.sessionPending});

  final SessionItem item;
  final bool sessionPending;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final cancelled = item.status == ItemStatus.cancelled;
    final (label, icon, color) = switch (item.status) {
      ItemStatus.pending when sessionPending => (
        'Por confirmar',
        Icons.hourglass_top,
        AppColors.waiting,
      ),
      ItemStatus.pending => (
        'Recibido',
        Icons.receipt_long_outlined,
        AppColors.waiting,
      ),
      ItemStatus.preparing => (
        'Preparándose',
        Icons.soup_kitchen_outlined,
        AppColors.accent,
      ),
      ItemStatus.ready => (
        'Listo para servir',
        Icons.room_service_outlined,
        AppColors.success,
      ),
      ItemStatus.served => ('Servido', Icons.check, AppColors.inkSoft),
      ItemStatus.cancelled => ('Cancelado', Icons.close, AppColors.danger),
    };

    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NameAndPrice(
              name: '${item.quantity} × ${item.name}',
              // A cancelled item is not part of the total.
              price: cancelled ? '' : formatEuros(item.totalCents),
            ),
            if (item.options.isNotEmpty)
              Text(item.options.join(', '), style: text.bodyMedium),
            if (item.notes case final notes?)
              Text('Nota: $notes', style: text.bodyMedium),
            const SizedBox(height: 6),
            Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                _Tag(icon: icon, label: label, color: color),
                if (item.mine)
                  const _Tag(
                    icon: Icons.smartphone,
                    label: 'Pedido desde este móvil',
                    color: AppColors.inkSoft,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.icon, required this.label, required this.color});

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.only(right: 5),
            child: Icon(icon, size: 20, color: color),
          ),
        ),
        TextSpan(text: label),
      ],
    ),
    style: Theme.of(context).textTheme.titleSmall?.copyWith(color: color),
  );
}
