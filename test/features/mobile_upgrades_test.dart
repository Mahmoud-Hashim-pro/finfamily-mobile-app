import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:finfamily_mobile/config/api_config.dart';
import 'package:finfamily_mobile/config/theme.dart';
import 'package:finfamily_mobile/core/api_client.dart';
import 'package:finfamily_mobile/core/app_preferences.dart';
import 'package:finfamily_mobile/core/connectivity_service.dart';
import 'package:finfamily_mobile/core/error_handler.dart';
import 'package:finfamily_mobile/core/notification_service.dart';
import 'package:finfamily_mobile/features/shared/notifications_screen.dart';

class _MockNotificationsAdapter implements HttpClientAdapter {
  final List<Map<String, dynamic>> items;
  _MockNotificationsAdapter(this.items);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode({'items': items, 'unread_count': items.length}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

DioException _err(int status, dynamic data) {
  final req = RequestOptions(path: '/api/test');
  return DioException(
    requestOptions: req,
    type: DioExceptionType.badResponse,
    response: Response(requestOptions: req, statusCode: status, data: data),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ConnectivityService().markOnline();
  });

  group('Theme & AppPreferencesProvider', () {
    testWidgets('provides both Light and Dark Material 3 themes', (tester) async {
      expect(AppTheme.lightTheme.brightness, Brightness.light);
      expect(AppTheme.darkTheme.brightness, Brightness.dark);
    });

    test('persists theme mode, biometric lock, and notifications toggles', () async {
      final prefs = AppPreferencesProvider();
      await prefs.load();
      expect(prefs.themeMode, ThemeMode.light);
      expect(prefs.biometricLockEnabled, isFalse);
      expect(prefs.notificationsEnabled, isTrue);

      await prefs.setThemeMode(ThemeMode.dark);
      await prefs.setBiometricLockEnabled(true);
      await prefs.setNotificationsEnabled(false);

      expect(prefs.themeMode, ThemeMode.dark);
      expect(prefs.isDarkMode, isTrue);
      expect(prefs.biometricLockEnabled, isTrue);
      expect(prefs.notificationsEnabled, isFalse);

      // Reload into a fresh instance to verify SharedPreferences persistence
      final reloaded = AppPreferencesProvider();
      await reloaded.load();
      expect(reloaded.themeMode, ThemeMode.dark);
      expect(reloaded.biometricLockEnabled, isTrue);
      expect(reloaded.notificationsEnabled, isFalse);
    });
  });

  group('ConnectivityService', () {
    test('tracks offline and online transitions', () {
      final service = ConnectivityService();
      service.markOnline();
      expect(service.isOffline, isFalse);

      service.markOffline();
      expect(service.isOffline, isTrue);
      expect(service.lastOfflineAt, isNotNull);

      service.markOnline();
      expect(service.isOffline, isFalse);
    });
  });

  group('ApiConfig Legal & Notification Routes', () {
    test('derives privacy and terms URLs from baseUrl origin', () {
      expect(ApiConfig.privacyPolicyUrl, endsWith('/privacy'));
      expect(ApiConfig.termsOfServiceUrl, endsWith('/terms'));
      expect(ApiConfig.notifications, '/notifications');
      expect(ApiConfig.notificationsDeviceToken, '/notifications/device-token');
      expect(ApiConfig.walletCardTheme, '/wallet/me/card-theme');
      expect(ApiConfig.logout, '/auth/logout');
    });
  });

  group('ApiErrorHandler — Complete Arabic Translation Coverage', () {
    test('translates 429 parent login and recovery lockouts into Arabic', () {
      final loginLock = ApiErrorHandler.getErrorMessage(
        _err(429, {'detail': 'Too many failed login attempts. Account temporarily locked for 15 minutes.'}),
      );
      expect(loginLock, contains('تم حظر المحاولات مؤقتاً'));

      final recLock = ApiErrorHandler.getErrorMessage(
        _err(429, {'detail': 'Too many failed recovery code attempts. Account temporarily locked for 15 minutes.'}),
      );
      expect(recLock, contains('تم حظر المحاولات مؤقتاً'));
    });

    test('translates deactivated accounts, admin credentials, admin-frozen cards, blocked categories, and 413 payload errors', () {
      expect(
        ApiErrorHandler.getErrorMessage(_err(403, {'detail': 'Account is deactivated. Contact support.'})),
        contains('إيقاف هذا الحساب'),
      );
      expect(
        ApiErrorHandler.getErrorMessage(_err(401, {'detail': 'Invalid admin credentials.'})),
        contains('البريد الإلكتروني أو كلمة المرور غير صحيحة'),
      );
      expect(
        ApiErrorHandler.getErrorMessage(_err(403, {'detail': 'This card was frozen by an administrator and cannot be unfrozen.'})),
        contains('من قِبل الإدارة'),
      );
      expect(
        ApiErrorHandler.getErrorMessage(_err(400, {'detail': 'Gaming is a blocked category'})),
        contains('محظورة'),
      );
      expect(
        ApiErrorHandler.getErrorMessage(_err(400, {'detail': "Child doesn't have enough balance"})),
        contains('الرصيد المتاح غير كافٍ'),
      );
      expect(
        ApiErrorHandler.getErrorMessage(_err(413, {'detail': 'Payload too large (max 16KB)'})),
        contains('كبير جداً'),
      );
    });
  });

  group('Notifications Model & NotificationsScreen', () {
    test('prefers Arabic title_ar and body_ar over English fallbacks', () {
      final item = AppNotificationItem.fromJson({
        'id': 'notif-1',
        'type': 'approval',
        'severity': 'warn',
        'title': 'Chore waiting',
        'title_ar': 'مهمة بانتظار موافقتك',
        'body': 'Review chore now',
        'body_ar': 'راجع إنجاز المهمة وصرف المكافأة',
        'route': 'approvals',
      });

      expect(item.title, 'مهمة بانتظار موافقتك');
      expect(item.body, 'راجع إنجاز المهمة وصرف المكافأة');
      expect(item.severity, 'warn');
    });

    testWidgets('NotificationsScreen renders cleanly with toggle and server items', (tester) async {
      FlutterSecureStorage.setMockInitialValues(<String, String>{});
      final originalAdapter = ApiClient().dio.httpClientAdapter;
      ApiClient().dio.httpClientAdapter = _MockNotificationsAdapter([
        {
          'id': 'notif-ui-1',
          'type': 'approval',
          'severity': 'warn',
          'title': 'Chore waiting',
          'title_ar': 'مهمة جديدة بانتظار موافقتك',
          'body': 'Review chore',
          'body_ar': 'راجع إنجاز ترتيب الغرفة',
          'route': 'approvals',
        },
      ]);
      addTearDown(() {
        ApiClient().dio.httpClientAdapter = originalAdapter;
      });

      await NotificationService().clearSession();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AppPreferencesProvider()),
            ChangeNotifierProvider.value(value: NotificationService()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const NotificationsScreen(),
          ),
        ),
      );

      await tester.pump(Duration.zero);
      await tester.pump(Duration.zero);
      await tester.pumpAndSettle();
      expect(find.text('مركز الإشعارات 🔔'), findsOneWidget);
      expect(find.text('إشعارات الجهاز الفورية'), findsOneWidget);
      expect(find.text('مهمة جديدة بانتظار موافقتك'), findsOneWidget);
    });
  });
}
