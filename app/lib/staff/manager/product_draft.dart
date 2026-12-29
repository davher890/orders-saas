import 'dart:convert';

import '../../shared/allergens.dart';
import '../../shared/format.dart';
import '../../shared/ids.dart';
import '../../shared/language.dart';
import '../models.dart';
import 'manager_models.dart';

/// The most the dearest unit of a product can cost: what fits in the database.
const _maxUnitCents = 2147483647;

/// A price as it is typed in [currency].
String priceExample(Currency currency) => currency.number(switch (currency) {
  Currency.eur || Currency.usd || Currency.pen => 250,
  Currency.mxn => 4550,
  Currency.ars => 450050,
  Currency.clp || Currency.cop => 1250000,
});

/// What is wrong with a price as [typed]. Null if nothing is.
String? priceProblem(Currency currency, String typed) {
  final cents = currency.parse(typed);
  return currency.refusesDecimalsOf(typed)
      ? tr(
          'En ${currency.code} los precios van sin decimales. Por ejemplo, '
              '${priceExample(currency)}',
          'Prices in ${currency.code} have no decimals. For example, ${priceExample(currency)}',
        )
      : cents == null
      ? tr(
          'Escribe un precio, por ejemplo ${priceExample(currency)}',
          'Enter a price, for example ${priceExample(currency)}',
        )
      : cents > currency.maxPriceCents
      ? tr(
          'El máximo es ${currency.format(currency.maxPriceCents)}',
          'The maximum is ${currency.format(currency.maxPriceCents)}',
        )
      : null;
}

/// [typed] in one currency, as the same number is typed in another. What is not a
/// price stays as it is.
String _retyped(String typed, Currency from, Currency to) =>
    switch (from.parse(typed)) {
      null => typed,
      final cents => to.number(cents),
    };

String describeAllergens(Set<String>? allergens, {required String none}) =>
    allergens == null
    ? tr('Sin indicar', 'Not specified')
    : allergens.isEmpty
    ? none
    : allergenNames(allergens);

class OptionDraft {
  OptionDraft() : id = newUuid(), name = '', price = '', allergens = null;

  OptionDraft.of(MenuOption option, Currency currency)
    : id = option.id,
      name = option.name,
      price = option.priceDeltaCents == 0
          ? ''
          : currency.number(option.priceDeltaCents),
      allergens = option.allergens;

  final String id;
  String name;

  /// What it adds to the price, as typed. Empty is nothing.
  String price;

  /// Null until somebody has said it. Empty means that it adds none.
  Set<String>? allergens;

  int? priceIn(Currency currency) =>
      price.trim().isEmpty ? 0 : currency.parse(price);

  Json toJson(Currency currency) => {
    'id': id,
    'name': name.trim(),
    'price_delta_cents': priceIn(currency) ?? 0,
    'allergens': _sorted(allergens),
  };
}

class GroupDraft {
  GroupDraft()
    : id = newUuid(),
      name = '',
      minChoices = 1,
      maxChoices = 1,
      options = [OptionDraft(), OptionDraft()];

  GroupDraft.of(OptionGroup group, Currency currency)
    : id = group.id,
      name = group.name,
      minChoices = group.minChoices,
      maxChoices = group.maxChoices,
      options = [
        for (final option in group.options) OptionDraft.of(option, currency),
      ];

  final String id;
  String name;
  int minChoices;
  int maxChoices;
  final List<OptionDraft> options;

  /// Nobody could choose more than what there is.
  void removeOption(OptionDraft option) {
    options.remove(option);
    maxChoices = maxChoices.clamp(1, options.isEmpty ? 1 : options.length);
    minChoices = minChoices.clamp(0, maxChoices);
  }

  /// What the dearest options that can be chosen together add.
  int dearestIn(Currency currency) {
    final prices = [for (final option in options) option.priceIn(currency) ?? 0]
      ..sort((a, b) => b.compareTo(a));
    return prices.take(maxChoices).fold(0, (sum, price) => sum + price);
  }

  Json toJson(Currency currency) => {
    'id': id,
    'name': name.trim(),
    'min_choices': minChoices,
    'max_choices': maxChoices,
    'options': [for (final option in options) option.toJson(currency)],
  };

  /// `Tipo. Obligatorio. Elige una. Solo; Con leche (+0,20 €, leche)`
  String summaryIn(Currency currency) =>
      '${name.trim()}. ${choiceRule(minChoices, maxChoices)} '
      '${[for (final option in options) _describe(option, currency)].join('; ')}';

  static String _describe(OptionDraft option, Currency currency) {
    final details = [
      if (option.priceIn(currency) case final cents? when cents > 0)
        '+${currency.format(cents)}',
      if (option.allergens case final allergens? when allergens.isNotEmpty)
        allergenNames(allergens),
    ];
    final name = option.name.trim();
    return details.isEmpty ? name : '$name (${details.join(', ')})';
  }
}

List<String> _sorted(Set<String>? allergens) => [...?allergens]..sort();

/// Something that is not the same in what is saved and in the form.
typedef Difference = ({LocalText field, LocalText saved, LocalText mine});

/// What is being typed in the form of a product. Its identifiers, and those of its
/// options, are made once: saving again never duplicates anything.
class ProductDraft {
  ProductDraft.create({required this.sectionId, required this.currency})
    : id = newUuid(),
      version = null,
      name = '',
      description = '',
      price = '',
      category = null,
      station = null,
      allergens = null,
      groups = [] {
    _initial = _fingerprint;
  }

  /// Another one after [previous], which is usually like it. Its allergens are not:
  /// they have to be said for each product.
  ProductDraft.after(ProductDraft previous)
    : id = newUuid(),
      version = null,
      sectionId = previous.sectionId,
      currency = previous.currency,
      name = '',
      description = '',
      price = '',
      category = previous.category,
      station = previous.station,
      _stationChosen = previous._stationChosen,
      allergens = null,
      groups = [] {
    _initial = _fingerprint;
  }

  ProductDraft.edit(MenuSection section, MenuProduct product, this.currency)
    : id = product.id,
      version = product.version,
      sectionId = section.id,
      name = product.name,
      description = product.description ?? '',
      price = currency.number(product.priceCents),
      category = product.category,
      station = product.station,
      _stationChosen = true,
      allergens = product.allergens,
      groups = [
        for (final group in product.optionGroups)
          GroupDraft.of(group, currency),
      ] {
    _initial = _fingerprint;
  }

  final String id;

  /// The one this draft comes from. Null for a new product.
  int? version;

  /// The answer to an attempt to create it was lost.
  bool mayExist = false;

  /// The one the prices are typed in. The API refuses them if the venue has another.
  Currency currency;
  String? sectionId;
  String name;
  String description;
  String price;
  ProductCategory? category;
  Station? station;
  bool _stationChosen = false;

  /// Null until somebody has said it. Empty means "declared without allergens".
  Set<String>? allergens;
  final List<GroupDraft> groups;
  late String _initial;

  bool get isNew => version == null;

  int? get priceCents => currency.parse(price);

  /// Goes on in the currency that the venue has now, with the same numbers. Only once
  /// whoever is typing has been told: they are other prices.
  void changeCurrency(Currency to) {
    price = _retyped(price, currency, to);
    for (final group in groups) {
      for (final option in group.options) {
        option.price = _retyped(option.price, currency, to);
      }
    }
    currency = to;
  }

  void chooseCategory(ProductCategory value) {
    category = value;
    // Only a suggestion: what the person has chosen stays.
    if (!_stationChosen) station = value.usualStation ?? station;
  }

  void chooseStation(Station value) {
    station = value;
    _stationChosen = true;
  }

  /// Everything as typed, even what cannot be saved.
  String get _fingerprint => jsonEncode([
    toJson()..remove('version'),
    allergens == null,
    price,
    category?.name,
    station?.name,
    for (final group in groups)
      for (final option in group.options)
        [option.price, option.allergens == null],
  ]);

  /// Whether leaving would lose something.
  bool get isDirty => _fingerprint != _initial;

  Json toJson() => {
    'version': version,
    'section_id': sectionId,
    'name': name.trim(),
    'description': description.trim().isEmpty ? null : description.trim(),
    'category': category?.name,
    'station': station?.name,
    'currency': currency.code,
    'price_cents': priceCents ?? 0,
    'allergens': _sorted(allergens),
    'option_groups': [for (final group in groups) group.toJson(currency)],
  };

  /// What stops it from being saved, from top to bottom, by field.
  Map<String, String> get problems => {
    if (name.trim().isEmpty) 'name': tr('Escribe el nombre', 'Enter the name'),
    'price': ?priceProblem(currency, price) ?? _tooDear,
    if (sectionId == null)
      'section': tr('Elige una sección', 'Choose a section'),
    if (category == null) 'category': tr('Elige qué es', 'Choose what it is'),
    if (station == null)
      'station': tr('Elige dónde se prepara', 'Choose where it is prepared'),
    if (allergens == null)
      'allergens': tr(
        'Marca los que tiene, o «No tiene ninguno»',
        'Select the ones it has, or “It has none”',
      ),
    for (final group in groups) ...{
      if (group.name.trim().isEmpty)
        'group:${group.id}': tr(
          'Escribe el nombre del grupo',
          'Enter the name of the group',
        ),
      if (group.options.isEmpty)
        'options:${group.id}': tr(
          'Añade al menos una opción',
          'Add at least one option',
        )
      else if (group.maxChoices > group.options.length)
        'options:${group.id}': tr(
          'Se pueden elegir ${group.maxChoices}, pero solo hay '
              '${group.options.length}. Añade opciones o baja el máximo.',
          '${group.maxChoices} can be chosen, but there are only ${group.options.length}. Add options or lower the maximum.',
        ),
      for (final option in group.options) ...{
        if (option.name.trim().isEmpty)
          'option:${option.id}': tr(
            'Escribe el nombre de la opción',
            'Enter the name of the option',
          ),
        if (option.price.trim().isNotEmpty)
          'optionPrice:${option.id}': ?priceProblem(currency, option.price),
        if (option.allergens == null)
          'optionAllergens:${option.id}': tr(
            'Marca los que añade, o «No añade alérgenos»',
            'Select the ones it adds, or “It adds no allergens”',
          ),
      },
    },
  };

  String? get _tooDear {
    final dearest = groups.fold(
      priceCents ?? 0,
      (sum, group) => sum + group.dearestIn(currency),
    );
    return dearest > _maxUnitCents
        ? tr(
            'Con sus opciones más caras cuesta ${currency.format(dearest)}. Baja el '
                'precio o los suplementos.',
            'With its most expensive options it costs ${currency.format(dearest)}. Lower the price or the extra charges.',
          )
        : null;
  }

  /// How this draft differs from what somebody has saved. Empty if it is the same,
  /// which is what happens when the answer to our own save was lost.
  List<Difference> differencesFrom(
    MenuSection section,
    MenuProduct product,
    ManagedMenu menu,
  ) {
    final saved = ProductDraft.edit(section, product, menu.currency);
    String groupsOf(ProductDraft draft) => draft.groups.isEmpty
        ? tr('Ninguna', 'None')
        : [for (final group in draft.groups) group.summaryIn(draft.currency)]
              .join('\n');
    // Only the texts are shown, but the identifiers count too.
    final sameGroups =
        jsonEncode(saved.toJson()['option_groups']) ==
        jsonEncode(toJson()['option_groups']);
    // In both languages: the conflict stays on the screen if the language changes.
    Difference difference(
      LocalText field,
      String Function() saved,
      String Function() mine,
    ) => (field: field, saved: LocalText.of(saved), mine: LocalText.of(mine));
    final all = [
      difference(
        const LocalText('Nombre', 'Name'),
        () => saved.name.trim(),
        () => name.trim(),
      ),
      difference(
        const LocalText('Descripción', 'Description'),
        () => _orNone(saved.description),
        () => _orNone(description),
      ),
      difference(
        const LocalText('Precio', 'Price'),
        () => menu.currency.format(product.priceCents),
        () => currency.format(priceCents ?? 0),
      ),
      difference(
        const LocalText('Sección', 'Section'),
        () => section.name,
        () => menu.section(sectionId)?.name ?? '',
      ),
      difference(
        const LocalText('Qué es', 'What it is'),
        () => product.category.label,
        () => category?.label ?? '',
      ),
      difference(
        const LocalText('Se prepara en', 'Prepared in'),
        () => product.station.label,
        () => station?.label ?? '',
      ),
      difference(
        const LocalText('Alérgenos', 'Allergens'),
        () => describeAllergens(
          product.allergens,
          none: tr('Sin alérgenos', 'No allergens'),
        ),
        () => describeAllergens(
          allergens,
          none: tr('Sin alérgenos', 'No allergens'),
        ),
      ),
    ];
    return [
      ...all.where((one) => one.saved.es != one.mine.es),
      if (!sameGroups)
        difference(
          const LocalText('Opciones', 'Options'),
          () => groupsOf(saved),
          () => groupsOf(this),
        ),
    ];
  }

  static String _orNone(String text) =>
      text.trim().isEmpty ? tr('Ninguna', 'None') : text.trim();
}
