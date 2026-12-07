import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

class SessionStorage {
  static const String _fileName = 'session.json';
  static const String _tokenKey = 'royalnest.auth.token';

  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(),
  );

  static Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_fileName');
  }

  static Future<void> saveSession({
    required String token,
    required Map<String, dynamic> user,
  }) async {
    await _secureStorage.write(key: _tokenKey, value: token);
    final file = await _file();
    await file.writeAsString(jsonEncode({'user': user}));
  }

  static Future<Map<String, dynamic>?> loadSession() async {
    final file = await _file();
    if (!await file.exists()) return null;
    try {
      final raw = await file.readAsString();
      final data = jsonDecode(raw);
      if (data is Map<String, dynamic>) {
        return data;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  static Future<String?> getToken() async {
    final token = await _secureStorage.read(key: _tokenKey);
    if (token is String && token.isNotEmpty) {
      return token;
    }
    return null;
  }

  static Future<Map<String, dynamic>?> getUser() async {
    final session = await loadSession();
    final user = session?['user'];
    if (user is Map) {
      return user.map((k, v) => MapEntry(k.toString(), v));
    }
    return null;
  }

  static Future<void> clearSession() async {
    await _secureStorage.delete(key: _tokenKey);
    final file = await _file();
    if (await file.exists()) {
      await file.delete();
    }
  }
}
