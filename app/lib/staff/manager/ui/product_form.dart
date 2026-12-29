import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../shared/api_client.dart';
import '../../../shared/format.dart';
import '../../../shared/language.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets.dart';
import '../../actions.dart';
import '../../device.dart';
import '../../models.dart';
import '../../ui/edit_dialog.dart';
import '../../ui/parts.dart';
import '../currency_names.dart';
import '../manager_controller.dart';
import '../manager_models.dart';
import '../manager_place.dart';
import '../product_draft.dart';
import 'allergen_picker.dart';
import 'manager_parts.dart';
import 'menu_page.dart';

const maxDescription = 500;
const maxGroups = 10;
const maxOptions = 30;

/// Creates or edits a product with its options, all saved together.
class ProductPage extends StatefulWidget {
  const ProductPage({super.key, required this.manager, required this.device});

  final ManagerController manager;
  final Device device;

  @override
  State<ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends State<ProductPage> {
  late final ManagerPlace _place = widget.manager.place;

  /// Null until the menu arrives, or if there is no such product.
  ProductDraft? _draft;
  bool _checking = false;
  bool _sending = false;
  bool _saved = false;
  Exception? _problem;
  SaveConflict? _conflict;

  /// Changes when the draft is another one, to fill in the fields again.
  int _round = 0;

  /// Whether the last attempt to save was to go on with another one, and whether one
  /// has been saved like that.
  bool _another = false;
  bool _several = false;
  final _nameFocus = FocusNode();
  final _scroll = ScrollController();
  final _anchors = <String, GlobalKey>{};

  ManagerController get _manager => widget.manager;

  @override
  void initState() {
    super.initState();
    _manager.leaveCheck = _mayLeave;
  }

  @override
  void dispose() {
    _manager.dropLeaveCheck(_mayLeave);
    widget.device.warnBeforeClosing(false);
    _scroll.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  ProductDraft? _read(ManagedMenu menu) {
    if (_place.productId case final id?) {
      return switch (menu.product(id)) {
        (final section, final product) => ProductDraft.edit(
          section,
          product,
          menu.currency,
        ),
        null => null,
      };
    }
    return menu.section(_place.sectionId)?.isActive ?? false
        ? ProductDraft.create(
            sectionId: _place.sectionId,
            currency: menu.currency,
          )
        : null;
  }

  Future<bool> _mayLeave() async {
    if (_sending) return false;
    if (_saved || !(_draft?.isDirty ?? false)) return true;
    return askFirst(
      context,
      title: tr('¿Salir sin guardar?', 'Leave without saving?'),
      body: tr(
        'Perderás los cambios que has hecho en este producto.',
        'You will lose the changes you have made to this product.',
      ),
      yes: tr('Salir sin guardar', 'Leave without saving'),
      no: tr('Seguir editando', 'Keep editing'),
      danger: true,
    );
  }

  void _change(VoidCallback change) {
    setState(change);
    widget.device.warnBeforeClosing(_draft?.isDirty ?? false);
  }

  Future<void> _cancel() async {
    if (!await _mayLeave()) return;
    if (_several) _manager.showNextStep();
    _manager.go(ManagerPlace.menu(_draft?.sectionId ?? _place.sectionId));
  }

  /// The one the venue has now, if it is no longer that of what is being typed.
  Currency? get _newCurrency {
    final now = _manager.menu.data?.currency;
    return now == _draft?.currency ? null : now;
  }

  void _changeCurrency(Currency currency) => _change(() {
    _draft!.changeCurrency(currency);
    // It compares prices in two currencies. Saving finds it out again.
    _conflict = null;
    _problem = null;
    _round++;
    _anchors.clear();
  });

  void _scrollToTop() => unawaited(
    _scroll.animateTo(0, duration: _motion(context), curve: Curves.easeOut),
  );

  Future<void> _save({bool overwrite = false, bool another = false}) async {
    final draft = _draft;
    if (_sending || draft == null) return;
    // The notice at the top explains it.
    if (_newCurrency != null) return _scrollToTop();
    final problems = draft.problems;
    setState(() {
      _another = another;
      _checking = true;
      _problem = null;
    });
    if (problems.isNotEmpty) {
      _reveal(problems.keys.first);
      return;
    }
    setState(() => _sending = true);
    if (overwrite) draft.version = _conflict!.product.version;
    try {
      _conflict = await _manager.saveProduct(draft);
      _saved = _conflict == null;
    } on Exception catch (error) {
      _problem = error;
    }
    if (!mounted) return;
    setState(() => _sending = false);
    if (_saved) {
      _manager.actions.show(
        'product:${draft.id}',
        ActionNotice(
          kind: NoticeKind.done,
          title: LocalText(
            '${draft.name.trim()} guardado',
            '${draft.name.trim()} saved',
          ),
        ),
      );
      if (another) {
        _startAnother(draft);
      } else {
        _manager
          ..showNextStep()
          ..go(ManagerPlace.menu(draft.sectionId));
      }
    } else if (_conflict != null || _newCurrency != null) {
      _scrollToTop();
    }
  }

  /// The form again, empty but for what is usually the same.
  void _startAnother(ProductDraft previous) {
    _change(() {
      _draft = ProductDraft.after(previous);
      _saved = false;
      _several = true;
      _checking = false;
      _round++;
      _anchors.clear();
    });
    _scroll.jumpTo(0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _nameFocus.requestFocus();
    });
  }

  static Duration _motion(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? const Duration(milliseconds: 1)
      : const Duration(milliseconds: 200);

  void _reveal(String field) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _anchors[field]?.currentContext;
      if (target == null || !target.mounted) return;
      _focusFirst(target);
      // To the top: it may be taller than the screen.
      Scrollable.ensureVisible(target, duration: _motion(target));
    });
  }

  /// So that whoever uses the keyboard goes straight to what is wrong.
  static void _focusFirst(BuildContext target) {
    for (final node in FocusScope.of(target).traversalDescendants) {
      var inside = false;
      node.context?.visitAncestorElements((element) {
        inside = element == target;
        return !inside;
      });
      if (inside) return node.requestFocus();
    }
  }

  void _discardMine() {
    final SaveConflict(:section, :product) = _conflict!;
    _change(() {
      _draft = ProductDraft.edit(
        section,
        product,
        _manager.menu.data!.currency,
      );
      _conflict = null;
      _problem = null;
      _checking = false;
      _round++;
      // Their keys would carry the old texts over.
      _anchors.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final menu = _manager.menu.data;
    final draft = _draft ??= menu == null ? null : _read(menu);
    void back() => unawaited(_cancel());
    if (menu == null || draft == null) {
      return ManagerScaffold(
        title: tr('Producto', 'Product'),
        back: (
          label: tr('Volver a la carta', 'Back to the menu'),
          go: back,
          always: true,
        ),
        children: [
          Loaded(
            loader: _manager.menu,
            what: tr('el producto', 'the product'),
            builder: (_) => Notice(
              tone: Tone.info,
              icon: Icons.search_off,
              title: tr(
                'No encontramos este producto',
                'We cannot find this product',
              ),
              body: tr(
                'Vuelve a la carta para ver cómo está ahora.',
                'Go back to the menu to see how it is now.',
              ),
            ),
          ),
        ],
      );
    }
    final errors = _checking ? draft.problems : const <String, String>{};
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(
      builder: (context, constraints) {
        final buttons = _buttons(
          errors.length,
          // On a phone, the link at the top is enough: they would take two lines.
          canCancel: !draft.isNew || constraints.maxWidth >= 560 * scale,
        );
        // Always at hand, unless there would be no room left for the form.
        final fixed = constraints.maxHeight > 320 * scale;
        final wide = constraints.maxWidth >= 1000 * scale;
        final basics = _basics(menu, draft, errors);
        final allergens = _allergens(draft, errors);
        final options = _options(draft, errors);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Each part is gone through with the keyboard to its end, wherever it is
            // scrolled to.
            Expanded(
              child: FocusTraversalGroup(
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: wide ? 1400 : 720),
                      child: Column(
                        key: ValueKey(_round),
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          BackLink(
                            label: tr('Volver a la carta', 'Back to the menu'),
                            onPressed: back,
                          ),
                          Heading.page(
                            _place.productId == null
                                ? tr('Crear producto', 'Create product')
                                : tr('Editar producto', 'Edit product'),
                          ),
                          const SizedBox(height: 18),
                          if (_newCurrency case final currency?) ...[
                            _CurrencyNotice(
                              typed: draft.currency,
                              now: currency,
                              onChange: _sending
                                  ? null
                                  : () => _changeCurrency(currency),
                            ),
                            const SizedBox(height: 20),
                          ],
                          if (_conflict case final conflict?) ...[
                            _ConflictNotice(
                              conflict: conflict,
                              onOverwrite: _sending
                                  ? null
                                  : () => _save(overwrite: true),
                              onDiscard: _sending ? null : _discardMine,
                            ),
                            const SizedBox(height: 20),
                          ],
                          if (wide)
                            // All that is mandatory fits on a laptop without scrolling.
                            TwoColumns(
                              first: basics,
                              second: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  allergens,
                                  const SizedBox(height: 32),
                                  options,
                                ],
                              ),
                              gap: 40,
                            )
                          else ...[
                            basics,
                            const SizedBox(height: 24),
                            allergens,
                            const SizedBox(height: 32),
                            options,
                          ],
                          if (!fixed) ...[const SizedBox(height: 20), buttons],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (fixed)
              FocusTraversalGroup(
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    color: AppColors.paper,
                    border: Border(top: BorderSide(color: AppColors.line)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: buttons,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// Only for a new product, and until there is something else to solve.
  bool get _offersAnother =>
      _place.productId == null &&
      _conflict == null &&
      _problem is! ApiUnavailable;

  Widget _buttons(int errors, {required bool canCancel}) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (_problem case final problem? when _newCurrency == null) ...[
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ManagerProblem(problem),
        ),
        const SizedBox(height: 8),
      ] else if (errors > 0) ...[
        FieldError(
          errors == 1
              ? tr('Revisa 1 dato', '1 field needs checking')
              : tr('Revisa $errors datos', '$errors fields need checking'),
        ),
        const SizedBox(height: 8),
      ],
      Wrap(
        spacing: 12,
        runSpacing: 8,
        children: [
          FilledButton(
            onPressed: _sending
                ? null
                : () => _save(
                    overwrite: _conflict != null,
                    another: _problem is ApiUnavailable && _another,
                  ),
            style: _conflict == null ? null : dangerButton,
            child: Text(
              _sending
                  ? tr('Guardando…', 'Saving…')
                  : _conflict != null
                  ? tr('Guardar lo mío encima', 'Overwrite with mine')
                  : _problem is ApiUnavailable
                  ? tr('Reintentar', 'Try again')
                  : tr('Guardar', 'Save'),
            ),
          ),
          if (_offersAnother)
            OutlinedButton(
              onPressed: _sending ? null : () => _save(another: true),
              child: Text(
                tr('Guardar y crear otro', 'Save and create another'),
              ),
            ),
          if (canCancel)
            TextButton(
              onPressed: _sending ? null : _cancel,
              child: Text(
                _several && !(_draft?.isDirty ?? false)
                    ? tr('Terminar', 'Finish')
                    : tr('Cancelar', 'Cancel'),
              ),
            ),
        ],
      ),
    ],
  );

  Key _anchor(String field) => _anchors[field] ??= GlobalKey();

  Widget _text(
    String field,
    String label,
    String value,
    ValueChanged<String> onChanged, {
    Map<String, String> errors = const {},
    String? help,
    String? hint,
    int? maxLength,
    int maxLines = 1,
    Currency? price,
    FocusNode? focusNode,
    bool autofocus = false,
  }) => KeyedSubtree(
    key: _anchor(field),
    child: TextFormField(
      initialValue: value,
      focusNode: focusNode,
      autofocus: autofocus,
      onChanged: (text) => _change(() => onChanged(text)),
      maxLength: maxLength,
      minLines: 1,
      maxLines: maxLines,
      keyboardType: price != null
          ? TextInputType.numberWithOptions(decimal: !price.wholeOnly)
          : maxLines > 1
          ? TextInputType.multiline
          : TextInputType.text,
      textCapitalization: price != null
          ? TextCapitalization.none
          : TextCapitalization.sentences,
      textInputAction: maxLines > 1 ? null : TextInputAction.next,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: help,
        helperMaxLines: 3,
        errorText: errors[field],
        errorMaxLines: 3,
        counterText: '',
        prefixText: price == null || price.prefix.isEmpty ? null : price.prefix,
        suffixText: price == null || price.suffix.isEmpty
            ? null
            : price.suffix.trim(),
      ),
    ),
  );

  /// What the typed price will be, once it is one.
  static String? _priceHelp(Currency currency, String typed) =>
      typed.trim().isEmpty || priceProblem(currency, typed) != null
      ? null
      : tr(
          'Se guardará como ${currency.format(currency.parse(typed)!)}',
          'It will be saved as ${currency.format(currency.parse(typed)!)}',
        );

  Widget _basics(
    ManagedMenu menu,
    ProductDraft draft,
    Map<String, String> errors,
  ) {
    const gap = SizedBox(height: 18);
    // A product can stay in a retired section, but not enter one.
    final current = menu.product(draft.id)?.$1.id;
    final sections = [
      for (final section in menu.sections)
        if (section.isActive || section.id == current) section,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _text(
          'name',
          tr('Nombre', 'Name'),
          draft.name,
          (value) => draft.name = value,
          errors: errors,
          maxLength: maxMenuName,
          focusNode: _nameFocus,
          autofocus: _place.productId == null,
        ),
        gap,
        _text(
          'price',
          tr('Precio, con impuestos', 'Price, including taxes'),
          draft.price,
          (value) => draft.price = value,
          errors: errors,
          hint: priceExample(draft.currency),
          help: _priceHelp(draft.currency, draft.price),
          price: draft.currency,
        ),
        gap,
        _text(
          'description',
          tr('Descripción (opcional)', 'Description (optional)'),
          draft.description,
          (value) => draft.description = value,
          help: tr(
            'Ingredientes, tamaño o lo que ayude a elegir. La foto y los '
                'textos en inglés se añaden después, desde la carta.',
            'Ingredients, size or anything that helps to choose. The photo and English texts are added later, from the menu.',
          ),
          maxLength: maxDescription,
          maxLines: 5,
        ),
        gap,
        KeyedSubtree(
          key: _anchor('section'),
          child: DropdownButtonFormField<String>(
            initialValue:
                sections.any((section) => section.id == draft.sectionId)
                ? draft.sectionId
                : null,
            isExpanded: true,
            dropdownColor: AppColors.paper,
            items: [
              for (final section in sections)
                DropdownMenuItem(value: section.id, child: Text(section.name)),
            ],
            onChanged: (id) => _change(() => draft.sectionId = id),
            decoration: InputDecoration(
              labelText: tr('Sección', 'Section'),
              errorText: errors['section'],
            ),
          ),
        ),
        const SizedBox(height: 24),
        LabeledGroup(
          key: _anchor('category'),
          label: tr('Qué es', 'What it is'),
          error: errors['category'],
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final category in ProductCategory.values)
                PickButton(
                  label: category.label,
                  single: true,
                  picked: draft.category == category,
                  onPressed: () =>
                      _change(() => draft.chooseCategory(category)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        LabeledGroup(
          key: _anchor('station'),
          label: tr('Dónde se prepara', 'Where it is prepared'),
          help: tr(
            'El pedido aparecerá en esa pantalla.',
            'The order will appear on that screen.',
          ),
          error: errors['station'],
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final station in Station.values)
                PickButton(
                  label: station.label,
                  single: true,
                  picked: draft.station == station,
                  onPressed: () => _change(() => draft.chooseStation(station)),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _allergens(
    ProductDraft draft,
    Map<String, String> errors,
  ) => LabeledGroup(
    key: _anchor('allergens'),
    label: tr('Alérgenos', 'Allergens'),
    help: tr(
      'Es obligatorio por ley. Marca todos los que tenga el producto, '
          'sin contar los que añadan sus opciones. Si tienes dudas, mira la '
          'etiqueta o pregunta en cocina.',
      'Required by law. Select all those the product has, not counting those added by its options. If in doubt, check the label or ask in the kitchen.',
    ),
    error: errors['allergens'],
    child: AllergenPicker(
      value: draft.allergens,
      none: tr('No tiene ninguno', 'It has none'),
      onChanged: (value) => _change(() => draft.allergens = value),
    ),
  );

  Widget _options(ProductDraft draft, Map<String, String> errors) {
    final groups = draft.groups;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Heading(tr('Opciones', 'Options')),
        const SizedBox(height: 4),
        Text(
          tr(
            'Lo que el cliente elige al pedirlo: el tipo de café, el punto de la '
                'carne, los extras… Si no hay nada que elegir, déjalo vacío.',
            'What the customer chooses when ordering: the type of coffee, how the meat is cooked, the extras… If there is nothing to choose, leave it empty.',
          ),
        ),
        for (final (index, group) in groups.indexed) ...[
          const SizedBox(height: 16),
          ManagerCard(
            key: ValueKey(group.id),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _group(draft, group, index, errors),
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (groups.length < maxGroups)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => _change(() => groups.add(GroupDraft())),
              icon: const Icon(Icons.add),
              label: Text(
                groups.isEmpty
                    ? tr('Añadir opciones', 'Add options')
                    : tr('Añadir otro grupo', 'Add another group'),
              ),
            ),
          )
        else
          Text(
            tr(
              'Puede haber hasta $maxGroups grupos.',
              'There can be up to $maxGroups groups.',
            ),
          ),
      ],
    );
  }

  List<Widget> _group(
    ProductDraft draft,
    GroupDraft group,
    int index,
    Map<String, String> errors,
  ) {
    final text = Theme.of(context).textTheme;
    final name = group.name.trim().isEmpty
        ? tr('grupo ${index + 1}', 'group ${index + 1}')
        : group.name.trim();
    final optionsError = errors['options:${group.id}'];
    return [
      Row(
        children: [
          Expanded(
            child: Heading(
              tr('Grupo ${index + 1}', 'Group ${index + 1}'),
              style: text.titleMedium,
            ),
          ),
          _MoveButtons(
            name: name,
            index: index,
            count: draft.groups.length,
            onMove: (to) => _change(
              () => draft.groups.insert(to, draft.groups.removeAt(index)),
            ),
          ),
          IconButton(
            onPressed: () => _removeGroup(draft, group, name),
            tooltip: tr('Quitar $name', 'Remove $name'),
            color: AppColors.danger,
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      const SizedBox(height: 10),
      _text(
        'group:${group.id}',
        tr('Nombre del grupo', 'Name of the group'),
        group.name,
        (value) => group.name = value,
        errors: errors,
        hint: tr('Tipo, Punto, Extras…', 'Type, Doneness, Extras…'),
        maxLength: maxMenuName,
      ),
      const SizedBox(height: 16),
      LabeledGroup(
        label: tr('¿Hay que elegir?', 'Is a choice required?'),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            PickButton(
              label: tr('Obligatorio', 'Required'),
              single: true,
              picked: group.minChoices > 0,
              onPressed: () => _change(() {
                if (group.minChoices == 0) group.minChoices = 1;
              }),
            ),
            PickButton(
              label: tr('Opcional', 'Optional'),
              single: true,
              picked: group.minChoices == 0,
              onPressed: () => _change(() => group.minChoices = 0),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      _Stepper(
        label: tr('Cuántas como máximo', 'Maximum number'),
        value: group.maxChoices,
        most: group.options.isEmpty ? 1 : group.options.length,
        onChanged: (value) => _change(() {
          group.maxChoices = value;
          group.minChoices = group.minChoices.clamp(0, value);
        }),
      ),
      if (group.minChoices > 0 && group.maxChoices > 1)
        _Stepper(
          label: tr('Cuántas como mínimo', 'Minimum number'),
          value: group.minChoices,
          most: group.maxChoices,
          onChanged: (value) => _change(() => group.minChoices = value),
        ),
      Text(
        tr(
          'El cliente verá: «${choiceRule(group.minChoices, group.maxChoices)}»',
          'The customer will see: “${choiceRule(group.minChoices, group.maxChoices)}”',
        ),
        style: text.bodySmall,
      ),
      for (final (position, option) in group.options.indexed) ...[
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 14),
          child: Divider(),
        ),
        KeyedSubtree(
          key: ValueKey(option.id),
          child: _option(draft.currency, group, option, position, errors),
        ),
      ],
      const SizedBox(height: 14),
      KeyedSubtree(
        key: _anchor('options:${group.id}'),
        child: optionsError == null
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: FieldError(optionsError),
              ),
      ),
      if (group.options.length < maxOptions)
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => _change(() => group.options.add(OptionDraft())),
            icon: const Icon(Icons.add),
            label: Text(tr('Añadir opción', 'Add option')),
          ),
        ),
    ];
  }

  Future<void> _removeGroup(
    ProductDraft draft,
    GroupDraft group,
    String name,
  ) async {
    final options = group.options
        .where((option) => option.name.trim().isNotEmpty)
        .length;
    if (options > 0 &&
        !await askFirst(
          context,
          title: tr('¿Quitar $name?', 'Remove $name?'),
          body: options == 1
              ? tr(
                  'Se quitará con su opción.',
                  'It will be removed with its option.',
                )
              : tr(
                  'Se quitará con sus $options opciones.',
                  'It will be removed with its $options options.',
                ),
          yes: tr('Quitar grupo', 'Remove group'),
          danger: true,
        )) {
      return;
    }
    if (mounted) _change(() => draft.groups.remove(group));
  }

  Widget _option(
    Currency currency,
    GroupDraft group,
    OptionDraft option,
    int position,
    Map<String, String> errors,
  ) {
    final name = option.name.trim().isEmpty
        ? tr('opción ${position + 1}', 'option ${position + 1}')
        : option.name.trim();
    final nameField = _text(
      'option:${option.id}',
      tr('Opción ${position + 1}', 'Option ${position + 1}'),
      option.name,
      (value) => option.name = value,
      errors: errors,
      maxLength: maxMenuName,
    );
    final priceField = _text(
      'optionPrice:${option.id}',
      tr('Suplemento', 'Extra charge'),
      option.price,
      (value) => option.price = value,
      errors: errors,
      hint: '0',
      help: _priceHelp(currency, option.price),
      price: currency,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) =>
              constraints.maxWidth >=
                  420 * MediaQuery.textScalerOf(context).scale(1)
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 2, child: nameField),
                    const SizedBox(width: 12),
                    Expanded(child: priceField),
                  ],
                )
              : Column(
                  children: [nameField, const SizedBox(height: 12), priceField],
                ),
        ),
        const SizedBox(height: 8),
        OptionAllergens(
          key: _anchor('optionAllergens:${option.id}'),
          name: name,
          value: option.allergens,
          error: errors['optionAllergens:${option.id}'],
          onChanged: (value) => _change(() => option.allergens = value),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            _MoveButtons(
              name: name,
              index: position,
              count: group.options.length,
              onMove: (to) => _change(
                () =>
                    group.options.insert(to, group.options.removeAt(position)),
              ),
            ),
            IconButton(
              onPressed: () => _change(() => group.removeOption(option)),
              tooltip: tr('Quitar $name', 'Remove $name'),
              color: AppColors.danger,
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
      ],
    );
  }
}

class _MoveButtons extends StatelessWidget {
  const _MoveButtons({
    required this.name,
    required this.index,
    required this.count,
    required this.onMove,
  });

  final String name;
  final int index;
  final int count;
  final ValueChanged<int> onMove;

  @override
  Widget build(BuildContext context) => count < 2
      ? const SizedBox.shrink()
      : Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              onPressed: index == 0 ? null : () => onMove(index - 1),
              tooltip: tr('Subir $name', 'Move $name up'),
              icon: const Icon(Icons.arrow_upward),
            ),
            IconButton(
              onPressed: index == count - 1 ? null : () => onMove(index + 1),
              tooltip: tr('Bajar $name', 'Move $name down'),
              icon: const Icon(Icons.arrow_downward),
            ),
          ],
        );
}

/// A small number, from one up, changed one by one.
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.most,
    required this.onChanged,
  });

  final String label;
  final int value;
  final int most;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text('$label:'),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            onPressed: value > 1 ? () => onChanged(value - 1) : null,
            tooltip: tr('$label: menos', '$label: less'),
            icon: const Icon(Icons.remove_circle_outline),
          ),
          Semantics(
            liveRegion: true,
            child: Text(
              '$value',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          IconButton(
            onPressed: value < most ? () => onChanged(value + 1) : null,
            tooltip: tr('$label: más', '$label: more'),
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      ),
    ],
  );
}

/// The venue has another currency since these prices were typed. They are never taken
/// for prices in the new one without saying so.
class _CurrencyNotice extends StatelessWidget {
  const _CurrencyNotice({
    required this.typed,
    required this.now,
    required this.onChange,
  });

  final Currency typed;
  final Currency now;
  final VoidCallback? onChange;

  @override
  Widget build(BuildContext context) => Notice(
    tone: Tone.waiting,
    icon: Icons.payments_outlined,
    title: tr(
      'La divisa del local ha cambiado',
      'The currency of the venue has changed',
    ),
    body: tr(
      'Ahora es ${currencyInText(now)}. Lo que has escrito sigue aquí y todavía no '
          'se ha guardado, pero sus precios están en ${currencyInText(typed)}. Si '
          'sigues, se queda el mismo número sin convertir: revísalos antes de '
          'guardar.',
      'It is now ${currencyInText(now)}. What you typed is still here and has not been saved yet, but its prices are in ${currencyInText(typed)}. If you continue, the numbers stay the same, without converting them: check them before saving.',
    ),
    actions: [
      FilledButton(
        onPressed: onChange,
        child: Text(tr('Seguir en ${now.code}', 'Continue in ${now.code}')),
      ),
    ],
  );
}

/// Somebody else saved it meanwhile. Nothing is lost on either side until the
/// person decides.
class _ConflictNotice extends StatelessWidget {
  const _ConflictNotice({
    required this.conflict,
    required this.onOverwrite,
    required this.onDiscard,
  });

  final SaveConflict conflict;
  final VoidCallback? onOverwrite;
  final VoidCallback? onDiscard;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Notice(
          tone: Tone.waiting,
          icon: Icons.people_outline,
          title: tr(
            'Otra persona lo ha guardado antes',
            'Someone else saved it first',
          ),
          body: tr(
            'Lo que has escrito sigue aquí y todavía no se ha guardado. Mira '
                'en qué se diferencia de lo que hay ahora. Si guardas lo tuyo '
                'encima, se pierde lo que cambió la otra persona.',
            'What you typed is still here and has not been saved yet. See how it differs from what there is now. If you overwrite it with yours, what the other person changed is lost.',
          ),
        ),
        const SizedBox(height: 12),
        Sheet(
          children: [
            for (final difference in conflict.differences)
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(difference.field.shown, style: text.titleSmall),
                    const SizedBox(height: 4),
                    Text(
                      tr(
                        'Guardado ahora: ${difference.saved.shown}',
                        'Saved now: ${difference.saved.shown}',
                      ),
                    ),
                    Text(
                      tr(
                        'Lo tuyo: ${difference.mine.shown}',
                        'Yours: ${difference.mine.shown}',
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: onOverwrite,
              style: dangerButton,
              child: Text(tr('Guardar lo mío encima', 'Overwrite with mine')),
            ),
            OutlinedButton(
              onPressed: onDiscard,
              child: Text(tr('Descartar lo mío', 'Discard mine')),
            ),
          ],
        ),
      ],
    );
  }
}
