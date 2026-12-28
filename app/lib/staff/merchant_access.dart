import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../shared/api_client.dart';
import '../shared/key_value_store.dart';
import 'models.dart';
import 'staff_session.dart';

/// Every request about one venue, made in the name of whoever is signed in. It is
/// never reused for another one: whatever was on its way still belongs to this.
class MerchantAccess extends ChangeNotifier {
  MerchantAccess({
    required this.merchant,
    required this.session,
    required this._client,
    required this._store,
    this.onLost,
  });

  static const storageKey = 'staff.member.v1';

  /// As it was when this person came in.
  final Merchant merchant;
  final StaffSession session;
  final ApiClient _client;
  final KeyValueStore _store;

  /// This person no longer works here.
  final void Function()? onLost;

  StaffMember? _member;
  bool _closed = false;
  bool _confirmed = false;

  /// Null until the API has said who this person is here.
  StaffMember? get member => _member;

  /// Whether [member] comes from the API, and not from an earlier time.
  bool get confirmed => _confirmed;

  /// What was known the last time, to be able to start without a connection.
  Future<void> restore() async {
    try {
      final text = await _store.read(storageKey);
      if (text == null || text.isEmpty) return;
      final saved = jsonDecode(text) as Json;
      if (saved['merchant_id'] != merchant.id) return;
      final member = StaffMember.fromJson(saved['member'] as Json);
      // Saved before the account was asked for the last time.
      if (member.role == merchant.role) _member ??= member;
    } catch (_) {
      // It is asked for again.
    }
  }

  Future<StaffMember> loadMember() async {
    final json = await get('/v1/staff/me');
    final StaffMember member;
    try {
      member = StaffMember.fromJson(json);
    } catch (_) {
      throw const ApiUnavailable(reached: true);
    }
    return member;
  }

  Future<void> updateMember(StaffMember member) async {
    if (_closed) return;
    _member = member;
    _confirmed = true;
    notifyListeners();
    await session.updateMerchant(
      Merchant(id: merchant.id, name: member.merchantName, role: member.role),
    );
    await _save(
      jsonEncode({'merchant_id': merchant.id, 'member': member.toJson()}),
    );
  }

  Future<void> _save(String value) async {
    try {
      await _store.write(storageKey, value);
    } catch (_) {
      // Only needed to start without a connection.
    }
  }

  /// From here on, nothing that arrives can change what is on screen.
  void close() => _closed = true;

  Future<Json> get(String path) =>
      _send((token) => _client.get(path, token: token, merchant: merchant.id));

  /// About another venue of the same person: being refused there says nothing of
  /// this one.
  Future<Json> getFrom(String merchantId, String path) =>
      merchantId == merchant.id
      ? get(path)
      : session.send(
          (token) => _client.get(path, token: token, merchant: merchantId),
        );

  Future<Json> post(String path, [Json? body, Duration? timeout]) => _send(
    (token) => _client.post(
      path,
      token: token,
      merchant: merchant.id,
      body: body == null ? null : jsonEncode(body),
      timeout: timeout,
    ),
  );

  Future<Json> put(String path, Json body) => _send(
    (token) => _client.put(
      path,
      token: token,
      merchant: merchant.id,
      body: jsonEncode(body),
    ),
  );

  Future<Json> delete(String path) => _send(
    (token) => _client.delete(path, token: token, merchant: merchant.id),
  );

  Future<Json> _send(Future<Json> Function(String token) request) async {
    try {
      return await session.send(request);
    } on ApiError catch (error) {
      if (error.code == 'not_staff' && !_closed) onLost?.call();
      rethrow;
    }
  }
}
