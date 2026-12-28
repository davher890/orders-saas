import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Set with --dart-define=API_URL=https://... Empty on the published web, whose API is at
/// the same address.
const apiUrl = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://localhost:8787',
);

/// The API gave no usable answer, so the outcome of the request is unknown.
/// Safe to try again with exactly the same data.
class ApiUnavailable implements Exception {
  const ApiUnavailable({this.reached = false, this.status});

  /// True when a server did answer (503, 429, 5xx...), false when nothing did.
  final bool reached;

  /// The HTTP status, when it says something: 429, 503...
  final int? status;

  @override
  String toString() => 'ApiUnavailable(reached: $reached)';
}

/// The API refused the request: `{ "error": "<code>" }`. Nothing was created.
class ApiError implements Exception {
  const ApiError(this.status, this.code, [this.body = const {}]);

  final int status;
  final String code;
  final Map<String, dynamic> body;

  @override
  String toString() => 'ApiError($status, $code)';
}

/// The only way the app reaches the backend. It never talks to Supabase.
class ApiClient {
  ApiClient({
    http.Client? client,
    this.baseUrl = apiUrl,
    this.timeout = const Duration(seconds: 15),
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final String baseUrl;
  final Duration timeout;

  /// [merchant] is the venue a member of the staff is working in.
  Future<Map<String, dynamic>> get(
    String path, {
    String? token,
    String? merchant,
  }) => _run(() => _client.get(_uri(path), headers: _headers(token, merchant)));

  /// [body] is sent as is, so that a retry is byte for byte the same request.
  /// [timeout] is for a request that is slow on purpose.
  Future<Map<String, dynamic>> post(
    String path, {
    String? token,
    String? merchant,
    String? body,
    Duration? timeout,
  }) => _run(
    () => _client.post(
      _uri(path),
      headers: {
        ..._headers(token, merchant),
        if (body != null) 'Content-Type': 'application/json',
      },
      body: body,
    ),
    timeout: timeout,
  );

  Future<Map<String, dynamic>> put(
    String path, {
    String? token,
    String? merchant,
    required String body,
  }) => _run(
    () => _client.put(
      _uri(path),
      headers: {
        ..._headers(token, merchant),
        'Content-Type': 'application/json',
      },
      body: body,
    ),
  );

  Future<Map<String, dynamic>> delete(
    String path, {
    String? token,
    String? merchant,
  }) => _run(
    () => _client.delete(_uri(path), headers: _headers(token, merchant)),
  );

  Uri _uri(String path) => Uri.parse('$baseUrl$path');

  Map<String, String> _headers(String? token, [String? merchant]) => {
    if (token != null) 'Authorization': 'Bearer $token',
    'X-Merchant-Id': ?merchant,
  };

  Future<Map<String, dynamic>> _run(
    Future<http.Response> Function() send, {
    Duration? timeout,
  }) async {
    final http.Response response;
    try {
      response = await send().timeout(timeout ?? this.timeout);
    } on Exception {
      throw const ApiUnavailable();
    }

    final status = response.statusCode;
    if (status >= 500 || status == 429 || status == 408) {
      throw ApiUnavailable(reached: true, status: status);
    }
    if (status == 204) return const {};

    Object? body;
    try {
      body = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      body = null;
    }
    if (body is Map<String, dynamic>) {
      if (status == 200 || status == 201) return body;
      final code = body['error'];
      if (status >= 400 && code is String) throw ApiError(status, code, body);
    }
    // Not our API: a captive portal or a proxy answered instead.
    throw const ApiUnavailable();
  }
}
