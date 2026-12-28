import 'package:material_ui/material_ui.dart';

import '../../shared/theme.dart';
import '../customer_controller.dart';
import '../format.dart';
import 'widgets.dart';
import '../../shared/language.dart';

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
        title: tr('Tu cuenta está vacía', 'Your basket is empty'),
        // Otherwise it would seem that what they have ordered is lost.
        body: controller.view == null
            ? tr(
                'Elige algo de la carta y aparecerá aquí.',
                'Choose something from the menu and it will appear here.',
              )
            : tr(
                'Elige algo de la carta y aparecerá aquí. Lo que ya habéis pedido '
                    'está en «Mesa».',
                'Choose something from the menu and it will appear here. What you have already ordered is in “Table”.',
              ),
        action: FilledButton(
          onPressed: onOpenMenu,
          child: Text(tr('Ver la carta', 'See the menu')),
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
                  Heading.page(tr('Tu cuenta', 'Your basket')),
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
                          name: tr(
                            'Total de este pedido',
                            'Total of this order',
                          ),
                          price: controller.cartCurrency.format(
                            controller.cartTotalCents,
                          ),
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
      null => tr(
        'Si es el primer pedido de la mesa, un camarero vendrá a confirmarlo '
            'antes de prepararlo.',
        'If this is the first order of the table, a waiter will come to confirm it before it is prepared.',
      ),
      final view when view.isPending => tr(
        'Un camarero vendrá a confirmar los pedidos de la mesa antes de '
            'prepararlos.',
        'A waiter will come to confirm the orders of the table before they are prepared.',
      ),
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
            title: tr(
              'Ahora no se puede pedir desde el móvil',
              'You cannot order from your phone right now',
            ),
            body: until == null
                ? tr(
                    'Pide a un camarero. Tu cuenta se queda guardada.',
                    'Please order from a waiter. Your basket is saved.',
                  )
                : tr(
                    'El local ha pausado los pedidos hasta las '
                        '${formatTime(until)}. Tu cuenta se queda guardada.',
                    'Orders are paused until ${formatTime(until)}. Your basket is saved.',
                  ),
          ),
        ),
      );
    }
    return BottomAction(
      label: tr('Enviar pedido', 'Send order'),
      amount: controller.cartCurrency.format(controller.cartTotalCents),
      hint: entries.any((entry) => entry.blocksSending)
          ? tr(
              'Quita lo que ya no se puede pedir para enviar el resto.',
              'Remove what can no longer be ordered to send the rest.',
            )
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
    title: tr('No se ha podido repetir todo', 'We could not repeat everything'),
    body: tr(
      'Ahora no se puede pedir igual: ${controller.notRepeated.join(', ')}. '
          'Mira en la carta qué hay.',
      'Not available as before: ${controller.notRepeated.join(', ')}. '
          'See the menu for what there is.',
    ),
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

  /// Of one unit. With the code if the venue has changed its currency: both may be
  /// written with the same symbol.
  ({String before, String now}) get _prices {
    final CartEntry(:line, :currency) = entry;
    final withCode = currency != line.currency;
    return (
      before: line.currency.format(line.unitPriceCents, withCode: withCode),
      now: currency.format(entry.unitPriceCents, withCode: withCode),
    );
  }

  String? get _change => switch (entry.change) {
    null => null,
    LineChange.unavailable => tr(
      'Ya no está disponible. Quítalo para continuar.',
      'No longer available. Remove it to continue.',
    ),
    LineChange.optionsChanged when entry.blocksSending => tr(
      'Han cambiado sus opciones. Quítalo y añádelo otra vez.',
      'Its options have changed. Remove it and add it again.',
    ),
    LineChange.optionsChanged => tr(
      'Han cambiado sus opciones. Revísalo.',
      'Its options have changed. Please check it.',
    ),
    LineChange.priceChanged
        when entry.unitPriceCents != entry.line.unitPriceCents ||
            entry.currency != entry.line.currency =>
      tr(
        'Ha cambiado el precio: antes ${_prices.before}, ahora '
            '${_prices.now} por unidad.',
        'The price has changed: it was ${_prices.before} and is now ${_prices.now} each.',
      ),
    LineChange.priceChanged => tr(
      'Ha cambiado el precio.',
      'The price has changed.',
    ),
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
            name: locked ? '${line.quantity} × ${entry.name}' : entry.name,
            // It has no price in the currency of now.
            price: entry.currency == controller.cartCurrency
                ? entry.currency.format(entry.totalCents)
                : '',
          ),
          if (entry.optionNames.isNotEmpty)
            Text(entry.optionNames.join(', '), style: text.bodyMedium),
          if (line.notes case final notes?)
            Text(tr('Nota: $notes', 'Note: $notes'), style: text.bodyMedium),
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
                  itemName: entry.name,
                  onChanged: (difference) =>
                      controller.changeQuantity(line.id, difference),
                ),
                TextButton(
                  onPressed: () => controller.removeLine(line.id),
                  child: Text(
                    tr('Quitar', 'Remove'),
                    style: actionText,
                    semanticsLabel: tr(
                      'Quitar ${entry.name}',
                      'Remove ${entry.name}',
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
