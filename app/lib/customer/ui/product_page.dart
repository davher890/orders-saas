import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/photo.dart';
import '../../shared/theme.dart';
import '../customer_controller.dart';
import '../format.dart';
import '../menu.dart';
import 'widgets.dart';
import '../../shared/language.dart';

/// One product with its options. Pops true once it is in the cart.
class ProductPage extends StatefulWidget {
  const ProductPage({
    super.key,
    required this.controller,
    required this.product,
  });

  final CustomerController controller;
  final Product product;

  @override
  State<ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends State<ProductPage> {
  final _notes = TextEditingController();
  final _chosen = <String>{};
  final _groupKeys = <String, GlobalKey>{};
  final _groupFocus = <String, FocusNode>{};
  int _quantity = 1;
  bool _adding = false;

  /// For as long as the product is only known from when this page was opened.
  late final Currency _openedIn;

  @override
  void initState() {
    super.initState();
    _openedIn = widget.controller.menu?.currency ?? Currency.eur;
  }

  @override
  void dispose() {
    _notes.dispose();
    for (final node in _groupFocus.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _toggle(OptionGroup group, Option option) => setState(() {
    if (_chosen.contains(option.id)) {
      // A compulsory single choice is changed, not removed.
      if (group.maxChoices > 1 || group.minChoices == 0) {
        _chosen.remove(option.id);
      }
      return;
    }
    if (group.maxChoices == 1) {
      _chosen.removeAll(group.options.map((other) => other.id));
    }
    if (group.countIn(_chosen) < group.maxChoices) _chosen.add(option.id);
  });

  /// Takes the customer to a choice that is missing, which may be off screen.
  Future<void> _showGroup(OptionGroup group) async {
    final target = _groupKeys[group.id]?.currentContext;
    if (target == null) return;
    // Also moves the keyboard and the screen reader there.
    _groupFocus[group.id]?.requestFocus();
    await Scrollable.ensureVisible(
      target,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _add(Product product) async {
    if (_adding) return;
    _adding = true;
    final added = await widget.controller.addToCart(
      product,
      {..._chosen},
      quantity: _quantity,
      notes: _notes.text,
    );
    _adding = false;
    if (!mounted) return;
    if (added) {
      Navigator.of(context).pop(true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'La cuenta está llena. Envía este pedido y haz otro con el resto.',
              'Your basket is full. Send this order and make another one with the rest.',
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final controller = widget.controller;
      final text = Theme.of(context).textTheme;
      // The menu may be loaded again while this page is open.
      final current = controller.menu?.product(widget.product.id);
      final product = current ?? widget.product;
      final currency = current == null ? _openedIn : controller.menu!.currency;
      _chosen.removeWhere(
        (id) => !product.chosen({id}).any((option) => option.isAvailable),
      );
      final canOrder =
          controller.acceptingOrders && current != null && product.canBeOrdered;

      return Scaffold(
        appBar: AppBar(title: Text(tr('Carta', 'Menu'))),
        body: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 20, 12, 32),
                child: ContentWidth(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (product.photoId case final photo?) ...[
                        ProductPhoto(
                          photo,
                          key: ValueKey(photo),
                          width: double.infinity,
                          height: 240,
                        ),
                        const SizedBox(height: 16),
                      ],
                      Heading.page(product.name),
                      const SizedBox(height: 4),
                      Text(
                        currency.format(product.priceCents),
                        style: text.titleLarge,
                      ),
                      if (product.description case final description?) ...[
                        const SizedBox(height: 8),
                        Text(description, style: text.bodyLarge),
                      ],
                      for (final group in product.optionGroups)
                        _group(group, canOrder, text, currency),
                      const SizedBox(height: 20),
                      _allergens(product, text),
                      if (canOrder) ..._quantityAndNotes(product, text),
                    ],
                  ),
                ),
              ),
            ),
            _bottom(product, canOrder, currency, listed: current != null),
          ],
        ),
      );
    },
  );

  Widget _group(
    OptionGroup group,
    bool canOrder,
    TextTheme text,
    Currency currency,
  ) {
    final missing = canOrder && group.countIn(_chosen) < group.minChoices;
    final first = group.options
        .where((option) => option.isAvailable)
        .firstOrNull;
    return Padding(
      key: _groupKeys.putIfAbsent(group.id, GlobalKey.new),
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Heading(group.name, style: text.titleLarge),
          Text(
            choiceRule(group.minChoices, group.maxChoices),
            style: missing
                ? text.titleMedium?.copyWith(color: AppColors.waiting)
                : text.bodyMedium,
          ),
          const SizedBox(height: 8),
          Sheet(
            children: [
              for (final option in group.options)
                _OptionRow(
                  option: option,
                  currency: currency,
                  focusNode: option == first
                      ? _groupFocus.putIfAbsent(group.id, FocusNode.new)
                      : null,
                  chosen: _chosen.contains(option.id),
                  exclusive: group.maxChoices == 1,
                  showControl: canOrder,
                  onTap:
                      canOrder &&
                          option.isAvailable &&
                          (_chosen.contains(option.id) ||
                              group.maxChoices == 1 ||
                              group.countIn(_chosen) < group.maxChoices)
                      ? () => _toggle(group, option)
                      : null,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _allergens(Product product, TextTheme text) {
    final decided =
        _chosen.isNotEmpty && product.invalidGroups(_chosen).isEmpty;
    final allergens = allergenText(
      own: product.allergensWith(_chosen),
      others: product.allergensOtherOptionsAdd(_chosen),
      decided: decided,
    );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.infoSoft,
        borderRadius: BorderRadius.circular(AppSizes.radius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(allergens.main, style: text.titleMedium),
                if (allergens.more case final more?)
                  Text(more, style: text.titleSmall),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(allergyAdvice, style: text.bodyMedium),
        ],
      ),
    );
  }

  List<Widget> _quantityAndNotes(Product product, TextTheme text) => [
    const SizedBox(height: 24),
    Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 8,
      children: [
        Text(tr('Cantidad', 'Quantity'), style: text.titleLarge),
        QuantityStepper(
          quantity: _quantity,
          max: CustomerController.maxQuantity,
          itemName: product.name,
          onChanged: (difference) => setState(() => _quantity += difference),
        ),
      ],
    ),
    const SizedBox(height: 24),
    TextField(
      controller: _notes,
      minLines: 2,
      maxLines: 4,
      style: text.bodyLarge,
      inputFormatters: const [NoteLengthFormatter()],
      decoration: InputDecoration(
        labelText: tr('Nota (opcional)', 'Note (optional)'),
        helperText: tr(
          'Por ejemplo, sin hielo. Máximo '
              '${CustomerController.maxNoteLength} caracteres.',
          'For example, no ice. Up to ${CustomerController.maxNoteLength} characters.',
        ),
        helperMaxLines: 4,
      ),
    ),
  ];

  Widget _bottom(
    Product product,
    bool canOrder,
    Currency currency, {
    required bool listed,
  }) {
    if (!widget.controller.acceptingOrders) {
      return _BottomText(
        tr(
          'Ahora no se puede pedir desde el móvil. Pide a un camarero.',
          'You cannot order from your phone right now. Please order from a waiter.',
        ),
      );
    }
    if (!canOrder) {
      return _BottomText(
        listed
            ? tr(
                'Agotado. No se puede pedir.',
                'Sold out. It cannot be ordered.',
              )
            : tr('Ya no está en la carta.', 'It is no longer on the menu.'),
      );
    }
    final missing = product.invalidGroups(_chosen);
    final locked = widget.controller.cartLocked;
    if (!locked && missing.isNotEmpty) {
      final names = missing.map((group) => group.name).join(', ');
      return BottomAction(
        label: tr('Falta elegir: $names', 'Still to choose: $names'),
        secondary: true,
        onPressed: () => _showGroup(missing.first),
      );
    }
    return BottomAction(
      label: tr('Añadir $_quantity', 'Add $_quantity'),
      amount: currency.format(product.unitPriceCents(_chosen) * _quantity),
      hint: locked
          ? tr(
              'Podrás añadir más cuando se envíe el pedido anterior.',
              'You can add more once the previous order has been sent.',
            )
          : null,
      onPressed: locked ? null : () => _add(product),
    );
  }
}

class _BottomText extends StatelessWidget {
  const _BottomText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: const BoxDecoration(
      color: AppColors.waitingSoft,
      border: Border(top: BorderSide(color: AppColors.waiting)),
    ),
    child: ContentWidth(
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    ),
  );
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.option,
    required this.currency,
    required this.focusNode,
    required this.chosen,
    required this.exclusive,
    required this.showControl,
    required this.onTap,
  });

  final Option option;
  final Currency currency;
  final FocusNode? focusNode;
  final bool chosen;
  final bool exclusive;
  final bool showControl;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final color = !showControl || onTap != null
        ? AppColors.ink
        : AppColors.inkSoft;
    return MergeSemantics(
      child: Semantics(
        checked: showControl ? chosen : null,
        inMutuallyExclusiveGroup: showControl && exclusive ? true : null,
        enabled: showControl ? onTap != null : null,
        child: FocusRing(
          child: InkWell(
            focusNode: focusNode,
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: AppSizes.touch),
              color: chosen ? AppColors.selected : null,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  if (showControl) ...[
                    Icon(switch ((exclusive, chosen)) {
                      (true, true) => Icons.radio_button_checked,
                      (true, false) => Icons.radio_button_unchecked,
                      (false, true) => Icons.check_box,
                      (false, false) => Icons.check_box_outline_blank,
                    }, color: color),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        NameAndPrice(
                          name: option.name,
                          price: option.priceDeltaCents == 0
                              ? ''
                              : '+${currency.format(option.priceDeltaCents)}',
                          style: (chosen ? text.titleMedium : text.bodyLarge)
                              ?.copyWith(color: color),
                        ),
                        if (!option.isAvailable)
                          Text(
                            tr('Agotado', 'Sold out'),
                            style: text.titleSmall?.copyWith(
                              color: AppColors.danger,
                            ),
                          ),
                        if (option.allergens.isNotEmpty)
                          Text(
                            tr(
                              'Contiene: ${allergenNames(option.allergens)}',
                              'Contains: ${allergenNames(option.allergens)}',
                            ),
                            style: text.bodySmall,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Cuts the note at the limit of the API, which counts Unicode code points. Never
/// splits a visible character made of several, such as some emojis.
class NoteLengthFormatter extends TextInputFormatter {
  const NoteLengthFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    const max = CustomerController.maxNoteLength;
    if (newValue.text.runes.length <= max) return newValue;
    var count = 0;
    var end = 0;
    for (final character in newValue.text.characters) {
      count += character.runes.length;
      if (count > max) break;
      end += character.length;
    }
    return TextEditingValue(
      text: newValue.text.substring(0, end),
      selection: TextSelection.collapsed(
        offset: newValue.selection.end.clamp(0, end),
      ),
    );
  }
}
