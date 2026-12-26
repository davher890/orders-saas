import '../../shared/api_client.dart';
import '../merchant_access.dart';
import '../models.dart';
import 'day_stats.dart';
import 'manager_models.dart';
import 'product_draft.dart';

/// Panel endpoints of docs/api-panel.md, only for managers. Every method throws
/// [ApiUnavailable] or [ApiError], and nothing else.
class ManagerApi {
  ManagerApi(this._access);

  static const _root = '/v1/manager';

  final MerchantAccess _access;

  Future<void> renameMerchant(String name) =>
      _access.put('$_root/merchant', {'name': name});

  // --------------------------------------------------------------------- Tables

  Future<List<ManagedTable>> tables() =>
      _get('/tables', ManagedTable.listFromJson);

  Future<CreatedTables> createTables(List<String> labels) async => _parse(
    await _access.post('$_root/tables', {'labels': labels}),
    CreatedTables.fromJson,
  );

  Future<void> renameTable(String id, String label) =>
      _access.put('$_root/tables/$id', {'label': label});

  Future<void> setTableActive(String id, bool active) =>
      _access.post('$_root/tables/$id/${_activeAction(active)}');

  /// Naming the code that is replaced, so that a retry does not renew it twice.
  Future<void> renewQr(ManagedTable table) => _access.post(
    '$_root/tables/${table.id}/renew-qr',
    {'current_qr_token': table.qrToken},
  );

  // ----------------------------------------------------------------------- Menu

  Future<ManagedMenu> menu() => _get('/menu', ManagedMenu.fromJson);

  /// Creates the section, or changes its name.
  Future<void> saveSection(String id, String name) =>
      _access.put('$_root/sections/$id', {'name': name});

  Future<void> setSectionActive(String id, bool active) =>
      _access.post('$_root/sections/$id/${_activeAction(active)}');

  Future<void> orderSections(List<String> ids) =>
      _access.put('$_root/sections/order', {'ids': ids});

  /// Creates the product, or saves it if it still is at the version of [draft].
  Future<void> saveProduct(ProductDraft draft) =>
      _access.put('$_root/products/${draft.id}', draft.toJson());

  Future<void> setProductActive(String id, bool active) =>
      _access.post('$_root/products/$id/${_activeAction(active)}');

  Future<void> orderProducts(String sectionId, List<String> ids) =>
      _access.put('$_root/sections/$sectionId/products/order', {'ids': ids});

  Future<void> setProductAvailable(String id, bool available) => _access.put(
    '$_root/products/$id/availability',
    {'is_available': available},
  );

  Future<void> setOptionAvailable(String id, bool available) => _access.put(
    '$_root/options/$id/availability',
    {'is_available': available},
  );

  // ---------------------------------------------------------------------- Staff

  Future<List<StaffEntry>> staff() => _get('/staff', StaffEntry.listFromJson);

  Future<void> updateStaff(
    String id, {
    required StaffRole role,
    required bool isActive,
  }) => _access.put('$_root/staff/$id', {
    'role': role.name,
    'is_active': isActive,
  });

  /// Somebody without an account. The [id] is the same on every attempt.
  Future<void> addStaff(String id, String name, StaffRole role) =>
      _access.post('$_root/staff', {'id': id, 'name': name, 'role': role.name});

  Future<NewAccess> newAccess(String id) async =>
      _parse(await _access.post('$_root/staff/$id/access'), NewAccess.fromJson);

  Future<List<Invitation>> invitations() =>
      _get('/invitations', Invitation.listFromJson);

  Future<NewInvitation> invite(StaffRole role) async => _parse(
    await _access.post('$_root/invitations', {'role': role.name}),
    NewInvitation.fromJson,
  );

  Future<void> revokeInvitation(String id) =>
      _access.delete('$_root/invitations/$id');

  // --------------------------------------------------------------------- Orders

  Future<ActiveOrders> activeOrders() =>
      _get('/orders/active', ActiveOrders.fromJson);

  /// [day] is `2026-12-24`, the day the tables were closed.
  Future<HistoryPage> history(String day, {String? cursor}) => _get(
    Uri(
      path: '/orders/history',
      queryParameters: {'day': day, 'cursor': ?cursor},
    ).toString(),
    HistoryPage.fromJson,
  );

  /// Of any venue that this person manages, not only the one of the panel.
  Future<DayStats> stats(String merchantId, String day) async => _parse(
    await _access.getFrom(
      merchantId,
      Uri(path: '$_root/stats', queryParameters: {'day': day}).toString(),
    ),
    DayStats.fromJson,
  );

  static String _activeAction(bool active) => active ? 'restore' : 'retire';

  Future<T> _get<T>(String path, T Function(Json) parse) async =>
      _parse(await _access.get('$_root$path'), parse);

  T _parse<T>(Json json, T Function(Json) parse) {
    try {
      return parse(json);
    } catch (_) {
      throw const ApiUnavailable(reached: true);
    }
  }
}
