import 'package:material_ui/material_ui.dart';

import '../../shared/theme.dart';
import '../../shared/widgets.dart';

export '../../shared/widgets.dart';

const allergyAdvice =
    'Si tienes alguna alergia o intolerancia, consulta al personal antes de '
    'pedir.';

/// Minus, number, plus.
class QuantityStepper extends StatelessWidget {
  const QuantityStepper({
    super.key,
    required this.quantity,
    required this.max,
    required this.onChanged,
    required this.itemName,
  });

  final int quantity;
  final int max;

  /// Receives -1 or 1.
  final ValueChanged<int> onChanged;
  final String itemName;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border.all(color: AppColors.outline, width: 1.5),
      borderRadius: BorderRadius.circular(AppSizes.radius),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          onPressed: quantity > 1 ? () => onChanged(-1) : null,
          tooltip: 'Quitar una unidad de $itemName',
          icon: const Icon(Icons.remove),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 32),
          child: Text(
            '$quantity',
            textAlign: TextAlign.center,
            semanticsLabel: 'Cantidad: $quantity',
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        IconButton(
          onPressed: quantity < max ? () => onChanged(1) : null,
          tooltip: 'Añadir una unidad de $itemName',
          icon: const Icon(Icons.add),
        ),
      ],
    ),
  );
}

/// The main action of a screen, always within reach of the thumb.
class BottomAction extends StatelessWidget {
  const BottomAction({
    super.key,
    required this.label,
    this.amount,
    this.hint,
    this.secondary = false,
    this.icon,
    this.semanticsLabel,
    required this.onPressed,
  });

  /// Outlined, for a step that must come before the main action.
  final bool secondary;
  final String label;
  final String? semanticsLabel;
  final IconData? icon;
  final String? amount;

  /// Why it is disabled, or what happens next.
  final String? hint;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: AppColors.paper,
      border: Border(top: BorderSide(color: AppColors.line)),
    ),
    child: ContentWidth(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hint case final hint?)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  hint,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            if (secondary)
              OutlinedButton.icon(
                onPressed: onPressed,
                icon: const Icon(Icons.arrow_upward),
                label: Text(label, textAlign: TextAlign.center),
              )
            else
              FilledButton(
                onPressed: onPressed,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon case final icon?) ...[
                      Icon(icon, size: 22),
                      const SizedBox(width: 12),
                    ],
                    Flexible(
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 14,
                        children: [
                          Text(
                            label,
                            semanticsLabel: semanticsLabel,
                            textAlign: TextAlign.center,
                          ),
                          if (amount case final amount?) Text(amount),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
