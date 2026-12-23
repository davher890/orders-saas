import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Set with --dart-define=API_URL=https://...
const apiUrl = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://localhost:8787',
);

/// The API gave no usable answer, so the outcome of the request is unknown.
/// Safe to try again with exactly the same data.
class ApiUnavailable implements Exception {
  const ApiUnavailable({this.reached = false});

  /// True when a server did answer (503, 429, 5xx...), false when nothing did.
  final bool reached;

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

  Future<bool> isHealthy() async {
    try {
      final response = await _client
          .get(Uri.parse('$baseUrl/health'))
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return false;
      final body = jsonDecode(response.body);
      return body is Map && body['status'] == 'ok';
    } on Exception {
      return false;
    }
  }

  Future<Map<String, dynamic>> get(String path, {String? token}) =>
      _run(() => _client.get(_uri(path), headers: _headers(token)));

  /// [body] is sent as is, so that a retry is byte for byte the same request.
  Future<Map<String, dynamic>> post(
    String path, {
    String? token,
    String? body,
  }) => _run(
    () => _client.post(
      _uri(path),
      headers: {
        ..._headers(token),
        if (body != null) 'Content-Type': 'application/json',
      },
      body: body,
    ),
  );

  Uri _uri(String path) => Uri.parse('$baseUrl$path');

  Map<String, String> _headers(String? token) => {
    if (token != null) 'Authorization': 'Bearer $token',
  };

  Future<Map<String, dynamic>> _run(
    Future<http.Response> Function() send,
  ) async {
    final http.Response response;
    try {
      response = await send().timeout(timeout);
    } on Exception {
      throw const ApiUnavailable();
    }

    final status = response.statusCode;
    if (status >= 500 || status == 429 || status == 408) {
      throw const ApiUnavailable(reached: true);
    }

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
