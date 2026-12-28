import 'dart:convert';

import '../../shared/allergens.dart';
import '../../shared/format.dart';
import '../../shared/ids.dart';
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
      ? 'En ${currency.code} los precios van sin decimales. Por ejemplo, '
            '${priceExample(currency)}'
      : cents == null
      ? 'Escribe un precio, por ejemplo ${priceExample(currency)}'
      : cents > currency.maxPriceCents
      ? 'El máximo es ${currency.format(currency.maxPriceCents)}'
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
    ? 'Sin indicar'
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
typedef Difference = ({String field, String saved, String mine});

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
    if (name.trim().isEmpty) 'name': 'Escribe el nombre',
    'price': ?priceProblem(currency, price) ?? _tooDear,
    if (sectionId == null) 'section': 'Elige una sección',
    if (category == null) 'category': 'Elige qué es',
    if (station == null) 'station': 'Elige dónde se prepara',
    if (allergens == null)
      'allergens': 'Marca los que tiene, o «No tiene ninguno»',
    for (final group in groups) ...{
      if (group.name.trim().isEmpty)
        'group:${group.id}': 'Escribe el nombre del grupo',
      if (group.options.isEmpty)
        'options:${group.id}': 'Añade al menos una opción'
      else if (group.maxChoices > group.options.length)
        'options:${group.id}':
            'Se pueden elegir ${group.maxChoices}, pero solo hay '
            '${group.options.length}. Añade opciones o baja el máximo.',
      for (final option in group.options) ...{
        if (option.name.trim().isEmpty)
          'option:${option.id}': 'Escribe el nombre de la opción',
        if (option.price.trim().isNotEmpty)
          'optionPrice:${option.id}': ?priceProblem(currency, option.price),
        if (option.allergens == null)
          'optionAllergens:${option.id}':
              'Marca los que añade, o «No añade alérgenos»',
      },
    },
  };

  String? get _tooDear {
    final dearest = groups.fold(
      priceCents ?? 0,
      (sum, group) => sum + group.dearestIn(currency),
    );
    return dearest > _maxUnitCents
        ? 'Con sus opciones más caras cuesta ${currency.format(dearest)}. Baja el '
              'precio o los suplementos.'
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
        ? 'Ninguna'
        : [for (final group in draft.groups) group.summaryIn(draft.currency)]
              .join('\n');
    // Only the texts are shown, but the identifiers count too.
    final sameGroups =
        jsonEncode(saved.toJson()['option_groups']) ==
        jsonEncode(toJson()['option_groups']);
    final all = <Difference>[
      (field: 'Nombre', saved: saved.name.trim(), mine: name.trim()),
      (
        field: 'Descripción',
        saved: _orNone(saved.description),
        mine: _orNone(description),
      ),
      (
        field: 'Precio',
        saved: menu.currency.format(product.priceCents),
        mine: currency.format(priceCents ?? 0),
      ),
      (
        field: 'Sección',
        saved: section.name,
        mine: menu.section(sectionId)?.name ?? '',
      ),
      (
        field: 'Qué es',
        saved: product.category.label,
        mine: category?.label ?? '',
      ),
      (
        field: 'Se prepara en',
        saved: product.station.label,
        mine: station?.label ?? '',
      ),
      (
        field: 'Alérgenos',
        saved: describeAllergens(product.allergens, none: 'Sin alérgenos'),
        mine: describeAllergens(allergens, none: 'Sin alérgenos'),
      ),
    ];
    return [
      ...all.where((difference) => difference.saved != difference.mine),
      if (!sameGroups)
        (field: 'Opciones', saved: groupsOf(saved), mine: groupsOf(this)),
    ];
  }

  static String _orNone(String text) =>
      text.trim().isEmpty ? 'Ninguna' : text.trim();
}
