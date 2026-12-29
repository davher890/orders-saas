import '../../shared/currency.dart';
import '../../shared/item_status.dart';
import '../../shared/language.dart';
import '../models.dart';

/// The shapes of docs/api-panel.md. A `fromJson` fails if the JSON is another.

List<T> _list<T>(Object? json, T Function(Json) parse) => [
  for (final item in json as List) parse(item as Json),
];

DateTime _date(Object? json) => DateTime.parse(json as String);
DateTime? _dateOrNull(Object? json) => json == null ? null : _date(json);

// ----------------------------------------------------------------------- Tables

class ManagedTable {
  ManagedTable.fromJson(Json json)
    : id = json['id'] as String,
      label = json['label'] as String,
      qrToken = json['qr_token'] as String,
      isActive = json['is_active'] as bool,
      inUse = json['session_status'] != null;

  static List<ManagedTable> listFromJson(Json json) =>
      _list(json['tables'], ManagedTable.fromJson);

  final String id;
  final String label;
  final String qrToken;
  final bool isActive;

  /// It has a session that nobody has closed.
  final bool inUse;
}

class CreatedTables {
  CreatedTables.fromJson(Json json)
    : created = _list(json['created'], ManagedTable.fromJson),
      existing = (json['existing'] as List).cast<String>();

  final List<ManagedTable> created;

  /// Names that were already in use: nothing was done with them.
  final List<String> existing;
}

// ------------------------------------------------------------------------- Menu

enum ProductCategory {
  food(LocalText('Comida', 'Food'), Station.kitchen),
  drink(LocalText('Bebida', 'Drinks'), Station.bar),
  other(LocalText('Otra cosa', 'Something else'), null);

  const ProductCategory(this.names, this.usualStation);
  final LocalText names;

  String get label => names.shown;

  /// Where it is normally prepared, if one can tell.
  final Station? usualStation;
}

class MenuOption {
  const MenuOption({
    required this.id,
    required this.name,
    this.nameEn,
    required this.priceDeltaCents,
    required this.allergens,
    this.isAvailable = true,
  });

  MenuOption.fromJson(Json json)
    : id = json['id'] as String,
      name = json['name'] as String,
      nameEn = json['name_en'] as String?,
      priceDeltaCents = json['price_delta_cents'] as int,
      allergens = (json['allergens'] as List).cast<String>().toSet(),
      isAvailable = json['is_available'] as bool;

  final String id;
  final String name;

  /// Null if it has not been translated.
  final String? nameEn;
  final int priceDeltaCents;

  /// What it adds to those of its product.
  final Set<String> allergens;
  final bool isAvailable;
}

class OptionGroup {
  const OptionGroup({
    required this.id,
    required this.name,
    this.nameEn,
    required this.minChoices,
    required this.maxChoices,
    required this.options,
  });

  OptionGroup.fromJson(Json json)
    : id = json['id'] as String,
      name = json['name'] as String,
      nameEn = json['name_en'] as String?,
      minChoices = json['min_choices'] as int,
      maxChoices = json['max_choices'] as int,
      options = _list(json['options'], MenuOption.fromJson);

  final String id;
  final String name;
  final String? nameEn;
  final int minChoices;
  final int maxChoices;
  final List<MenuOption> options;

  /// So many options are sold out that nobody can order the product.
  bool get blocksOrders =>
      options.where((option) => option.isAvailable).length < minChoices;
}

class MenuProduct {
  const MenuProduct({
    required this.id,
    required this.version,
    required this.name,
    this.nameEn,
    required this.description,
    this.descriptionEn,
    this.photoId,
    required this.category,
    required this.station,
    required this.priceCents,
    required this.allergens,
    required this.isAvailable,
    required this.isActive,
    required this.optionGroups,
  });

  MenuProduct.fromJson(Json json)
    : id = json['id'] as String,
      version = json['version'] as int,
      name = json['name'] as String,
      nameEn = json['name_en'] as String?,
      description = json['description'] as String?,
      descriptionEn = json['description_en'] as String?,
      photoId = json['photo_id'] as String?,
      category = ProductCategory.values.byName(json['category'] as String),
      station = Station.values.byName(json['station'] as String),
      priceCents = json['price_cents'] as int,
      allergens = (json['allergens'] as List).cast<String>().toSet(),
      isAvailable = json['is_available'] as bool,
      isActive = json['is_active'] as bool,
      optionGroups = _list(json['option_groups'], OptionGroup.fromJson);

  final String id;

  /// Raised every time somebody saves it.
  final int version;
  final String name;
  final String? nameEn;
  final String? description;
  final String? descriptionEn;
  final String? photoId;
  final ProductCategory category;
  final Station station;
  final int priceCents;
  final Set<String> allergens;

  /// False when it is sold out.
  final bool isAvailable;

  /// False when it is no longer on the menu.
  final bool isActive;
  final List<OptionGroup> optionGroups;

  /// Whether some text of it would be shown in Spanish to who reads English.
  bool get lacksEnglish =>
      nameEn == null ||
      (description != null && descriptionEn == null) ||
      optionGroups.any(
        (group) =>
            group.nameEn == null ||
            group.options.any((option) => option.nameEn == null),
      );
}

class MenuSection {
  MenuSection.fromJson(Json json)
    : id = json['id'] as String,
      name = json['name'] as String,
      nameEn = json['name_en'] as String?,
      isActive = json['is_active'] as bool,
      products = _list(json['products'], MenuProduct.fromJson);

  final String id;
  final String name;
  final String? nameEn;
  final bool isActive;
  final List<MenuProduct> products;

  List<MenuProduct> get active => [
    ...products.where((product) => product.isActive),
  ];
  List<MenuProduct> get retired => [
    ...products.where((product) => !product.isActive),
  ];
}

class ManagedMenu {
  ManagedMenu.fromJson(Json json)
    : currency = Currency.fromJson(json['currency']),
      sections = _list(json['sections'], MenuSection.fromJson);

  /// Of all its prices.
  final Currency currency;
  final List<MenuSection> sections;

  List<MenuSection> get active => [
    ...sections.where((section) => section.isActive),
  ];
  List<MenuSection> get retired => [
    ...sections.where((section) => !section.isActive),
  ];

  MenuSection? section(String? id) =>
      sections.where((section) => section.id == id).firstOrNull;

  /// A product and the section it is in.
  (MenuSection, MenuProduct)? product(String id) {
    for (final section in sections) {
      for (final product in section.products) {
        if (product.id == id) return (section, product);
      }
    }
    return null;
  }

  /// What customers see without its English texts: sections, whose product is null,
  /// and products.
  List<(MenuSection, MenuProduct?)> get withoutEnglish => [
    for (final section in active)
      if (section.active.isNotEmpty) ...[
        if (section.nameEn == null) (section, null),
        for (final product in section.active)
          if (product.lacksEnglish) (section, product),
      ],
  ];

  /// What customers can see.
  int get visibleProducts =>
      active.fold(0, (total, section) => total + section.active.length);
}

// ------------------------------------------------------------------------ Staff

/// The phone of somebody without an account. [pending] is a code not used yet.
enum PhoneAccess { none, pending, active }

class StaffEntry {
  StaffEntry.fromJson(Json json)
    : id = json['id'] as String,
      name = json['name'] as String?,
      role = StaffRole.values.byName(json['role'] as String),
      isActive = json['is_active'] as bool,
      onShiftSince = _dateOrNull(json['on_shift_since']),
      claimedTasks = json['claimed_tasks'] as int,
      isMe = json['me'] as bool,
      access = switch (json['access']) {
        final String access => PhoneAccess.values.byName(access),
        _ => null,
      };

  static List<StaffEntry> listFromJson(Json json) =>
      _list(json['staff'], StaffEntry.fromJson);

  final String id;

  /// Null once its account has been deleted.
  final String? name;
  final StaffRole role;
  final bool isActive;
  final DateTime? onShiftSince;
  final int claimedTasks;
  final bool isMe;

  /// Null for somebody who comes in with an account.
  final PhoneAccess? access;
}

/// The only time its code is known.
class NewAccess {
  NewAccess.fromJson(Json json)
    : code = json['code'] as String,
      expiresAt = _date(json['expires_at']);

  final String code;
  final DateTime expiresAt;
}

class Invitation {
  Invitation.fromJson(Json json)
    : id = json['id'] as String,
      role = StaffRole.values.byName(json['role'] as String),
      expiresAt = _date(json['expires_at']),
      createdByName = json['created_by_name'] as String?;

  static List<Invitation> listFromJson(Json json) =>
      _list(json['invitations'], Invitation.fromJson);

  final String id;
  final StaffRole role;
  final DateTime expiresAt;
  final String? createdByName;
}

/// The only time its token is known.
class NewInvitation {
  NewInvitation.fromJson(Json json)
    : role = StaffRole.values.byName(json['role'] as String),
      token = json['token'] as String,
      expiresAt = _date(json['expires_at']);

  final StaffRole role;
  final String token;
  final DateTime expiresAt;
}

// ----------------------------------------------------------------------- Orders

class SessionItem {
  SessionItem.fromJson(Json json)
    : orderId = json['order_id'] as String,
      orderedAt = _date(json['ordered_at']),
      servedAt = _dateOrNull(json['served_at']),
      name = json['name'] as String,
      quantity = json['quantity'] as int,
      unitPriceCents = json['unit_price_cents'] as int,
      status = ItemStatus.values.byName(json['status'] as String),
      notes = json['notes'] as String?,
      options = [
        for (final option in json['options'] as List) option['name'] as String,
      ];

  final String orderId;
  final DateTime orderedAt;
  final DateTime? servedAt;
  final String name;
  final int quantity;
  final int unitPriceCents;
  final ItemStatus status;
  final String? notes;
  final List<String> options;

  int get totalCents => unitPriceCents * quantity;
}

/// The stay of a group at a table, with everything they ordered.
class OrderSession {
  OrderSession.fromJson(Json json)
    : id = json['id'] as String,
      status = switch (json['status']) {
        'pending' => TableStatus.pending,
        'closed' => TableStatus.closed,
        _ => TableStatus.open,
      },
      tableLabel = json['table_label'] as String,
      createdAt = _date(json['created_at']),
      confirmedAt = _dateOrNull(json['confirmed_at']),
      confirmedByName = json['confirmed_by_name'] as String?,
      closedAt = _dateOrNull(json['closed_at']),
      closedByName = json['closed_by_name'] as String?,
      rejected = json['rejected'] as bool,
      totalCents = json['total_cents'] as int,
      items = _list(json['items'], SessionItem.fromJson);

  final String id;
  final TableStatus status;
  final String tableLabel;
  final DateTime createdAt;
  final DateTime? confirmedAt;
  final String? confirmedByName;
  final DateTime? closedAt;
  final String? closedByName;

  /// Closed without ever being confirmed.
  final bool rejected;
  final int totalCents;
  final List<SessionItem> items;

  /// The items by order, both as the API sorted them.
  List<List<SessionItem>> get orders {
    final orders = <String, List<SessionItem>>{};
    for (final item in items) {
      (orders[item.orderId] ??= []).add(item);
    }
    return [...orders.values];
  }
}

class ActiveOrders implements Snapshot {
  ActiveOrders.fromJson(Json json)
    : serverTime = _date(json['server_time']),
      currency = Currency.fromJson(json['currency']),
      sessions = _list(json['sessions'], OrderSession.fromJson);

  @override
  final DateTime serverTime;
  final Currency currency;
  final List<OrderSession> sessions;
}

class HistoryPage {
  HistoryPage.fromJson(Json json)
    : currency = Currency.fromJson(json['currency']),
      sessions = _list(json['sessions'], OrderSession.fromJson),
      nextCursor = json['next_cursor'] as String?;

  final Currency currency;
  final List<OrderSession> sessions;

  /// Null on the last page.
  final String? nextCursor;
}

/// What a manager can set up of the venue itself.
class Venue {
  Venue.fromJson(Map<String, dynamic> json)
    : reviewUrl = json['google_review_url'] as String?,
      currency = Currency.fromJson(json['currency']);

  /// Where customers review it on Google. Null if they are not asked to.
  final String? reviewUrl;
  final Currency currency;
}
