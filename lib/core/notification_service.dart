import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';
import 'api_client.dart';

class AppNotificationItem {
  final String id;
  final String type;
  final String severity;
  final String title;
  final String body;
  final String? createdAt;
  final String route;

  const AppNotificationItem({
    required this.id,
    required this.type,
    required this.severity,
    required this.title,
    required this.body,
    this.createdAt,
    required this.route,
  });

  factory AppNotificationItem.fromJson(Map<String, dynamic> json) {
    final titleAr = json['title_ar']?.toString().trim();
    final bodyAr = json['body_ar']?.toString().trim();
    return AppNotificationItem(
      id: (json['id'] ?? '').toString(),
      type: (json['type'] ?? 'info').toString(),
      severity: (json['severity'] ?? 'info').toString(),
      title: (titleAr != null && titleAr.isNotEmpty)
          ? titleAr
          : (json['title'] ?? 'إشعار جديد').toString(),
      body: (bodyAr != null && bodyAr.isNotEmpty)
          ? bodyAr
          : (json['body'] ?? '').toString(),
      createdAt: json['created_at']?.toString(),
      route: (json['route'] ?? 'dashboard').toString(),
    );
  }
}

/// Unified In-App + Native Local Push Notification Engine for Android & iOS.
/// Fetches live family/child notifications from GET /api/notifications, maintains read state,
/// and surfaces native OS alerts for newly arrived high-priority events.
class NotificationService extends ChangeNotifier {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  static const String _keyReadIds = 'finfamily_read_notification_ids';
  static const String _keyNotifiedIds = 'finfamily_os_notified_ids';
  static const String _androidChannelId = 'finfamily_alerts';
  static const String _androidChannelName = 'تنبيهات وموافقات FinFamily';

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _pluginInitialized = false;
  bool _isLoading = false;
  List<AppNotificationItem> _items = [];
  Set<String> _readIds = {};
  Set<String> _osNotifiedIds = {};
  String? _errorMessage;

  List<AppNotificationItem> get items => List.unmodifiable(_items);
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  int get unreadCount =>
      _items.where((item) => item.id.isNotEmpty && !_readIds.contains(item.id)).length;

  bool isRead(String id) => _readIds.contains(id);

  bool get _isMobilePlatform {
    if (kIsWeb) return false;
    try {
      return Platform.isAndroid || Platform.isIOS;
    } catch (_) {
      return false;
    }
  }

  Future<void> initialize() async {
    await _loadPersistedIds();
    if (_pluginInitialized || !_isMobilePlatform) return;
    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwinInit = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );
      const initSettings = InitializationSettings(
        android: androidInit,
        iOS: darwinInit,
      );
      await _plugin.initialize(initSettings);

      if (Platform.isAndroid) {
        final androidImpl = _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        await androidImpl?.requestNotificationsPermission();
        await androidImpl?.createNotificationChannel(
          const AndroidNotificationChannel(
            _androidChannelId,
            _androidChannelName,
            description: 'إشعارات المصروف والموافقات والمهام العائلية وتنبيهات الأمان',
            importance: Importance.high,
          ),
        );
      }
      _pluginInitialized = true;
    } catch (_) {
      // Headless tests / emulators without notification channel support fail safely
    }
  }

  Future<void> _loadPersistedIds() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _readIds = (prefs.getStringList(_keyReadIds) ?? const []).toSet();
      _osNotifiedIds = (prefs.getStringList(_keyNotifiedIds) ?? const []).toSet();
    } catch (_) {}
  }

  Future<void> _savePersistedIds() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_keyReadIds, _readIds.take(200).toList());
      await prefs.setStringList(_keyNotifiedIds, _osNotifiedIds.take(200).toList());
    } catch (_) {}
  }

  /// Syncs live notifications from backend and triggers local OS banners for brand-new alerts.
  Future<void> refresh({bool emitLocalAlerts = true}) async {
    if (_isLoading) return;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      if (_readIds.isEmpty && _osNotifiedIds.isEmpty) {
        await _loadPersistedIds();
      }
      final res = await ApiClient().get(ApiConfig.notifications);
      final data = res.data;
      final rawList = (data is Map ? data['items'] : (data is List ? data : null)) as List? ?? [];
      final fetched = rawList
          .whereType<Map>()
          .map((m) => AppNotificationItem.fromJson(Map<String, dynamic>.from(m)))
          .toList();

      final isFirstSync = _osNotifiedIds.isEmpty;
      _items = fetched;
      _errorMessage = null;

      bool prefsAllowNotif = true;
      try {
        final prefs = await SharedPreferences.getInstance();
        prefsAllowNotif = prefs.getBool('finfamily_notifications_enabled') ?? true;
      } catch (_) {}

      if (emitLocalAlerts && prefsAllowNotif && _pluginInitialized) {
        int fired = 0;
        for (final item in fetched) {
          if (item.id.isEmpty || _osNotifiedIds.contains(item.id) || _readIds.contains(item.id)) {
            continue;
          }
          _osNotifiedIds.add(item.id);
          // Avoid flooding OS tray on very first launch; only notify critical/warn on initial sync or up to 3 new items
          if ((!isFirstSync || item.severity == 'alert' || item.severity == 'warn') && fired < 3) {
            await showLocalNotification(
              id: item.id.hashCode & 0x7FFFFFFF,
              title: item.title,
              body: item.body,
            );
            fired++;
          }
        }
        await _savePersistedIds();
      }
    } catch (_) {
      _errorMessage = 'تعذر تحديث الإشعارات حالياً';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> showLocalNotification({
    required int id,
    required String title,
    required String body,
  }) async {
    if (!_pluginInitialized || !_isMobilePlatform) return;
    try {
      const androidDetails = AndroidNotificationDetails(
        _androidChannelId,
        _androidChannelName,
        importance: Importance.high,
        priority: Priority.high,
        icon: '@mipmap/ic_launcher',
      );
      const darwinDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );
      const details = NotificationDetails(
        android: androidDetails,
        iOS: darwinDetails,
      );
      await _plugin.show(id, title, body, details);
    } catch (_) {}
  }

  Future<void> markRead(String id) async {
    if (id.isEmpty || _readIds.contains(id)) return;
    _readIds.add(id);
    notifyListeners();
    await _savePersistedIds();
  }

  Future<void> markAllRead() async {
    for (final item in _items) {
      if (item.id.isNotEmpty) {
        _readIds.add(item.id);
      }
    }
    notifyListeners();
    await _savePersistedIds();
  }

  Future<void> clearSession() async {
    _items = [];
    _errorMessage = null;
    notifyListeners();
  }

  /// Registers a push device token (FCM/APNs) with the backend once push credentials are configured.
  Future<void> registerDeviceToken(String token, {String? deviceName}) async {
    if (token.trim().length < 10 || !_isMobilePlatform) return;
    try {
      await ApiClient().post(
        ApiConfig.notificationsDeviceToken,
        data: {
          'token': token.trim(),
          'platform': Platform.isIOS ? 'ios' : 'android',
          if (deviceName != null && deviceName.isNotEmpty) 'device_name': deviceName,
        },
      );
    } catch (_) {}
  }
}
