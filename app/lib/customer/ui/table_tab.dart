import 'package:material_ui/material_ui.dart';

import '../../shared/theme.dart';
import '../customer_controller.dart';
import '../format.dart';
import '../session_view.dart';
import 'cart_tab.dart';
import 'widgets.dart';
import '../../shared/language.dart';

/// The shared order of the table, whoever ordered it.
class TableTab extends StatelessWidget {
  const TableTab({
    super.key,
    required this.controller,
    required this.onOpenCart,
    required this.openLink,
  });

  final CustomerController controller;
  final VoidCallback onOpenCart;

  /// Opens another page, without leaving this one.
  final ValueChanged<String> openLink;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 20, 12, 32),
      child: ContentWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Heading.page(controller.tableLabel),
            const SizedBox(height: 14),
            if (controller.joined)
              ..._order(context, controller.view, text)
            else
              ..._notJoined(text),
          ],
        ),
      ),
    );
  }

  List<Widget> _notJoined(TextTheme text) => [
    if (controller.tableClosed) ...[
      Notice(
        tone: Tone.info,
        icon: Icons.lock_outline,
        title: tr('La mesa está cerrada', 'The table is closed'),
        body: tr(
          'El local la ha cerrado y su pedido ya no está activo. Si sigues '
              'aquí y quieres algo más, haz un pedido nuevo desde la carta o '
              'avisa a un camarero.',
          'The staff has closed it and its order is no longer active. If you are still here and want something else, order again from the menu or tell a waiter.',
        ),
      ),
      const SizedBox(height: 20),
    ],
    if (controller.reviewUrl case final url?) ...[
      Notice(
        tone: Tone.info,
        icon: Icons.star_outline,
        title: tr('¿Qué tal ha ido?', 'How was it?'),
        body: tr(
          'Cuéntalo en Google: ayuda al bar y a quien busca dónde ir.',
          'Tell others on Google: it helps the bar and people looking for a place to go.',
        ),
        actions: [
          FilledButton(
            onPressed: () => openLink(url),
            child: Text(tr('Dejar una reseña', 'Write a review')),
          ),
        ],
      ),
      const SizedBox(height: 20),
    ],
    Text(
      controller.tableClosed
          ? tr(
              'Si alguien de tu mesa ya ha vuelto a pedir, puedes ver ese pedido.',
              'If someone at your table has already ordered again, you can see that order.',
            )
          : tr(
              'Desde este móvil todavía no has pedido. Si alguien de tu mesa ya '
                  'lo ha hecho, puedes ver aquí el pedido de todos.',
              'You have not ordered from this phone yet. If someone at your table has, you can see everyone’s order here.',
            ),
      style: text.bodyLarge,
    ),
    const SizedBox(height: 14),
    _joinButton(),
    if (_joinNotice case final notice?) ...[const SizedBox(height: 14), notice],
  ];

  Widget _joinButton() {
    final join = controller.joining ? null : controller.joinTable;
    final label = Text(
      controller.joining
          ? tr('Buscando…', 'Looking…')
          : tr('Ver el pedido de la mesa', 'See the order of the table'),
    );
    // After leaving, the review comes first.
    return controller.reviewUrl == null
        ? FilledButton(onPressed: join, child: label)
        : OutlinedButton(onPressed: join, child: label);
  }

  Widget? get _joinNotice => switch (controller.tableNotice) {
    null => null,
    TableNotice.noActiveSession => Notice(
      tone: Tone.info,
      icon: Icons.info_outline,
      title: tr(
        'Esta mesa todavía no ha pedido',
        'This table has not ordered yet',
      ),
      body: tr(
        'Elige algo de la carta para hacer el primer pedido.',
        'Choose something from the menu to make the first order.',
      ),
    ),
    TableNotice.offline => Notice(
      tone: Tone.waiting,
      icon: Icons.wifi_off,
      title: tr('Sin conexión', 'No connection'),
      body: tr(
        'No hemos podido consultar la mesa. Inténtalo otra vez.',
        'We could not check the table. Please try again.',
      ),
    ),
    TableNotice.tableNotFound => Notice(
      tone: Tone.danger,
      icon: Icons.qr_code_scanner,
      title: tr('Este QR ya no es válido', 'This QR code is no longer valid'),
      body: tr(
        'Escanea de nuevo el código de tu mesa o avisa a un camarero.',
        'Scan the code on your table again or tell a waiter.',
      ),
    ),
    TableNotice.unknown => Notice(
      tone: Tone.danger,
      icon: Icons.error_outline,
      title: tr('No hemos podido ver la mesa', 'We could not see the table'),
      body: tr(
        'Inténtalo otra vez o pregunta a un camarero.',
        'Try again or ask a waiter.',
      ),
    ),
  };

  Future<void> _repeat() async {
    if (await controller.repeatRound()) onOpenCart();
  }

  List<Widget> _round(TextTheme text) {
    final round = controller.lastRound;
    return [
      if (controller.notRepeated.isNotEmpty) ...[
        const SizedBox(height: 14),
        NotRepeatedNotice(controller: controller),
      ],
      if (round.isNotEmpty) ...[
        const SizedBox(height: 14),
        OutlinedButton.icon(
          onPressed: _repeat,
          icon: const Icon(Icons.replay),
          label: Text(tr('Repetir bebidas', 'Repeat drinks')),
        ),
        const SizedBox(height: 6),
        Text(
          '${[for (final item in round) '${item.quantity} × ${item.name}'].join(', ')}. '
          '${tr('Podrás cambiarlo antes de enviarlo.', 'You can change it before sending it.')}',
          style: text.bodyMedium,
          textAlign: TextAlign.center,
        ),
      ],
    ];
  }

  Future<void> _askBill(BuildContext context, SessionView view) async {
    final method = await showDialog<PaymentMethod>(
      context: context,
      builder: (_) => _PaymentDialog(view: view),
    );
    if (method != null) await controller.requestBill(method);
  }

  List<Widget> _order(
    BuildContext context,
    SessionView? view,
    TextTheme text,
  ) => [
    if (controller.tableNotice == TableNotice.offline) ...[
      Notice(
        tone: Tone.waiting,
        icon: Icons.wifi_off,
        title: tr('Sin conexión', 'No connection'),
        body: view == null
            ? tr(
                'Todavía no hemos podido cargar el pedido de la mesa.',
                'We have not been able to load the order of the table yet.',
              )
            : tr(
                'Esto es lo último que sabemos. Puede haber cambiado.',
                'This is the latest we know. It may have changed.',
              ),
      ),
      const SizedBox(height: 14),
    ],
    if (view == null)
      Text(
        tr('Cargando el pedido de la mesa…', 'Loading the order of the table…'),
        style: text.bodyLarge,
      )
    else ...[
      if (view.isPending) ...[
        Notice(
          tone: Tone.waiting,
          icon: Icons.hourglass_top,
          title: tr(
            'Un camarero vendrá a confirmar el pedido',
            'A waiter will come to confirm the order',
          ),
          body: tr(
            'Es el primero de la mesa y todavía no se está preparando. Si '
                'tarda en venir, avísale: no hace falta repetir el pedido.',
            'It is the first of the table and is not being prepared yet. If nobody comes, tell a waiter: no need to repeat the order.',
          ),
        ),
        const SizedBox(height: 14),
      ],
      Sheet(
        children: [
          for (final item in view.items)
            _ItemRow(
              item: item,
              currency: view.currency,
              options: item.optionsWith(
                controller.menu?.product(item.productId),
              ),
              sessionPending: view.isPending,
            ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: NameAndPrice(
              name: tr('Total de la mesa', 'Table total'),
              price: view.currency.format(view.totalCents),
              style: text.titleLarge,
            ),
          ),
        ],
      ),
      ..._round(text),
      // Where the button was, so that whoever has just pressed it sees it.
      if (view.billRequested) ...[
        const SizedBox(height: 14),
        Notice(
          tone: Tone.success,
          icon: Icons.receipt_long_outlined,
          title: tr('Cuenta pedida', 'Bill requested'),
          body: [
            tr(
              'Un camarero vendrá a cobrar.',
              'A waiter will come to take payment.',
            ),
            if (view.paymentMethod case final method?)
              tr(
                'Forma de pago: ${method.label.toLowerCase()}.',
                'Payment method: ${method.label.toLowerCase()}.',
              ),
            tr(
              'Si pides algo más, tendrás que volver a pedir la cuenta.',
              'If you order anything else, you will have to ask for the bill again.',
            ),
          ].join(' '),
          actions: [
            OutlinedButton(
              onPressed: controller.askingBill
                  ? null
                  : () => _askBill(context, view),
              child: Text(
                controller.askingBill
                    ? tr('Enviando…', 'Sending…')
                    : tr('Cambiar forma de pago', 'Change payment method'),
              ),
            ),
          ],
        ),
      ],
      if (controller.billFailed) ...[
        const SizedBox(height: 14),
        Notice(
          tone: Tone.waiting,
          icon: Icons.wifi_off,
          title: tr('No sabemos si ha llegado', 'We do not know if it arrived'),
          body: tr(
            'Vuelve a intentarlo o avisa a un camarero. No se repetirá.',
            'Try again or tell a waiter. It will not be repeated.',
          ),
        ),
      ],
      if (view.canRequestBill) ...[
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: controller.askingBill
              ? null
              : () => _askBill(context, view),
          icon: const Icon(Icons.receipt_long_outlined),
          label: Text(
            controller.askingBill
                ? tr('Pidiendo la cuenta…', 'Asking for the bill…')
                : tr('Pedir la cuenta', 'Ask for the bill'),
          ),
        ),
      ],
    ],
    const SizedBox(height: 14),
    Wrap(
      spacing: 14,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton(
          onPressed: controller.refreshing ? null : controller.refreshTable,
          child: Text(tr('Actualizar', 'Refresh')),
        ),
        if (controller.viewLoadedAt case final loadedAt? when view != null)
          Text(
            tr(
              'Actualizado a las ${formatTime(loadedAt)}',
              'Updated at ${formatTime(loadedAt)}',
            ),
            style: text.bodyMedium,
          ),
      ],
    ),
  ];
}

class _PaymentDialog extends StatelessWidget {
  const _PaymentDialog({required this.view});

  final SessionView view;

  @override
  Widget build(BuildContext context) {
    final unserved = view.items.any(
      (item) =>
          item.status != ItemStatus.served &&
          item.status != ItemStatus.cancelled,
    );
    return AlertDialog(
      scrollable: true,
      title: Text(tr('¿Cómo quieres pagar?', 'How would you like to pay?')),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr(
              'Total de la mesa: ${view.currency.format(view.totalCents)}. Pagas al '
                  'camarero, no desde el móvil.',
              'Table total: ${view.currency.format(view.totalCents)}. You pay the waiter, not on your phone.',
            ),
          ),
          if (unserved) ...[
            const SizedBox(height: 10),
            Text(
              tr(
                'Todavía queda algo por servir.',
                'Something has not been served yet.',
              ),
            ),
          ],
          for (final method in PaymentMethod.values) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => Navigator.pop(context, method),
              icon: Icon(switch (method) {
                PaymentMethod.card => Icons.credit_card,
                PaymentMethod.cash => Icons.payments_outlined,
              }),
              label: Text(method.label),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Volver', 'Back')),
        ),
      ],
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({
    required this.item,
    required this.currency,
    required this.options,
    required this.sessionPending,
  });

  final SessionItem item;
  final Currency currency;
  final List<String> options;
  final bool sessionPending;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final cancelled = item.status == ItemStatus.cancelled;
    final (label, icon, color) = switch (item.status) {
      ItemStatus.pending when sessionPending => (
        tr('Por confirmar', 'To be confirmed'),
        Icons.hourglass_top,
        AppColors.waiting,
      ),
      ItemStatus.pending => (
        tr('Recibido', 'Received'),
        Icons.receipt_long_outlined,
        AppColors.waiting,
      ),
      ItemStatus.preparing => (
        tr('Preparándose', 'Being prepared'),
        Icons.soup_kitchen_outlined,
        AppColors.info,
      ),
      ItemStatus.ready => (
        tr('Listo para servir', 'Ready to serve'),
        Icons.room_service_outlined,
        AppColors.success,
      ),
      ItemStatus.served => (
        tr('Servido', 'Served'),
        Icons.check,
        AppColors.inkSoft,
      ),
      ItemStatus.cancelled => (
        tr('Cancelado', 'Cancelled'),
        Icons.close,
        AppColors.danger,
      ),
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
              price: cancelled ? '' : currency.format(item.totalCents),
            ),
            if (options.isNotEmpty)
              Text(options.join(', '), style: text.bodyMedium),
            if (item.notes case final notes?)
              Text(tr('Nota: $notes', 'Note: $notes'), style: text.bodyMedium),
            const SizedBox(height: 6),
            Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                Tag(icon: icon, label: label, color: color),
                if (item.mine)
                  Tag(
                    icon: Icons.smartphone,
                    label: tr(
                      'Pedido desde este móvil',
                      'Ordered from this phone',
                    ),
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
