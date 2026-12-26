import 'package:material_ui/material_ui.dart';

import '../customer_controller.dart';
import '../format.dart';
import 'widgets.dart';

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
        return const Notice(
          tone: Tone.info,
          icon: Icons.send,
          busy: true,
          title: 'Enviando tu pedido…',
          body: 'Espera un momento, sin cerrar esta página.',
        );
      case SendPhase.retrying:
        return Notice(
          tone: Tone.waiting,
          icon: controller.serverReached ? Icons.hourglass_top : Icons.wifi_off,
          title: controller.serverReached
              ? 'El local tarda en responder. Reintentando…'
              : 'Sin conexión. Reintentando…',
          body:
              'Tu pedido está guardado en este móvil. Deja esta página abierta '
              'y se enviará solo: no hace falta repetirlo.',
          actions: [
            OutlinedButton(
              onPressed: controller.attempting ? null : controller.retryNow,
              child: Text(
                controller.attempting ? 'Enviando…' : 'Reintentar ahora',
              ),
            ),
          ],
        );
      case SendPhase.needsConfirmation:
        return Notice(
          tone: Tone.waiting,
          icon: Icons.help_outline,
          title: 'Tienes un pedido sin confirmar',
          body:
              'Hace un rato no pudimos saber si llegó al local. Si sigues en '
              'la mesa, envíalo otra vez: no se duplicará. Si lo descartas, '
              'pregunta a un camarero antes de repetirlo.',
          actions: [
            FilledButton(
              onPressed: controller.retryNow,
              child: const Text('Enviar ahora'),
            ),
            OutlinedButton(
              onPressed: controller.discardPending,
              child: const Text('Descartar pedido'),
            ),
          ],
        );
      case SendPhase.received:
        return Notice(
          tone: Tone.success,
          icon: Icons.check_circle_outline,
          title: 'Pedido recibido',
          body: onOpenTable != null && (controller.view?.isPending ?? false)
              ? 'Un camarero vendrá a la mesa a confirmarlo. Hasta entonces no '
                    'se empieza a preparar.'
              : null,
          onClose: controller.dismissOutcome,
          actions: [
            if (onOpenTable != null)
              OutlinedButton(
                onPressed: onOpenTable,
                child: const Text('Ver la mesa'),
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
                child: const Text('Actualizar la carta'),
              ),
            if (onOpenCart != null)
              OutlinedButton(
                onPressed: onOpenCart,
                child: const Text('Ver la cuenta'),
              ),
          ],
        );
    }
  }

  (String, String) _refusalTexts() => switch (controller.refusal) {
    Refusal.menuChanged when controller.menuOutdated => (
      'La carta ha cambiado',
      controller.loadingMenu
          ? 'No se ha enviado el pedido. Estamos cargando la carta nueva…'
          : 'No se ha enviado el pedido y no hemos podido cargar la carta '
                'nueva. Inténtalo otra vez.',
    ),
    Refusal.menuChanged
        when controller.cart.every((entry) => entry.change == null) =>
      (
        'El total ha cambiado',
        'No se ha enviado el pedido. Ahora el total es '
            '${formatEuros(controller.cartTotalCents)}. Si te parece bien, '
            'envíalo de nuevo.',
      ),
    Refusal.menuChanged => (
      'La carta ha cambiado',
      'No se ha enviado el pedido. En la cuenta está marcado lo que ha '
          'cambiado. Revísalo y, si te parece bien, envíalo de nuevo.',
    ),
    Refusal.sessionClosed => (
      'La mesa se había cerrado',
      'No se ha enviado el pedido, pero tu cuenta sigue aquí. Si sigues en la '
          'mesa, envíalo de nuevo y un camarero vendrá a confirmarlo.',
    ),
    Refusal.notAccepting => (
      'Ahora no se puede pedir desde el móvil',
      'No se ha enviado el pedido. Pide a un camarero; tu cuenta se queda '
          'guardada.',
    ),
    Refusal.tableNotFound => (
      'Este QR ya no es válido',
      'No se ha enviado el pedido. Escanea de nuevo el código de tu mesa o '
          'pide a un camarero.',
    ),
    Refusal.invalidRequest => (
      'No se ha podido aceptar el pedido',
      'Revisa las cantidades y las notas, y envíalo de nuevo. Si vuelve a '
          'fallar, pide a un camarero.',
    ),
    Refusal.storageBlocked => (
      'Tu navegador no deja guardar el pedido',
      'No lo hemos enviado, porque con mala cobertura podría perderse o '
          'duplicarse. Sal del modo privado o pide a un camarero.',
    ),
    Refusal.requestConflict || Refusal.unknown || null => (
      'No se ha enviado el pedido',
      'Tu cuenta sigue aquí. Envía el pedido de nuevo y, si vuelve a fallar, pide a '
          'un camarero.',
    ),
  };
}
