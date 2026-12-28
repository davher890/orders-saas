import 'package:material_ui/material_ui.dart';

import '../customer_controller.dart';
import 'widgets.dart';
import '../../shared/language.dart';

/// What is happening with the last order: on its way, received, waiting for a
/// connection, or refused and why. Shown above the navigation on every tab.
class OrderStatus extends StatelessWidget {
  const OrderStatus({
    super.key,
    required this.controller,
    required this.maxHeightFactor,
    required this.onOpenCart,
    required this.onOpenTable,
  });

  final CustomerController controller;

  /// Largest part of the height of the screen it may take.
  final double maxHeightFactor;

  /// Null when already there, or when the cart bar is next to it.
  final VoidCallback? onOpenCart;
  final VoidCallback? onOpenTable;

  @override
  Widget build(BuildContext context) {
    final notice = _notice(context);
    return AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      alignment: Alignment.topCenter,
      curve: Curves.easeOut,
      child: notice == null
          ? const SizedBox(width: double.infinity)
          : ConstrainedBox(
              // With very large text it scrolls instead of filling the screen.
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * maxHeightFactor,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: ContentWidth(child: notice),
              ),
            ),
    );
  }

  Widget? _notice(BuildContext context) {
    switch (controller.phase) {
      case SendPhase.idle:
        return null;
      case SendPhase.sending:
        return Notice(
          tone: Tone.info,
          icon: Icons.send,
          busy: true,
          title: tr('Enviando tu pedido…', 'Sending your order…'),
          body: tr(
            'Espera un momento, sin cerrar esta página.',
            'One moment. Do not close this page.',
          ),
        );
      case SendPhase.retrying:
        return Notice(
          tone: Tone.waiting,
          icon: controller.serverReached ? Icons.hourglass_top : Icons.wifi_off,
          title: controller.serverReached
              ? tr(
                  'El local tarda en responder. Reintentando…',
                  'No answer yet. Trying again…',
                )
              : tr(
                  'Sin conexión. Reintentando…',
                  'No connection. Trying again…',
                ),
          body: tr(
            'Tu pedido está guardado en este móvil. Deja esta página abierta '
                'y se enviará solo: no hace falta repetirlo.',
            'Your order is saved on this phone. Keep this page open and it will be sent on its own: no need to repeat it.',
          ),
          actions: [
            OutlinedButton(
              onPressed: controller.attempting ? null : controller.retryNow,
              child: Text(
                controller.attempting
                    ? tr('Enviando…', 'Sending…')
                    : tr('Reintentar ahora', 'Try again now'),
              ),
            ),
          ],
        );
      case SendPhase.needsConfirmation:
        return Notice(
          tone: Tone.waiting,
          icon: Icons.help_outline,
          title: tr(
            'Tienes un pedido sin confirmar',
            'You have an unconfirmed order',
          ),
          body: tr(
            'Hace un rato no pudimos saber si llegó al local. Si sigues en '
                'la mesa, envíalo otra vez: no se duplicará. Si lo descartas, '
                'pregunta a un camarero antes de repetirlo.',
            'Some time ago we could not tell whether it arrived. If you are still at the table, send it again: it will not be duplicated. If you discard it, ask a waiter before repeating it.',
          ),
          actions: [
            FilledButton(
              onPressed: controller.retryNow,
              child: Text(tr('Enviar ahora', 'Send now')),
            ),
            OutlinedButton(
              onPressed: controller.discardPending,
              child: Text(tr('Descartar pedido', 'Discard order')),
            ),
          ],
        );
      case SendPhase.received:
        return Notice(
          tone: Tone.success,
          icon: Icons.check_circle_outline,
          title: tr('Pedido recibido', 'Order received'),
          body: onOpenTable != null && (controller.view?.isPending ?? false)
              ? tr(
                  'Un camarero vendrá a la mesa a confirmarlo. Hasta entonces no '
                      'se empieza a preparar.',
                  'A waiter will come to your table to confirm it. Until then it will not be prepared.',
                )
              : null,
          onClose: controller.dismissOutcome,
          actions: [
            if (onOpenTable != null)
              OutlinedButton(
                onPressed: onOpenTable,
                child: Text(tr('Ver la mesa', 'See the table')),
              ),
          ],
        );
      case SendPhase.refused:
        final (title, body) = _refusalTexts();
        return Notice(
          tone: Tone.danger,
          icon: Icons.error_outline,
          title: title,
          body: body,
          onClose: controller.dismissOutcome,
          actions: [
            if (controller.menuOutdated && !controller.loadingMenu)
              FilledButton(
                onPressed: controller.loadMenu,
                child: Text(tr('Actualizar la carta', 'Update the menu')),
              ),
            if (onOpenCart != null)
              OutlinedButton(
                onPressed: onOpenCart,
                child: Text(tr('Ver la cuenta', 'See the basket')),
              ),
          ],
        );
    }
  }

  (String, String) _refusalTexts() => switch (controller.refusal) {
    Refusal.menuChanged when controller.menuOutdated => (
      tr('La carta ha cambiado', 'The menu has changed'),
      controller.loadingMenu
          ? tr(
              'No se ha enviado el pedido. Estamos cargando la carta nueva…',
              'The order was not sent. We are loading the new menu…',
            )
          : tr(
              'No se ha enviado el pedido y no hemos podido cargar la carta '
                  'nueva. Inténtalo otra vez.',
              'The order was not sent and we could not load the new menu. Please try again.',
            ),
    ),
    Refusal.menuChanged
        when controller.cart.every((entry) => entry.change == null) =>
      (
        tr('El total ha cambiado', 'The total has changed'),
        tr(
          'No se ha enviado el pedido. Ahora el total es '
              '${controller.cartCurrency.format(controller.cartTotalCents)}. Si te parece bien, '
              'envíalo de nuevo.',
          'The order was not sent. The total is now ${controller.cartCurrency.format(controller.cartTotalCents)}. If that is fine, send it again.',
        ),
      ),
    Refusal.menuChanged => (
      tr('La carta ha cambiado', 'The menu has changed'),
      tr(
        'No se ha enviado el pedido. En la cuenta está marcado lo que ha '
            'cambiado. Revísalo y, si te parece bien, envíalo de nuevo.',
        'The order was not sent. What has changed is marked in your basket. Check it and, if that is fine, send it again.',
      ),
    ),
    Refusal.sessionClosed => (
      tr('La mesa se había cerrado', 'The table had been closed'),
      tr(
        'No se ha enviado el pedido, pero tu cuenta sigue aquí. Si sigues en la '
            'mesa, envíalo de nuevo y un camarero vendrá a confirmarlo.',
        'The order was not sent, but your basket is still here. If you are still at the table, send it again and a waiter will come to confirm it.',
      ),
    ),
    Refusal.notAccepting => (
      tr(
        'Ahora no se puede pedir desde el móvil',
        'You cannot order from your phone right now',
      ),
      tr(
        'No se ha enviado el pedido. Pide a un camarero; tu cuenta se queda '
            'guardada.',
        'The order was not sent. Please order from a waiter; your basket is saved.',
      ),
    ),
    Refusal.tableNotFound => (
      tr('Este QR ya no es válido', 'This QR code is no longer valid'),
      tr(
        'No se ha enviado el pedido. Escanea de nuevo el código de tu mesa o '
            'pide a un camarero.',
        'The order was not sent. Scan the code on your table again or order from a waiter.',
      ),
    ),
    Refusal.invalidRequest => (
      tr(
        'No se ha podido aceptar el pedido',
        'The order could not be accepted',
      ),
      tr(
        'Revisa las cantidades y las notas, y envíalo de nuevo. Si vuelve a '
            'fallar, pide a un camarero.',
        'Check the quantities and notes, and send it again. If it still fails, order from a waiter.',
      ),
    ),
    Refusal.storageBlocked => (
      tr(
        'Tu navegador no deja guardar el pedido',
        'Your browser does not let us save the order',
      ),
      tr(
        'No lo hemos enviado, porque con mala cobertura podría perderse o '
            'duplicarse. Sal del modo privado o pide a un camarero.',
        'We did not send it, because with a weak signal it could be lost or duplicated. Leave private mode or order from a waiter.',
      ),
    ),
    Refusal.requestConflict || Refusal.unknown || null => (
      tr('No se ha enviado el pedido', 'The order was not sent'),
      tr(
        'Tu cuenta sigue aquí. Envía el pedido de nuevo y, si vuelve a fallar, pide a '
            'un camarero.',
        'Your basket is still here. Send the order again and, if it still fails, order from a waiter.',
      ),
    ),
  };
}
