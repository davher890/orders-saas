import 'dart:convert';

import '../shared/api_client.dart';
import 'menu.dart';
import 'session_view.dart';

/// Customer endpoints of docs/api.md. Every method throws [ApiUnavailable] or
/// [ApiError], and nothing else.
class CustomerApi {
  CustomerApi(this._client);

  final ApiClient _client;

  /// [fresh] skips the 30 s cache of the browser and of the CDN, which would
  /// otherwise return the same outdated menu that has just been refused.
  Future<Menu> menu(String qrToken, {bool fresh = false}) async {
    final query = fresh
        ? '?fresh=${DateTime.now().millisecondsSinceEpoch}'
        : '';
    final json = await _client.get('/v1/t/$qrToken/menu$query');
    return _parse(() => Menu.fromJson(json));
  }

  /// Completes only when the API has the order. The view is null if it could not
  /// be read: the order is safe all the same and must not be sent again.
  Future<SessionView?> sendOrder(
    String qrToken, {
    required String token,
    required String body,
  }) async {
    final json = await _client.post(
      '/v1/t/$qrToken/orders',
      token: token,
      body: body,
    );
    if (json['order_id'] is! String) {
      throw const ApiUnavailable(reached: true);
    }
    try {
      return SessionView.fromJson(json['view'] as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<SessionView> join(String qrToken, {required String token}) async {
    final json = await _client.post('/v1/t/$qrToken/join', token: token);
    return _parse(() => SessionView.fromJson(json));
  }

  Future<SessionView> session({required String token}) async {
    final json = await _client.get('/v1/session', token: token);
    return _parse(() => SessionView.fromJson(json));
  }

  /// Asking again only changes the way to pay, so it can always be repeated.
  Future<SessionView> requestBill(
    PaymentMethod method, {
    required String token,
  }) async {
    final json = await _client.post(
      '/v1/session/bill',
      token: token,
      body: jsonEncode({'payment_method': method.name}),
    );
    return _parse(() => SessionView.fromJson(json));
  }

  T _parse<T>(T Function() parse) {
    try {
      return parse();
    } catch (_) {
      // JSON with another shape: a cast fails with an Error, not an Exception.
      throw const ApiUnavailable(reached: true);
    }
  }
}
