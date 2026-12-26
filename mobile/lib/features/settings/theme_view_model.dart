import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Uygulamanın tema (Dark Mode öncelikli + Light Mode / Sistem) ve yerel
/// bildirim tercihlerini cihazda saklayan ViewModel.
class ThemeViewModel extends ChangeNotifier {
  ThemeViewModel({ThemeMode initialMode = ThemeMode.dark})
    : _themeMode = initialMode;

  static const String _themePrefKey = 'foodlens_theme_mode_v1';
  static const String _notifPrefKey = 'foodlens_notifications_enabled_v1';

  ThemeMode _themeMode;
  bool _notificationsEnabled = true;

  ThemeMode get themeMode => _themeMode;
  bool get isDarkMode => _themeMode == ThemeMode.dark;
  bool get notificationsEnabled => _notificationsEnabled;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedMode = prefs.getString(_themePrefKey);
      if (savedMode == 'light') {
        _themeMode = ThemeMode.light;
      } else if (savedMode == 'system') {
        _themeMode = ThemeMode.system;
      } else {
        _themeMode = ThemeMode.dark;
      }
      _notificationsEnabled = prefs.getBool(_notifPrefKey) ?? true;
      notifyListeners();
    } catch (_) {
      // Widget testlerinde SharedPreferences eklentisi yoksa varsayılan Dark Mode kalır
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = switch (mode) {
        ThemeMode.light => 'light',
        ThemeMode.system => 'system',
        ThemeMode.dark => 'dark',
      };
      await prefs.setString(_themePrefKey, value);
    } catch (_) {}
  }

  Future<void> setNotificationsEnabled(bool enabled) async {
    if (_notificationsEnabled == enabled) return;
    _notificationsEnabled = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_notifPrefKey, enabled);
    } catch (_) {}
  }
}
