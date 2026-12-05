import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists user-facing mobile preferences: ThemeMode (Light/Dark/System),
/// Biometric App Lock, and Notification preferences across Android & iOS.
class AppPreferencesProvider extends ChangeNotifier {
  static const String _keyThemeMode = 'finfamily_theme_mode';
  static const String _keyBiometricLock = 'finfamily_biometric_lock';
  static const String _keyNotificationsEnabled = 'finfamily_notifications_enabled';

  ThemeMode _themeMode = ThemeMode.light;
  bool _biometricLockEnabled = false;
  bool _notificationsEnabled = true;
  bool _loaded = false;
  // Bumped by every setter so a slower in-flight load() never overwrites a newer user choice
  int _mutations = 0;

  ThemeMode get themeMode => _themeMode;
  bool get isDarkMode => _themeMode == ThemeMode.dark;
  bool get biometricLockEnabled => _biometricLockEnabled;
  bool get notificationsEnabled => _notificationsEnabled;
  bool get loaded => _loaded;

  AppPreferencesProvider() {
    load();
  }

  Future<void> load() async {
    final startMutations = _mutations;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (startMutations != _mutations) return;
      final rawTheme = prefs.getString(_keyThemeMode) ?? 'light';
      switch (rawTheme) {
        case 'dark':
          _themeMode = ThemeMode.dark;
          break;
        case 'system':
          _themeMode = ThemeMode.system;
          break;
        default:
          _themeMode = ThemeMode.light;
      }
      _biometricLockEnabled = prefs.getBool(_keyBiometricLock) ?? false;
      _notificationsEnabled = prefs.getBool(_keyNotificationsEnabled) ?? true;
    } catch (_) {
      // Safe fallback in headless tests or unavailable storage
    } finally {
      _loaded = true;
      notifyListeners();
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _mutations++;
    _themeMode = mode;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = mode == ThemeMode.dark
          ? 'dark'
          : (mode == ThemeMode.system ? 'system' : 'light');
      await prefs.setString(_keyThemeMode, value);
    } catch (_) {}
  }

  Future<void> setBiometricLockEnabled(bool enabled) async {
    _mutations++;
    _biometricLockEnabled = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyBiometricLock, enabled);
    } catch (_) {}
  }

  Future<void> setNotificationsEnabled(bool enabled) async {
    _mutations++;
    _notificationsEnabled = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyNotificationsEnabled, enabled);
    } catch (_) {}
  }
}
