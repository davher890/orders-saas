import 'dart:convert';

import 'package:http/http.dart' as http;

/// Set with --dart-define=API_URL=https://...
const apiUrl = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://localhost:8787',
);

/// The only way the app reaches the backend. It never talks to Supabase.
class ApiClient {
  ApiClient({http.Client? client, this.baseUrl = apiUrl})
    : _client = client ?? http.Client();

  final http.Client _client;
  final String baseUrl;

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
}
