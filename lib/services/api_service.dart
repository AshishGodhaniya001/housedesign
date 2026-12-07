import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ApiService {
  static const String runtimeBaseUrlKey = 'api_runtime_base_url';
  static String _runtimeBaseUrl = '';
  static String get baseUrl => _resolveBaseUrl();
  static const Duration _requestTimeout = Duration(seconds: 12);
  static const String _lanBaseUrl = String.fromEnvironment(
    'API_LAN_BASE_URL',
    defaultValue: '',
  );
  static const String _configuredBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: '',
  );

  static String get runtimeBaseUrl => _runtimeBaseUrl;

  /// Loads a previously saved server URL (set from the in-app Server Settings).
  static Future<void> loadRuntimeBaseUrl() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _runtimeBaseUrl = (prefs.getString(runtimeBaseUrlKey) ?? '').trim();
    } catch (_) {
      _runtimeBaseUrl = '';
    }
  }

  /// Persists a custom server URL. An empty value resets to the defaults.
  static Future<void> setRuntimeBaseUrl(String rawUrl) async {
    final normalized = _normalizeBaseUrl(rawUrl);
    _runtimeBaseUrl = normalized;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (normalized.isEmpty) {
        await prefs.remove(runtimeBaseUrlKey);
      } else {
        await prefs.setString(runtimeBaseUrlKey, normalized);
      }
    } catch (_) {
      // Persistence is best-effort; the value still applies for this session.
    }
  }

  static String _normalizeBaseUrl(String raw) {
    var value = raw.trim();
    if (value.isEmpty) return '';
    value = value.replaceFirst(RegExp(r'/+$'), '');

    // Allow pasting a bare LAN IP from ipconfig.
    final ipv4Only = RegExp(r'^(\d{1,3}\.){3}\d{1,3}$');
    final ipv4WithPort = RegExp(r'^(\d{1,3}\.){3}\d{1,3}:(\d{2,5})$');
    if (ipv4Only.hasMatch(value)) {
      return 'http://$value:8000/api';
    }
    if (ipv4WithPort.hasMatch(value)) {
      return 'http://$value/api';
    }

    if (!value.contains('://')) {
      value = 'http://$value';
    }
    value = value.replaceFirst(RegExp(r'/+$'), '');

    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty) {
      return value;
    }

    final port = uri.hasPort ? uri.port : 8000;
    var path = uri.path.replaceFirst(RegExp(r'/+$'), '');
    if (path.isEmpty || path == '/') {
      path = '/api';
    } else if (path == '/api' || path.endsWith('/api')) {
      // already correct
    } else {
      path = '$path/api';
    }

    return Uri(
      scheme: uri.scheme.isEmpty ? 'http' : uri.scheme,
      host: uri.host,
      port: port,
      path: path,
    ).toString().replaceFirst(RegExp(r'/+$'), '');
  }

  /// Health lives at `/health` on the server root, while API calls use `/api/...`.
  static Uri _healthUriFromApiBase(String apiBase) {
    final uri = Uri.parse(apiBase);
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.isNotEmpty && segments.last == 'api') {
      segments.removeLast();
    }
    segments.add('health');
    return uri.replace(pathSegments: segments);
  }

  static String _resolveBaseUrl() {
    if (_runtimeBaseUrl.trim().isNotEmpty) {
      return _runtimeBaseUrl.trim();
    }

    if (_configuredBaseUrl.trim().isNotEmpty) {
      return _configuredBaseUrl.trim();
    }

    if (kIsWeb) {
      return 'http://localhost:8000/api';
    }

    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        // Emulator loopback. Real phones must set Server Settings to the PC LAN IP.
        return 'http://10.0.2.2:8000/api';
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
      case TargetPlatform.linux:
      case TargetPlatform.fuchsia:
        return 'http://localhost:8000/api';
    }
  }

  static Map<String, String> _headers({bool jsonBody = false, String? token}) {
    final headers = <String, String>{'Accept': 'application/json'};
    if (jsonBody) {
      headers['Content-Type'] = 'application/json';
    }
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  static Future<http.Response> _send(
    String path,
    Future<http.Response> Function(Uri uri) request,
  ) async {
    Object? lastError;
    for (final base in _candidateBaseUrls()) {
      final uri = Uri.parse('$base$path');
      try {
        return await request(uri).timeout(_requestTimeout);
      } on TimeoutException {
        lastError = Exception('Request timed out at $base');
      } on http.ClientException catch (error) {
        lastError = Exception(
          'Cannot connect to server at $base. ${error.message}',
        );
      }
    }

    if (lastError != null) {
      throw Exception('$lastError. Tried: ${_candidateBaseUrls().join(', ')}');
    }

    throw Exception('Request failed for $path');
  }

  static List<String> _candidateBaseUrls() {
    final values = <String>[];

    if (_runtimeBaseUrl.trim().isNotEmpty) {
      values.add(_runtimeBaseUrl.trim());
    }

    if (_configuredBaseUrl.trim().isNotEmpty) {
      values.add(_configuredBaseUrl.trim());
    }

    if (kIsWeb) {
      values.addAll(['http://localhost:8000/api', 'http://127.0.0.1:8000/api']);
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      if (_lanBaseUrl.trim().isNotEmpty) {
        values.add(_lanBaseUrl.trim());
      }
      values.add('http://10.0.2.2:8000/api');
    } else {
      values.addAll([
        'http://localhost:8000/api',
        'http://127.0.0.1:8000/api',
        _lanBaseUrl,
      ]);
    }

    if (values.isEmpty) {
      values.add(baseUrl);
    }

    final seen = <String>{};
    final deduped = <String>[];
    for (final value in values) {
      final normalized = value.trim();
      if (normalized.isEmpty || seen.contains(normalized)) {
        continue;
      }
      seen.add(normalized);
      deduped.add(normalized);
    }
    return deduped;
  }

  static Map<String, dynamic> _decodeJson(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        'Server error (${response.statusCode}): ${response.body}',
      );
    }

    final contentType = response.headers['content-type'];
    if (contentType == null || !contentType.contains('application/json')) {
      throw Exception('Invalid response from server');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    throw Exception('Unexpected JSON format');
  }

  /// Checks connectivity to the exact [rawUrl] (used by Server Settings so a
  /// wrong custom URL is not masked by the fallback chain).
  static Future<Map<String, dynamic>> checkHealthAt(String rawUrl) async {
    final base = _normalizeBaseUrl(rawUrl);
    if (base.isEmpty) {
      throw Exception('Enter a server address first');
    }

    Object? lastError;
    final candidates = <Uri>[
      _healthUriFromApiBase(base),
      Uri.parse('$base/health'),
    ];
    final seen = <String>{};
    for (final uri in candidates) {
      final key = uri.toString();
      if (!seen.add(key)) continue;
      try {
        final response = await http
            .get(uri, headers: _headers())
            .timeout(const Duration(seconds: 6));
        return _decodeJson(response);
      } on TimeoutException {
        lastError = Exception('Request timed out at $uri');
      } on http.ClientException catch (error) {
        lastError = Exception('Cannot connect to $uri. ${error.message}');
      } catch (error) {
        lastError = error;
      }
    }

    throw Exception(lastError ?? 'Health check failed');
  }

  /// True when the app is still pointed at the Android-emulator-only address.
  static bool get needsLanServerOnPhone {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    final current = baseUrl;
    return current.contains('10.0.2.2') || current.contains('localhost');
  }

  static Future<Map<String, dynamic>> register({
    required String name,
    required String email,
    required String password,
  }) async {
    final response = await _send(
      '/auth/register',
      (uri) => http.post(
        uri,
        headers: _headers(jsonBody: true),
        body: jsonEncode({'name': name, 'email': email, 'password': password}),
      ),
    );

    return _decodeJson(response);
  }

  static Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    final response = await _send(
      '/auth/login',
      (uri) => http.post(
        uri,
        headers: _headers(jsonBody: true),
        body: jsonEncode({'email': email, 'password': password}),
      ),
    );

    return _decodeJson(response);
  }

  static Future<Map<String, dynamic>> sendForgotPasswordOtp({
    required String email,
  }) async {
    final response = await _send(
      '/auth/forgot-password/send-otp',
      (uri) => http.post(
        uri,
        headers: _headers(jsonBody: true),
        body: jsonEncode({'email': email}),
      ),
    );

    return _decodeJson(response);
  }

  static Future<Map<String, dynamic>> verifyForgotPasswordOtp({
    required String email,
    required String otp,
  }) async {
    final response = await _send(
      '/auth/forgot-password/verify-otp',
      (uri) => http.post(
        uri,
        headers: _headers(jsonBody: true),
        body: jsonEncode({'email': email, 'otp': otp}),
      ),
    );

    return _decodeJson(response);
  }

  static Future<Map<String, dynamic>> resetForgotPassword({
    required String email,
    required String resetToken,
    required String newPassword,
  }) async {
    final response = await _send(
      '/auth/forgot-password/reset',
      (uri) => http.post(
        uri,
        headers: _headers(jsonBody: true),
        body: jsonEncode({
          'email': email,
          'resetToken': resetToken,
          'newPassword': newPassword,
        }),
      ),
    );

    return _decodeJson(response);
  }

  static Future<Map<String, dynamic>> me({required String token}) async {
    final response = await _send(
      '/auth/me',
      (uri) => http.get(uri, headers: _headers(token: token)),
    );

    return _decodeJson(response);
  }

  static Future<void> logout({required String token}) async {
    final response = await _send(
      '/auth/logout',
      (uri) => http.post(uri, headers: _headers(token: token)),
    );

    if (response.statusCode != 204) {
      throw Exception('Failed to logout: ${response.body}');
    }
  }

  static Future<List<Map<String, dynamic>>> fetchLayouts({
    required String token,
  }) async {
    final response = await _send(
      '/layouts',
      (uri) => http.get(uri, headers: _headers(token: token)),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        'Server error (${response.statusCode}): ${response.body}',
      );
    }

    final contentType = response.headers['content-type'];
    if (contentType == null || !contentType.contains('application/json')) {
      throw Exception('Invalid response from server');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! List) {
      throw Exception('Unexpected JSON format');
    }

    return decoded
        .whereType<Map>()
        .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
        .toList();
  }

  static Future<Map<String, dynamic>> fetchLayoutById(
    String id, {
    required String token,
  }) async {
    final response = await _send(
      '/layouts/$id',
      (uri) => http.get(uri, headers: _headers(token: token)),
    );
    return _decodeJson(response);
  }

  static Future<Map<String, dynamic>> saveLayout({
    required String token,
    required String name,
    required int floors,
    required List<Map<String, dynamic>> rooms,
    required List<Map<String, dynamic>> structures,
  }) async {
    final response = await _send(
      '/layouts',
      (uri) => http.post(
        uri,
        headers: _headers(jsonBody: true, token: token),
        body: jsonEncode({
          'name': name,
          'floors': floors,
          'rooms': rooms,
          'structures': structures,
        }),
      ),
    );

    return _decodeJson(response);
  }

  static Future<Map<String, dynamic>> updateLayout({
    required String token,
    required String id,
    required String name,
    required int floors,
    required List<Map<String, dynamic>> rooms,
    required List<Map<String, dynamic>> structures,
  }) async {
    final response = await _send(
      '/layouts/$id',
      (uri) => http.put(
        uri,
        headers: _headers(jsonBody: true, token: token),
        body: jsonEncode({
          'name': name,
          'floors': floors,
          'rooms': rooms,
          'structures': structures,
        }),
      ),
    );

    return _decodeJson(response);
  }

  static Future<void> deleteLayout(String id, {required String token}) async {
    final response = await _send(
      '/layouts/$id',
      (uri) => http.delete(uri, headers: _headers(token: token)),
    );

    if (response.statusCode != 204) {
      throw Exception('Failed to delete layout: ${response.body}');
    }
  }

  static Future<Map<String, dynamic>> generateHouse(Map data) async {
    final response = await _send(
      '/generate',
      (uri) => http.post(
        uri,
        headers: _headers(jsonBody: true),
        body: jsonEncode(data),
      ),
    );

    return _decodeJson(response);
  }

  /// Generates a floor-plan program from a natural-language [prompt] using the
  /// backend's Gemini integration. Uses a longer timeout because the model
  /// call can take several seconds.
  static Future<Map<String, dynamic>> generatePlanWithAI(String prompt) async {
    Object? lastError;
    for (final base in _candidateBaseUrls()) {
      final uri = Uri.parse('$base/ai/generate-plan');
      try {
        final response = await http
            .post(
              uri,
              headers: _headers(jsonBody: true),
              body: jsonEncode({'prompt': prompt}),
            )
            .timeout(const Duration(seconds: 60));
        return _decodeJson(response);
      } on TimeoutException {
        lastError = Exception('AI request timed out at $base');
      } on http.ClientException catch (error) {
        lastError = Exception(
          'Cannot connect to server at $base. ${error.message}',
        );
      }
    }

    throw Exception('$lastError. Tried: ${_candidateBaseUrls().join(', ')}');
  }

  /// Conversational edit: send the current program + a natural-language
  /// instruction and get an updated program back from Gemini.
  static Future<Map<String, dynamic>> editPlanWithAI({
    required String prompt,
    required Map<String, dynamic> currentProgram,
  }) async {
    Object? lastError;
    for (final base in _candidateBaseUrls()) {
      final uri = Uri.parse('$base/ai/edit-plan');
      try {
        final response = await http
            .post(
              uri,
              headers: _headers(jsonBody: true),
              body: jsonEncode({
                'prompt': prompt,
                'currentProgram': currentProgram,
              }),
            )
            .timeout(const Duration(seconds: 60));
        return _decodeJson(response);
      } on TimeoutException {
        lastError = Exception('AI edit timed out at $base');
      } on http.ClientException catch (error) {
        lastError = Exception(
          'Cannot connect to server at $base. ${error.message}',
        );
      }
    }

    throw Exception('$lastError. Tried: ${_candidateBaseUrls().join(', ')}');
  }
}
