import 'package:material_ui/material_ui.dart';

import '../../shared/theme.dart';
import '../customer_controller.dart';
import '../format.dart';
import 'widgets.dart';

class CartTab extends StatelessWidget {
  const CartTab({
    super.key,
    required this.controller,
    required this.onOpenMenu,
  });

  final CustomerController controller;
  final VoidCallback onOpenMenu;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final entries = controller.cart;
    if (entries.isEmpty) {
      return MessageScreen(
        icon: Icons.shopping_basket_outlined,
        title: 'Tu cuenta está vacía',
        // Otherwise it would seem that what they have ordered is lost.
        body: controller.view == null
            ? 'Elige algo de la carta y aparecerá aquí.'
            : 'Elige algo de la carta y aparecerá aquí. Lo que ya habéis pedido '
                  'está en «Mesa».',
        action: FilledButton(
          onPressed: onOpenMenu,
          child: const Text('Ver la carta'),
        ),
      );
    }

    final locked = controller.cartLocked;
    final confirmation = _confirmationHint;
    // Where the button leaves little room, the notice scrolls with the cart.
    final roomy =
        MediaQuery.textScalerOf(context).scale(1) <= 1.3 &&
        MediaQuery.sizeOf(context).height >= 600;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 20, 12, 32),
            child: ContentWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Heading.page('Tu cuenta'),
                  const SizedBox(height: 14),
                  if (controller.notRepeated.isNotEmpty) ...[
                    NotRepeatedNotice(controller: controller),
                    const SizedBox(height: 14),
                  ],
                  Sheet(
                    children: [
                      for (final entry in entries)
                        _CartRow(
                          key: ValueKey(entry.line.id),
                          entry: entry,
                          controller: controller,
                          locked: locked,
                        ),
                      Padding(
                        padding: const EdgeInsets.all(14),
                        child: NameAndPrice(
                          name: 'Total de este pedido',
                          price: formatEuros(controller.cartTotalCents),
                          style: text.titleLarge,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (!roomy && confirmation != null) ...[
                    Text(confirmation, style: text.titleSmall),
                    const SizedBox(height: 14),
                  ],
                  Text(allergyAdvice, style: text.bodyMedium),
                ],
              ),
            ),
          ),
        ),
        // While an order is on its way, its status takes this place.
        if (!locked) _bottom(entries, roomy ? confirmation : null),
      ],
    );
  }

  /// Says before sending that a waiter has to come. This phone cannot know
  /// whether someone else has already ordered until it joins the table.
  String? get _confirmationHint {
    if (controller.cartLocked || !controller.acceptingOrders) return null;
    // The notice of a closed table already says it.
    if (controller.refusal == Refusal.sessionClosed) return null;
    return switch (controller.view) {
      null =>
        'Si es el primer pedido de la mesa, un camarero vendrá a confirmarlo '
            'antes de prepararlo.',
      final view when view.isPending =>
        'Un camarero vendrá a confirmar los pedidos de la mesa antes de '
            'prepararlos.',
      _ => null,
    };
  }

  Widget _bottom(List<CartEntry> entries, String? confirmation) {
    if (!controller.acceptingOrders) {
      // The refusal shown just below already says the same.
      if (controller.refusal == Refusal.notAccepting) {
        return const SizedBox.shrink();
      }
      final until = controller.menu?.ordersPausedUntil;
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: ContentWidth(
          child: Notice(
            tone: Tone.waiting,
            icon: Icons.record_voice_over_outlined,
            title: 'Ahora no se puede pedir desde el móvil',
            body: until == null
                ? 'Pide a un camarero. Tu cuenta se queda guardada.'
                : 'El local ha pausado los pedidos hasta las '
                      '${formatTime(until)}. Tu cuenta se queda guardada.',
          ),
        ),
      );
    }
    return BottomAction(
      label: 'Enviar pedido',
      amount: formatEuros(controller.cartTotalCents),
      hint: entries.any((entry) => entry.blocksSending)
          ? 'Quita lo que ya no se puede pedir para enviar el resto.'
          : confirmation,
      onPressed: controller.canSend ? controller.sendOrder : null,
    );
  }
}

/// After repeating a round, what is no longer in the menu as it was.
class NotRepeatedNotice extends StatelessWidget {
  const NotRepeatedNotice({super.key, required this.controller});

  final CustomerController controller;

  @override
  Widget build(BuildContext context) => Notice(
    tone: Tone.waiting,
    icon: Icons.info_outline,
    title: 'No se ha podido repetir todo',
    body:
        'Ahora no se puede pedir igual: ${controller.notRepeated.join(', ')}. '
        'Mira en la carta qué hay.',
    onClose: controller.dismissNotRepeated,
  );
}

class _CartRow extends StatelessWidget {
  const _CartRow({
    super.key,
    required this.entry,
    required this.controller,
    required this.locked,
  });

  final CartEntry entry;
  final CustomerController controller;
  final bool locked;

  String? get _change => switch (entry.change) {
    null => null,
    LineChange.unavailable => 'Ya no está disponible. Quítalo para continuar.',
    LineChange.optionsChanged when entry.blocksSending =>
      'Han cambiado sus opciones. Quítalo y añádelo otra vez.',
    LineChange.optionsChanged => 'Han cambiado sus opciones. Revísalo.',
    LineChange.priceChanged
        when entry.unitPriceCents != entry.line.unitPriceCents =>
      'Ha cambiado el precio: antes '
          '${formatEuros(entry.line.unitPriceCents)}, ahora '
          '${formatEuros(entry.unitPriceCents)} por unidad.',
    LineChange.priceChanged => 'Ha cambiado el precio.',
  };

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final line = entry.line;
    final product = entry.product;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NameAndPrice(
            name: locked ? '${line.quantity} × ${line.name}' : line.name,
            price: formatEuros(entry.totalCents),
          ),
          if (line.optionNames.isNotEmpty)
            Text(line.optionNames.join(', '), style: text.bodyMedium),
          if (line.notes case final notes?)
            Text('Nota: $notes', style: text.bodyMedium),
          // If a chosen option has left the menu, its allergens are unknown.
          if (product != null &&
              product.chosen(line.optionIds).length == line.optionIds.length)
            Text(
              allergenText(
                own: product.allergensWith(line.optionIds),
                others: product.allergensOtherOptionsAdd(line.optionIds),
                decided: true,
              ).main,
              style: text.bodySmall?.copyWith(color: AppColors.ink),
            ),
          if (_change case final change?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.error_outline, color: AppColors.danger),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      change,
                      style: text.titleSmall?.copyWith(color: AppColors.danger),
                    ),
                  ),
                ],
              ),
            ),
          if (!locked) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                QuantityStepper(
                  quantity: line.quantity,
                  max: CustomerController.maxQuantity,
                  itemName: line.name,
                  onChanged: (difference) =>
                      controller.changeQuantity(line.id, difference),
                ),
                TextButton(
                  onPressed: () => controller.removeLine(line.id),
                  child: Text('Quitar', semanticsLabel: 'Quitar ${line.name}'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
