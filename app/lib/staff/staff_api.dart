import 'dart:convert';

import '../shared/api_client.dart';
import '../shared/item_status.dart';
import 'models.dart';
import 'staff_session.dart';

/// Staff endpoints of docs/api-personal.md. Every method throws
/// [ApiUnavailable] or [ApiError], and nothing else. All can be repeated.
class StaffApi {
  StaffApi(this._client, this._session);

  final ApiClient _client;
  final StaffSession _session;

  Future<StaffMember> me() => _get('/me', StaffMember.fromJson);

  /// Returns since when the shift runs and how many tasks were released.
  Future<({DateTime? since, int released})> setShift(bool onShift) async {
    final json = await _session.send(
      (token) => _client.put(
        '/v1/staff/shift',
        token: token,
        body: jsonEncode({'on_shift': onShift}),
      ),
    );
    return _parse(
      () => (
        since: json['on_shift_since'] == null
            ? null
            : DateTime.parse(json['on_shift_since'] as String),
        released: json['released_tasks'] as int,
      ),
    );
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

  Future<void> closeTable(String sessionId, List<String> cancelItemIds) =>
      _post('/sessions/$sessionId/close', {'cancel_item_ids': cancelItemIds});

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
    final json = await _session.send(
      (token) => _client.get('/v1/staff$path', token: token),
    );
    return _parse(() => parse(json));
  }

  Future<Json> _post(String path, [Json? body]) => _session.send(
    (token) => _client.post(
      '/v1/staff$path',
      token: token,
      body: body == null ? null : jsonEncode(body),
    ),
  );

  T _parse<T>(T Function() parse) {
    try {
      return parse();
    } catch (_) {
      // JSON with another shape: a cast fails with an Error, not an Exception.
      throw const ApiUnavailable(reached: true);
    }
  }
}
