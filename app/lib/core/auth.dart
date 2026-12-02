import 'package:flutter/foundation.dart';

import 'api.dart';

class AuthState extends ChangeNotifier {
  Map<String, dynamic>? user;
  bool loading = true;

  String get role => user?['role'] ?? '';
  bool get isAdmin => role == 'super_admin' || role == 'admin';
  bool get isSuperAdmin => role == 'super_admin';
  bool can(List<String> roles) => roles.contains(role);

  Future<void> init() async {
    await api.load();
    api.onUnauthorized = () {
      api.setToken(null);
      user = null;
      notifyListeners();
    };
    if (api.token != null && api.baseUrl.isNotEmpty) {
      try {
        user = Map<String, dynamic>.from(await api.get('/auth/me'));
      } catch (_) {
        await api.setToken(null);
      }
    }
    loading = false;
    notifyListeners();
  }

  Future<void> login(String email, String password) async {
    final r = await api.post('/auth/login', {'email': email, 'password': password});
    await api.setToken(r['token']);
    user = Map<String, dynamic>.from(r['user']);
    notifyListeners();
  }

  Future<void> logout() async {
    try {
      await api.post('/auth/logout');
    } catch (_) {}
    await api.setToken(null);
    user = null;
    notifyListeners();
  }

  Future<void> refresh() async {
    user = Map<String, dynamic>.from(await api.get('/auth/me'));
    notifyListeners();
  }
}
