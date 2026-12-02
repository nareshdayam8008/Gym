import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Error returned by the API as {"error", "details", "code"}.
class ApiException implements Exception {
  final int status;
  final String message;
  final Map<String, String> details;
  final String? code;
  ApiException(this.status, this.message, [this.details = const {}, this.code]);
  @override
  String toString() => message;
}

/// HTTP client for the FastAPI backend.
///
/// On the web the app is served by the backend, so the API is same-origin.
/// On Android/iOS the server address is entered on the login screen (or baked
/// in with --dart-define=API_BASE_URL=https://gym.example.com).
class Api {
  Api._();
  static final Api instance = Api._();

  static const _defineUrl = String.fromEnvironment('API_BASE_URL');
  String baseUrl = '';
  String? token;
  VoidCallback? onUnauthorized;

  static bool get needsServerUrl => !kIsWeb && _defineUrl.isEmpty;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    token = p.getString('token');
    baseUrl = _defineUrl.isNotEmpty ? _defineUrl : (kIsWeb ? Uri.base.origin : (p.getString('server_url') ?? ''));
  }

  Future<void> setServer(String url) async {
    var u = url.trim();
    if (u.isNotEmpty && !u.startsWith('http')) u = 'https://$u';
    baseUrl = u.replaceAll(RegExp(r'/+$'), '');
    (await SharedPreferences.getInstance()).setString('server_url', baseUrl);
  }

  Future<void> setToken(String? t) async {
    token = t;
    final p = await SharedPreferences.getInstance();
    t == null ? p.remove('token') : p.setString('token', t);
  }

  Uri uri(String path, [Map<String, dynamic>? query]) {
    final q = <String, String>{};
    query?.forEach((k, v) {
      if (v != null && v.toString().isNotEmpty) q[k] = v.toString();
    });
    return Uri.parse('$baseUrl/api$path').replace(queryParameters: q.isEmpty ? null : q);
  }

  /// Authenticated image URL (Image.network can't send headers on web).
  String photoUrl(int memberId) => uri('/members/$memberId/photo', {'token': token}).toString();

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Future<dynamic> _send(String method, String path, {Object? body, Map<String, dynamic>? query}) async {
    if (baseUrl.isEmpty) throw ApiException(0, 'Enter the server address first');
    http.Response res;
    try {
      final req = http.Request(method, uri(path, query))..headers.addAll(_headers);
      if (body != null) req.body = jsonEncode(body);
      res = await http.Response.fromStream(await req.send().timeout(const Duration(seconds: 30)));
    } catch (e) {
      throw ApiException(0, 'Cannot reach the server. Check your internet connection and server address.');
    }
    dynamic data;
    try {
      data = res.body.isEmpty ? null : jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      data = null;
    }
    if (res.statusCode >= 400) {
      if (res.statusCode == 401 && !path.startsWith('/auth/login')) onUnauthorized?.call();
      final m = data is Map ? data : {};
      final details = <String, String>{};
      if (m['details'] is Map) (m['details'] as Map).forEach((k, v) => details['$k'] = '$v');
      throw ApiException(res.statusCode, m['error']?.toString() ?? 'Request failed (${res.statusCode})', details, m['code']?.toString());
    }
    return data;
  }

  Future<dynamic> get(String path, [Map<String, dynamic>? query]) => _send('GET', path, query: query);
  Future<dynamic> post(String path, [Object? body]) => _send('POST', path, body: body ?? {});
  Future<dynamic> put(String path, Object body) => _send('PUT', path, body: body);
  Future<dynamic> patch(String path, Object body) => _send('PATCH', path, body: body);
  Future<dynamic> delete(String path) => _send('DELETE', path);

  Future<Uint8List> bytes(String path, Map<String, dynamic> query) async {
    final res = await http.get(uri(path, query), headers: _headers);
    if (res.statusCode >= 400) throw ApiException(res.statusCode, 'Download failed');
    return res.bodyBytes;
  }
}

final api = Api.instance;
