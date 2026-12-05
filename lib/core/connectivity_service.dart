import 'dart:io';
import 'package:flutter/foundation.dart';

/// Lightweight cross-platform connectivity tracker updated reactively by ApiClient
/// and manual retry checks (zero platform-channel overhead across Android, iOS, and tests).
class ConnectivityService extends ChangeNotifier {
  static final ConnectivityService _instance = ConnectivityService._internal();
  factory ConnectivityService() => _instance;
  ConnectivityService._internal();

  bool _isOffline = false;
  DateTime? _lastOfflineAt;

  bool get isOffline => _isOffline;
  DateTime? get lastOfflineAt => _lastOfflineAt;

  void markOffline() {
    _lastOfflineAt = DateTime.now();
    if (!_isOffline) {
      _isOffline = true;
      notifyListeners();
    }
  }

  void markOnline() {
    if (_isOffline) {
      _isOffline = false;
      notifyListeners();
    }
  }

  /// Performs a quick DNS reachability check when the user taps "إعادة المحاولة".
  Future<bool> checkNow() async {
    if (kIsWeb) {
      markOnline();
      return true;
    }
    try {
      final result = await InternetAddress.lookup('finfamily-backend.vercel.app')
          .timeout(const Duration(seconds: 4));
      if (result.isNotEmpty && result.first.rawAddress.isNotEmpty) {
        markOnline();
        return true;
      }
    } catch (_) {
      markOffline();
    }
    return !_isOffline;
  }
}
