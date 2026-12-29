import '../shared/api_client.dart';
import '../shared/item_status.dart';
import '../shared/language.dart';
import 'device.dart';
import 'merchant_access.dart';
import 'models.dart';

/// Staff endpoints of docs/api-personal.md. Every method throws
/// [ApiUnavailable] or [ApiError], and nothing else. All can be repeated.
class StaffApi {
  StaffApi(this._access);

  final MerchantAccess _access;

  Future<StaffMember> me() => _access.loadMember();

  /// Stops being part of the staff.
  Future<void> leave() => _post('/leave');

  /// Returns since when the shift runs and how many tasks were released.
  Future<({DateTime? since, int released})> setShift(bool onShift) async {
    final json = await _access.put('/v1/staff/shift', {'on_shift': onShift});
    return _parse(
      () => (
        since: json['on_shift_since'] == null
            ? null
            : DateTime.parse(json['on_shift_since'] as String),
        released: json['released_tasks'] as int,
      ),
    );
  }

  /// Stops the orders from the customers' phones for some [minutes], or starts
  /// them again with zero. Returns until when they are stopped.
  Future<DateTime?> pauseOrders(int minutes) async {
    final json = await _access.put('/v1/staff/orders-pause', {
      'minutes': minutes,
    });
    return _parse(() {
      final until = json['orders_paused_until'] as String?;
      return until == null ? null : DateTime.parse(until);
    });
  }

  /// The key to receive alerts with the phone locked. Null if the server does not
  /// send them.
  Future<String?> pushKey() =>
      _get('/push', (json) => json['public_key'] as String?);

  /// The alerts of this phone will come in [language].
  Future<void> registerPush(PushAddress address, Language language) =>
      _access.put('/v1/staff/push', {
        'endpoint': address.endpoint,
        'p256dh': address.p256dh,
        'auth': address.auth,
        'language': language.name,
      });

  Future<void> removePush(String endpoint) =>
      _post('/push/remove', {'endpoint': endpoint});

  /// Returns whether the alert has left for this phone. The server waits 5 seconds
  /// before sending it, and may take 10 to answer.
  Future<bool> testPush(String endpoint) async {
    final json = await _access.post('/v1/staff/push/test', {
      'endpoint': endpoint,
    }, const Duration(seconds: 20));
    return _parse(() => json['sent'] as bool);
  }

  Future<TaskList> tasks() => _get('/tasks', TaskList.fromJson);

  /// Returns the task as it is now: it may have more items than on the list.
  Future<StaffTask> claim(String taskId) async {
    final json = await _post('/tasks/$taskId/claim');
    return _parse(() => StaffTask.fromJson(json));
  }

  /// Returns the task that stays open, which may be another one.
  Future<String?> release(String taskId) async =>
      (await _post('/tasks/$taskId/release'))['task_id'] as String?;

  Future<void> complete(String taskId) => _post('/tasks/$taskId/complete');

  Future<TableList> tables() => _get('/tables', TableList.fromJson);

  Future<TableDetail> table(String sessionId) =>
      _get('/sessions/$sessionId', TableDetail.fromJson);

  Future<void> confirmTable(String sessionId) =>
      _post('/sessions/$sessionId/confirm');

  Future<void> rejectTable(String sessionId) =>
      _post('/sessions/$sessionId/reject');

  /// Takes the group of a session to another table, which must be free.
  Future<void> moveTable(String sessionId, String tableId) =>
      _post('/sessions/$sessionId/move', {'table_id': tableId});

  Future<void> closeTable(String sessionId, List<String> cancelItemIds) =>
      _post('/sessions/$sessionId/close', {'cancel_item_ids': cancelItemIds});

  /// Leaves [remaining] units of an item. The rest are cancelled.
  Future<void> cancelItem(String itemId, {required int remaining}) =>
      _post('/items/cancel', {'item_id': itemId, 'remaining': remaining});

  Future<StationItems> stationItems(Station station) =>
      _get('/stations/${station.name}/items', StationItems.fromJson);

  Future<Map<String, ItemStatus>> start(List<String> itemIds) =>
      _advance('start', itemIds);

  Future<Map<String, ItemStatus>> ready(List<String> itemIds) =>
      _advance('ready', itemIds);

  Future<Map<String, ItemStatus>> _advance(
    String action,
    List<String> itemIds,
  ) async {
    final json = await _post('/items/$action', {'item_ids': itemIds});
    return _parse(
      () => {
        for (final item in json['items'] as List)
          item['id'] as String: ItemStatus.values.byName(
            item['status'] as String,
          ),
      },
    );
  }

  Future<T> _get<T>(String path, T Function(Json) parse) async {
    final json = await _access.get('/v1/staff$path');
    return _parse(() => parse(json));
  }

  Future<Json> _post(String path, [Json? body]) =>
      _access.post('/v1/staff$path', body);

  T _parse<T>(T Function() parse) {
    try {
      return parse();
    } catch (_) {
      // JSON with another shape: a cast fails with an Error, not an Exception.
      throw const ApiUnavailable(reached: true);
    }
  }
}
