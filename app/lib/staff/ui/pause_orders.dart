import 'package:material_ui/material_ui.dart';

import '../../shared/format.dart';
import '../../shared/theme.dart';
import '../../shared/widgets.dart';
import '../staff_controller.dart';

/// Asks for how long the customers will not be able to order.
class PauseOrdersButton extends StatelessWidget {
  const PauseOrdersButton({super.key, required this.controller});

  final StaffController controller;

  Future<void> _ask(BuildContext context) async {
    final minutes = await showDialog<int>(
      context: context,
      builder: (_) =>
          _PauseDialog(alreadyPaused: controller.ordersPausedUntil != null),
    );
    if (minutes != null) await controller.pauseOrders(minutes);
  }

  @override
  Widget build(BuildContext context) {
    final label = controller.ordersPausedUntil == null
        ? 'Pausar pedidos'
        : 'Cambiar la pausa';
    final onPressed = controller.changingPause ? null : () => _ask(context);
    const icon = Icon(Icons.pause_circle_outline);
    // On a phone, the shift needs the room.
    final roomy =
        MediaQuery.sizeOf(context).width >=
        600 * MediaQuery.textScalerOf(context).scale(1);
    return roomy
        ? TextButton.icon(onPressed: onPressed, icon: icon, label: Text(label))
        : IconButton(onPressed: onPressed, tooltip: label, icon: icon);
  }
}

class _PauseDialog extends StatelessWidget {
  const _PauseDialog({required this.alreadyPaused});

  final bool alreadyPaused;

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(
      alreadyPaused
          ? '¿Cuánto más dura la pausa?'
          : '¿Pausar los pedidos de los clientes?',
    ),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            alreadyPaused
                ? 'Cuenta desde ahora. Después se reanudan solos.'
                : 'Verán la carta, pero no podrán pedir desde el móvil. Lo que '
                      'ya han pedido sigue igual. Después se reanudan solos.',
          ),
          for (final minutes in const [10, 20, 30, 60]) ...[
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => Navigator.pop(context, minutes),
              child: Text('$minutes minutos'),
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
    ],
  );
}

/// On every screen while it lasts, so that nobody forgets it.
class PausedBar extends StatelessWidget {
  const PausedBar({super.key, required this.controller, required this.until});

  final StaffController controller;
  final DateTime until;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    // The button has its own margin, and on a phone all of it fits in one line.
    padding: const EdgeInsets.only(left: 16, right: 4),
    decoration: const BoxDecoration(
      color: AppColors.waitingSoft,
      border: Border(bottom: BorderSide(color: AppColors.waiting)),
    ),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      children: [
        Semantics(
          liveRegion: true,
          child: Tag(
            icon: Icons.pause_circle_outline,
            label: 'Pedidos en pausa hasta las ${formatTime(until)}',
            color: AppColors.waiting,
          ),
        ),
        TextButton(
          onPressed: controller.changingPause
              ? null
              : () => controller.pauseOrders(0),
          child: Text(
            controller.changingPause ? 'Enviando…' : 'Reanudar',
            style: actionText,
          ),
        ),
      ],
    ),
  );
}
