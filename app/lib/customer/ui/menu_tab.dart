import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/photo.dart';
import '../../shared/theme.dart';
import '../customer_controller.dart';
import '../format.dart';
import '../menu.dart';
import 'product_page.dart';
import 'widgets.dart';
import '../../shared/language.dart';

class MenuTab extends StatefulWidget {
  const MenuTab({
    super.key,
    required this.controller,
    required this.onOpenCart,
  });

  final CustomerController controller;
  final VoidCallback onOpenCart;

  /// While an order is on its way the cart cannot be changed, and the status of
  /// that order takes this place.
  static bool showsCartBar(CustomerController controller) =>
      controller.cartUnits > 0 && !controller.cartLocked;

  @override
  State<MenuTab> createState() => _MenuTabState();
}

class _MenuTabState extends State<MenuTab> {
  static const _scrollTime = Duration(milliseconds: 280);
  static const _addedTime = Duration(seconds: 2);

  final _scroll = ScrollController();
  final _sectionKeys = <String, GlobalKey>{};
  final _indexKeys = <String, GlobalKey>{};

  /// Null until one is chosen: then it is the first one.
  ProductKind? _chosenKind;

  /// Null until the first scroll or tap: then it is the first one.
  String? _currentSection;

  /// Counts taps on the index, to tell the last one from those it interrupts.
  int _jumps = 0;
  bool _jumping = false;

  /// Something has just been added: the cart bar shows it for a moment.
  bool _justAdded = false;
  Timer? _addedTimer;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_followScroll);
  }

  @override
  void dispose() {
    _addedTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Duration get _duration =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : _scrollTime;

  ProductKind? get _kind {
    final kinds = widget.controller.menu?.byKind.keys ?? const [];
    return kinds.contains(_chosenKind) ? _chosenKind : kinds.firstOrNull;
  }

  /// Those of the chosen kind, which are the only ones on screen.
  List<MenuSection> get _sections =>
      widget.controller.menu?.byKind[_kind] ?? const [];

  void _chooseKind(ProductKind kind) {
    if (kind == _kind) return;
    _jumps++;
    _jumping = false;
    setState(() {
      _chosenKind = kind;
      _currentSection = null;
    });
    _scroll.jumpTo(0);
  }

  Future<void> _goTo(String sectionId) async {
    final target = _sectionKeys[sectionId]?.currentContext;
    if (target == null) return;
    // The chosen one stays marked even if the menu ends before it reaches the
    // top, until the customer scrolls again.
    final jump = ++_jumps;
    _jumping = true;
    _setCurrent(sectionId);
    await Scrollable.ensureVisible(
      target,
      duration: _duration,
      curve: Curves.easeOutCubic,
    );
    if (jump == _jumps) _jumping = false;
  }

  void _followScroll() {
    if (_jumping) return;
    final sections = _sections;
    if (sections.isEmpty) return;
    final position = _scroll.position;
    var current = sections.first.id;
    if (position.maxScrollExtent > 0 && position.extentAfter < 1) {
      // A short last section never reaches the top.
      current = sections.last.id;
    } else {
      final line = position.pixels + position.viewportDimension * 0.3;
      for (final section in sections) {
        final box = _sectionKeys[section.id]?.currentContext
            ?.findRenderObject();
        if (box == null) continue;
        final top = RenderAbstractViewport.of(box).getOffsetToReveal(box, 0);
        if (top.offset <= line) current = section.id;
      }
    }
    _setCurrent(current);
  }

  void _setCurrent(String sectionId) {
    if (sectionId == _currentSection) return;
    setState(() => _currentSection = sectionId);
    final target = _indexKeys[sectionId]?.currentContext;
    if (target == null) return;
    unawaited(
      Scrollable.ensureVisible(
        target,
        alignment: 0.5,
        duration: _duration,
        curve: Curves.easeOutCubic,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final menu = widget.controller.menu!;
    final text = Theme.of(context).textTheme;
    final sections = _sections;
    return Column(
      children: [
        if (menu.byKind.length > 1) _kinds(menu.byKind.keys),
        if (sections.length > 1) _sectionIndex(sections, text),
        Expanded(
          child: SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(12, 20, 12, 32),
            child: ContentWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Heading.page(menu.merchantName),
                  const SizedBox(height: 2),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        widget.controller.tableLabel,
                        style: text.titleMedium,
                      ),
                      LanguageButton(onChosen: widget.controller.saveLanguage),
                    ],
                  ),
                  if (sections.isNotEmpty)
                    if (currencyNote(menu.currency) case final note?)
                      Text(note, style: text.bodySmall),
                  const SizedBox(height: 16),
                  if (!menu.acceptingOrders) ...[
                    _NotAccepting(controller: widget.controller),
                    const SizedBox(height: 12),
                  ],
                  Notice(
                    tone: Tone.info,
                    icon: Icons.info_outline,
                    title: tr('Alergias', 'Allergies'),
                    body: allergyAdvice,
                  ),
                  if (sections.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 24),
                      child: Text(
                        tr(
                          'La carta está vacía ahora mismo. Pregunta a un '
                              'camarero.',
                          'The menu is empty right now. Please ask a waiter.',
                        ),
                        style: text.bodyLarge,
                      ),
                    ),
                  for (final section in sections)
                    Padding(
                      key: _sectionKeys.putIfAbsent(section.id, GlobalKey.new),
                      padding: const EdgeInsets.only(top: 28),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Heading(section.name),
                          const SizedBox(height: 10),
                          Sheet(
                            children: [
                              for (final product in section.products)
                                _ProductRow(
                                  product: product,
                                  currency: menu.currency,
                                  acceptingOrders: menu.acceptingOrders,
                                  onTap: () => _openProduct(product),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (MenuTab.showsCartBar(widget.controller)) _cartBar(),
      ],
    );
  }

  Widget _kinds(Iterable<ProductKind> kinds) => ColoredBox(
    color: AppColors.paper,
    child: ContentWidth(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
        child: Row(
          spacing: 8,
          children: [
            for (final kind in kinds)
              Expanded(
                child: MergeSemantics(
                  child: Semantics(
                    selected: kind == _kind,
                    child: kind == _kind
                        ? FilledButton(
                            onPressed: () => _chooseKind(kind),
                            child: Text(kind.label),
                          )
                        : OutlinedButton(
                            onPressed: () => _chooseKind(kind),
                            child: Text(kind.label),
                          ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );

  Widget _sectionIndex(List<MenuSection> sections, TextTheme text) {
    final current = sections.any((s) => s.id == _currentSection)
        ? _currentSection
        : sections.first.id;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AppColors.paper,
        border: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      child: ContentWidth(
        child: SingleChildScrollView(
          // Another kind starts from its first section.
          key: ValueKey(_kind),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              for (final section in sections)
                MergeSemantics(
                  key: _indexKeys.putIfAbsent(section.id, GlobalKey.new),
                  child: Semantics(
                    selected: section.id == current,
                    child: DecoratedBox(
                      position: DecorationPosition.foreground,
                      // A thick line, not only a colour.
                      decoration: BoxDecoration(
                        border: section.id == current
                            ? const Border(
                                bottom: BorderSide(
                                  color: AppColors.accent,
                                  width: 4,
                                ),
                              )
                            : null,
                      ),
                      child: TextButton(
                        onPressed: () => _goTo(section.id),
                        child: Text(
                          section.name,
                          style: text.titleSmall?.copyWith(
                            color: section.id == current
                                ? AppColors.accent
                                : AppColors.inkSoft,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cartBar() {
    final controller = widget.controller;
    final units = controller.cartUnits;
    final total = controller.cartCurrency.format(controller.cartTotalCents);
    return BottomAction(
      icon: _justAdded ? Icons.check_circle : Icons.shopping_basket_outlined,
      label: tr(
        'Ver cuenta · $units · $total',
        'View basket · $units · $total',
      ),
      semanticsLabel: tr(
        'Ver cuenta, ${unitsText(units)}, $total',
        'View basket, ${unitsText(units)}, $total',
      ),
      onPressed: widget.onOpenCart,
    );
  }

  Future<void> _openProduct(Product product) async {
    final added = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            ProductPage(controller: widget.controller, product: product),
      ),
    );
    if (added != true || !mounted) return;
    _addedTimer?.cancel();
    _addedTimer = Timer(_addedTime, () => setState(() => _justAdded = false));
    setState(() => _justAdded = true);
    // The bar changes in silence for whoever cannot see it.
    unawaited(
      SemanticsService.sendAnnouncement(
        View.of(context),
        tr(
          '${product.name}: añadido a la cuenta. '
              'Llevas ${unitsText(widget.controller.cartUnits)}, '
              '${widget.controller.cartCurrency.format(widget.controller.cartTotalCents)}.',
          '${product.name}: added to your basket. You have ${unitsText(widget.controller.cartUnits)}, ${widget.controller.cartCurrency.format(widget.controller.cartTotalCents)}.',
        ),
        TextDirection.ltr,
      ),
    );
  }
}

class _NotAccepting extends StatelessWidget {
  const _NotAccepting({required this.controller});

  final CustomerController controller;

  @override
  Widget build(BuildContext context) => Notice(
    tone: Tone.waiting,
    icon: Icons.record_voice_over_outlined,
    title: tr(
      'Ahora no se puede pedir desde el móvil',
      'You cannot order from your phone right now',
    ),
    body: switch (controller.menu?.ordersPausedUntil) {
      null => tr(
        'Puedes ver la carta y pedir directamente a un camarero.',
        'You can see the menu and order from a waiter.',
      ),
      final until => tr(
        'El local ha pausado los pedidos hasta las ${formatTime(until)}. '
            'Mientras, puedes ver la carta.',
        'Orders are paused until ${formatTime(until)}. Meanwhile, you can see the menu.',
      ),
    },
    actions: [
      OutlinedButton(
        onPressed: controller.loadingMenu
            ? null
            : () => controller.loadMenu(fresh: true),
        child: Text(
          controller.loadingMenu
              ? tr('Comprobando…', 'Checking…')
              : tr('Comprobar', 'Check again'),
        ),
      ),
    ],
  );
}

class _ProductRow extends StatelessWidget {
  const _ProductRow({
    required this.product,
    required this.currency,
    required this.acceptingOrders,
    required this.onTap,
  });

  final Product product;
  final Currency currency;
  final bool acceptingOrders;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final soldOut = !product.canBeOrdered;
    final allergens = allergenText(
      own: product.allergens.toSet(),
      others: product.allergensOtherOptionsAdd(const {}),
      decided: false,
    );
    final allergenStyle = text.bodySmall?.copyWith(color: AppColors.ink);
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: FocusRing(
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        NameAndPrice(
                          name: product.name,
                          price: currency.format(product.priceCents),
                          style: text.titleMedium?.copyWith(
                            color: soldOut ? AppColors.inkSoft : null,
                          ),
                        ),
                        if (soldOut)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Text(
                              tr('Agotado', 'Sold out'),
                              style: text.titleSmall?.copyWith(
                                color: AppColors.danger,
                              ),
                            ),
                          ),
                        if (product.description case final description?)
                          Text(description, style: text.bodyMedium),
                        const SizedBox(height: 2),
                        Text(allergens.main, style: allergenStyle),
                        if (allergens.more case final more?)
                          Text(more, style: allergenStyle),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    spacing: 8,
                    children: [
                      if (product.photoId case final photo?)
                        ProductPhoto(
                          photo,
                          key: ValueKey(photo),
                          width: 88,
                          height: 88,
                        ),
                      ExcludeSemantics(
                        child: Icon(
                          acceptingOrders && !soldOut
                              ? Icons.add_circle_outline
                              : Icons.chevron_right,
                          size: 28,
                          color: soldOut ? AppColors.inkSoft : AppColors.ink,
                        ),
                      ),
                    ],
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
