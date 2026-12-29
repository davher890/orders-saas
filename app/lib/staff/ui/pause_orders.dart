import 'package:material_ui/material_ui.dart';

import '../../shared/format.dart';
import '../../shared/language.dart';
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
        ? tr('Pausar pedidos', 'Pause orders')
        : tr('Cambiar la pausa', 'Change the pause');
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
          ? tr(
              '¿Cuánto más dura la pausa?',
              'How much longer will the pause last?',
            )
          : tr(
              '¿Pausar los pedidos de los clientes?',
              'Pause the customers’ orders?',
            ),
    ),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            alreadyPaused
                ? tr(
                    'Cuenta desde ahora. Después se reanudan solos.',
                    'Counting from now. Then they resume on their own.',
                  )
                : tr(
                    'Verán la carta, pero no podrán pedir desde el móvil. Lo que '
                        'ya han pedido sigue igual. Después se reanudan solos.',
                    'They will see the menu, but will not be able to order from their phones. What they have already ordered goes on as usual. Then orders resume on their own.',
                  ),
          ),
          for (final minutes in const [10, 20, 30, 60]) ...[
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => Navigator.pop(context, minutes),
              child: Text(tr('$minutes minutos', '$minutes minutes')),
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
            label: tr(
              'Pedidos en pausa hasta las ${formatTime(until)}',
              'Orders paused until ${formatTime(until)}',
            ),
            color: AppColors.waiting,
          ),
        ),
        TextButton(
          onPressed: controller.changingPause
              ? null
              : () => controller.pauseOrders(0),
          child: Text(
            controller.changingPause
                ? tr('Enviando…', 'Sending…')
                : tr('Reanudar', 'Resume'),
            style: actionText,
          ),
        ),
      ],
    ),
  );
}
