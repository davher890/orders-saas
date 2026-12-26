import 'days.dart';

enum ManagerPage { home, tables, menu, product, staff, orders, history, stats }

/// Where one is in the panel. Each place has its own address, so that it can be
/// reloaded and the back button of the browser works.
class ManagerPlace {
  const ManagerPlace(this.page)
    : sectionId = null,
      productId = null,
      day = null;

  /// The sections or, with [sectionId], the products of one.
  const ManagerPlace.menu([this.sectionId])
    : page = ManagerPage.menu,
      productId = null,
      day = null;

  /// The form of a product. Without [productId], of a new one.
  const ManagerPlace.product(String this.sectionId, [this.productId])
    : page = ManagerPage.product,
      day = null;

  const ManagerPlace.history([this.day])
    : page = ManagerPage.history,
      sectionId = null,
      productId = null;

  const ManagerPlace.stats([this.day])
    : page = ManagerPage.stats,
      sectionId = null,
      productId = null;

  static const home = ManagerPlace(ManagerPage.home);

  static const _root = 'manage';
  static const _new = 'new';

  /// Null if [uri] is not an address of the panel.
  static ManagerPlace? fromUri(Uri uri) {
    final segments = [
      ...uri.pathSegments.where((segment) => segment.isNotEmpty),
    ];
    if (segments.firstOrNull != _root) return null;
    return switch (segments.sublist(1)) {
      ['tables'] => const ManagerPlace(ManagerPage.tables),
      ['menu'] => const ManagerPlace.menu(),
      ['menu', final section] => ManagerPlace.menu(section),
      ['menu', final section, _new] => ManagerPlace.product(section),
      ['menu', final section, final product] => ManagerPlace.product(
        section,
        product,
      ),
      ['staff'] => const ManagerPlace(ManagerPage.staff),
      ['orders'] => const ManagerPlace(ManagerPage.orders),
      ['orders', 'history'] => ManagerPlace.history(
        parseDay(uri.queryParameters['day']),
      ),
      ['stats'] => ManagerPlace.stats(parseDay(uri.queryParameters['day'])),
      _ => home,
    };
  }

  final ManagerPage page;
  final String? sectionId;
  final String? productId;

  /// Null is today.
  final DateTime? day;

  Uri get uri => Uri(
    path: ['', _root, ..._segments].join('/'),
    queryParameters: day == null ? null : {'day': dayCode(day!)},
  );

  List<String> get _segments => switch (page) {
    ManagerPage.home => const [],
    ManagerPage.tables => const ['tables'],
    ManagerPage.menu => ['menu', ?sectionId],
    ManagerPage.product => ['menu', sectionId!, productId ?? _new],
    ManagerPage.staff => const ['staff'],
    ManagerPage.orders => const ['orders'],
    ManagerPage.history => const ['orders', 'history'],
    ManagerPage.stats => const ['stats'],
  };

  /// The place above this one. Null at the top.
  ManagerPlace? get parent => switch (page) {
    ManagerPage.home => null,
    ManagerPage.product => ManagerPlace.menu(sectionId),
    ManagerPage.menu when sectionId != null => const ManagerPlace.menu(),
    ManagerPage.history => const ManagerPlace(ManagerPage.orders),
    _ => home,
  };

  @override
  bool operator ==(Object other) =>
      other is ManagerPlace &&
      other.page == page &&
      other.sectionId == sectionId &&
      other.productId == productId &&
      other.day == day;

  @override
  int get hashCode => Object.hash(page, sectionId, productId, day);
}
