import '../shared/currency.dart';
import '../shared/language.dart';

/// The menu of a table, as returned by `GET /v1/t/{qr_token}/menu`.
class Menu {
  Menu({
    required this.merchantName,
    required this.currency,
    required this.tableLabel,
    required this.acceptingOrders,
    required this.ordersPausedUntil,
    required this.sections,
  });

  factory Menu.fromJson(Map<String, dynamic> json) => Menu(
    merchantName: json['merchant']['name'] as String,
    currency: Currency.fromJson(json['merchant']['currency']),
    tableLabel: json['table']['label'] as String,
    acceptingOrders: json['accepting_orders'] as bool,
    ordersPausedUntil: switch (json['orders_paused_until']) {
      final String until => DateTime.parse(until),
      _ => null,
    },
    sections: _list(json['sections'], MenuSection.fromJson),
  );

  final String merchantName;

  /// Of all its prices.
  final Currency currency;
  final String tableLabel;
  final bool acceptingOrders;

  /// Null if the staff has not paused them.
  final DateTime? ordersPausedUntil;
  final List<MenuSection> sections;

  /// Food and drinks apart, in the order in which the menu first has them. A section
  /// with both is in the two, each time with its own products.
  late final Map<ProductKind, List<MenuSection>> byKind = {
    for (final kind in {
      for (final section in sections)
        for (final product in section.products) product.kind,
    })
      kind: [
        for (final section in sections)
          if (section.products.any((product) => product.kind == kind))
            MenuSection(
              id: section.id,
              names: section.names,
              products: [
                for (final product in section.products)
                  if (product.kind == kind) product,
              ],
            ),
      ],
  };

  Product? product(String id) {
    for (final section in sections) {
      for (final product in section.products) {
        if (product.id == id) return product;
      }
    }
    return null;
  }
}

enum ProductKind {
  food,
  drink,
  other;

  String get label => switch (this) {
    food => tr('Comida', 'Food'),
    drink => tr('Bebida', 'Drinks'),
    other => tr('Otros', 'Other'),
  };
}

class MenuSection {
  MenuSection({required this.id, required this.names, required this.products});

  factory MenuSection.fromJson(Map<String, dynamic> json) => MenuSection(
    id: json['id'] as String,
    names: LocalText.fromJson(json['name']),
    products: _list(json['products'], Product.fromJson),
  );

  final String id;
  final LocalText names;
  String get name => names.shown;
  final List<Product> products;
}

class Product {
  Product({
    required this.id,
    required this.kind,
    required this.names,
    required this.descriptions,
    required this.priceCents,
    required this.allergens,
    required this.isAvailable,
    required this.optionGroups,
    required this.photoId,
  });

  factory Product.fromJson(Map<String, dynamic> json) => Product(
    id: json['id'] as String,
    kind: ProductKind.values.byName(json['category'] as String),
    names: LocalText.fromJson(json['name']),
    descriptions: switch (json['description']) {
      {'es': final String es, 'en': final String? en} => LocalText(es, en),
      _ => null,
    },
    priceCents: json['price_cents'] as int,
    allergens: (json['allergens'] as List).cast<String>(),
    isAvailable: json['is_available'] as bool,
    optionGroups: _list(json['option_groups'], OptionGroup.fromJson),
    photoId: json['photo_id'] as String?,
  );

  final String id;
  final ProductKind kind;
  final LocalText names;
  String get name => names.shown;
  final LocalText? descriptions;
  String? get description => descriptions?.shown;
  final int priceCents;
  final List<String> allergens;
  final bool isAvailable;
  final List<OptionGroup> optionGroups;
  final String? photoId;

  /// Sold out, or a compulsory choice has too few options left.
  bool get canBeOrdered =>
      isAvailable &&
      optionGroups.every(
        (group) =>
            group.options.where((option) => option.isAvailable).length >=
            group.minChoices,
      );

  /// The options with these names, as an order keeps them: only in Spanish. Null
  /// for each one that is no longer in the menu.
  List<Option?> optionsOf(Iterable<OptionName> names) => [
    for (final (:group, :name) in names)
      optionGroups
          .where((other) => other.names.es == group)
          .expand((group) => group.options)
          .where((option) => option.names.es == name)
          .firstOrNull,
  ];

  /// The ids of [optionsOf]. Null if some is no longer in the menu.
  Set<String>? optionIdsOf(Iterable<OptionName> names) {
    final ids = <String>{};
    for (final option in optionsOf(names)) {
      if (option == null) return null;
      ids.add(option.id);
    }
    return ids;
  }

  Iterable<Option> chosen(Set<String> optionIds) => optionGroups
      .expand((group) => group.options)
      .where((option) => optionIds.contains(option.id));

  int unitPriceCents(Set<String> optionIds) =>
      chosen(optionIds)
          .fold(priceCents, (total, option) => total + option.priceDeltaCents);

  /// Those of the product plus those of the chosen options.
  Set<String> allergensWith(Set<String> optionIds) => {
    ...allergens,
    for (final option in chosen(optionIds)) ...option.allergens,
  };

  /// Those that some option not chosen would add. Without them, a product whose
  /// allergens depend on the options would look free of them.
  Set<String> allergensOtherOptionsAdd(Set<String> optionIds) => {
    for (final group in optionGroups)
      for (final option in group.options) ...option.allergens,
  }.difference(allergensWith(optionIds));

  /// Groups where the choice breaks the minimum or the maximum.
  List<OptionGroup> invalidGroups(Set<String> optionIds) => [
    for (final group in optionGroups)
      if (group.countIn(optionIds) < group.minChoices ||
          group.countIn(optionIds) > group.maxChoices)
        group,
  ];

  /// Whether every id is still offered and the limits of each group are met.
  bool accepts(Set<String> optionIds) {
    final found = chosen(optionIds).toList();
    return found.length == optionIds.length &&
        found.every((option) => option.isAvailable) &&
        invalidGroups(optionIds).isEmpty;
  }
}

typedef OptionName = ({String group, String name});

class OptionGroup {
  OptionGroup({
    required this.id,
    required this.names,
    required this.minChoices,
    required this.maxChoices,
    required this.options,
  });

  factory OptionGroup.fromJson(Map<String, dynamic> json) => OptionGroup(
    id: json['id'] as String,
    names: LocalText.fromJson(json['name']),
    minChoices: json['min_choices'] as int,
    maxChoices: json['max_choices'] as int,
    options: _list(json['options'], Option.fromJson),
  );

  final String id;
  final LocalText names;
  String get name => names.shown;
  final int minChoices;
  final int maxChoices;
  final List<Option> options;

  int countIn(Set<String> optionIds) =>
      options.where((option) => optionIds.contains(option.id)).length;
}

class Option {
  Option({
    required this.id,
    required this.names,
    required this.priceDeltaCents,
    required this.allergens,
    required this.isAvailable,
  });

  factory Option.fromJson(Map<String, dynamic> json) => Option(
    id: json['id'] as String,
    names: LocalText.fromJson(json['name']),
    priceDeltaCents: json['price_delta_cents'] as int,
    allergens: (json['allergens'] as List).cast<String>(),
    isAvailable: json['is_available'] as bool,
  );

  final String id;
  final LocalText names;
  String get name => names.shown;
  final int priceDeltaCents;
  final List<String> allergens;
  final bool isAvailable;
}

List<T> _list<T>(Object? json, T Function(Map<String, dynamic>) parse) => [
  for (final item in json as List) parse(item as Map<String, dynamic>),
];
