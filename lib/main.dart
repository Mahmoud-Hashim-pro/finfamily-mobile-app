import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'config/theme.dart';
import 'core/app_preferences.dart';
import 'core/auth_state.dart';
import 'core/biometric_service.dart';
import 'core/connectivity_service.dart';
import 'core/notification_service.dart';
import 'core/update_checker.dart';
import 'features/auth/splash_screen.dart';
import 'features/auth/role_select_screen.dart';

/// Root navigator: lets the app leave any parent/child/admin shell when the session is invalidated (C4).
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();
final GlobalKey<ScaffoldMessengerState> rootScaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);
  await NotificationService().initialize();
  runApp(
    MultiProvider(
      providers: [
        // Eager: session verification starts at launch and overlaps the splash delay
        ChangeNotifierProvider(create: (_) => AuthState(), lazy: false),
        ChangeNotifierProvider(create: (_) => AppPreferencesProvider(), lazy: false),
        ChangeNotifierProvider.value(value: NotificationService()),
        ChangeNotifierProvider.value(value: ConnectivityService()),
      ],
      child: const FinFamilyApp(),
    ),
  );
}

class FinFamilyApp extends StatefulWidget {
  /// First screen; defaults to the splash screen (overridable for tests).
  final Widget? home;

  const FinFamilyApp({super.key, this.home});

  @override
  State<FinFamilyApp> createState() => _FinFamilyAppState();
}

class _FinFamilyAppState extends State<FinFamilyApp> with WidgetsBindingObserver {
  AuthState? _auth;
  bool _biometricLocked = false;
  bool _isAuthenticatingBiometric = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _auth = Provider.of<AuthState>(context, listen: false);
    _auth!.sessionExpired.addListener(_onSessionExpired);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _auth?.sessionExpired.removeListener(_onSessionExpired);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final prefs = _tryRead<AppPreferencesProvider>(context);
    final auth = _auth;
    if (prefs == null || auth == null) return;

    if (state == AppLifecycleState.paused &&
        prefs.biometricLockEnabled &&
        auth.status == AuthStatus.authenticated &&
        (auth.isParent || auth.isSuperAdmin)) {
      if (mounted) {
        setState(() => _biometricLocked = true);
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_biometricLocked) {
        _promptBiometricUnlock();
      } else {
        UpdateChecker.checkForUpdatesOnResume(rootNavigatorKey.currentContext);
      }
    }
  }

  T? _tryRead<T>(BuildContext ctx) {
    try {
      return Provider.of<T>(ctx, listen: false);
    } catch (_) {
      return null;
    }
  }

  Future<void> _promptBiometricUnlock() async {
    if (_isAuthenticatingBiometric) return;
    _isAuthenticatingBiometric = true;
    try {
      final ok = await BiometricService().authenticate();
      if (ok && mounted) {
        setState(() => _biometricLocked = false);
      }
    } finally {
      _isAuthenticatingBiometric = false;
    }
  }

  /// The backend invalidated the live session (expired / revoked token): return to the login root.
  void _onSessionExpired() {
    if (mounted && _biometricLocked) {
      setState(() => _biometricLocked = false);
    }
    final navigator = rootNavigatorKey.currentState;
    if (navigator == null) return;
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const RoleSelectScreen()),
      (route) => false,
    );
    rootScaffoldMessengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('انتهت صلاحية الجلسة، يرجى تسجيل الدخول مجدداً'),
          backgroundColor: AppTheme.coral,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    // Tests may pump FinFamilyApp with only AuthState in MultiProvider
    AppPreferencesProvider? prefs;
    try {
      prefs = Provider.of<AppPreferencesProvider>(context);
    } catch (_) {
      prefs = null;
    }

    return MaterialApp(
      title: 'FinFamily',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: prefs?.themeMode ?? ThemeMode.light,
      navigatorKey: rootNavigatorKey,
      scaffoldMessengerKey: rootScaffoldMessengerKey,

      // Arabic Localization & RTL configuration
      locale: const Locale('ar', 'EG'),
      supportedLocales: const [
        Locale('ar', 'EG'),
        Locale('en', 'US'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],

      builder: (context, child) {
        return Stack(
          children: [
            if (child != null) child,
            // Global Offline Status Banner
            AnimatedBuilder(
              animation: ConnectivityService(),
              builder: (ctx, _) {
                if (!ConnectivityService().isOffline) {
                  return const SizedBox.shrink();
                }
                return Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Material(
                    color: AppTheme.coral,
                    elevation: 6,
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        child: Row(
                          children: [
                            const Icon(Icons.wifi_off_rounded, color: Colors.white, size: 18),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'لا يوجد اتصال بالإنترنت حالياً',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () => ConnectivityService().checkNow(),
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: const Text(
                                'إعادة المحاولة',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            // Biometric App Lock Overlay
            if (_biometricLocked)
              Positioned.fill(
                child: Material(
                  color: const Color(0xFF02102E),
                  child: SafeArea(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ClipOval(
                              child: Image.asset(
                                'assets/icons/app_icon.png',
                                width: 88,
                                height: 88,
                                errorBuilder: (_, __, ___) => const Icon(
                                  Icons.fingerprint,
                                  size: 64,
                                  color: AppTheme.emerald,
                                ),
                              ),
                            ),
                            const SizedBox(height: 20),
                            const Text(
                              'التطبيق مقفل بالبصمة 🔒',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'قم بتأكيد هويتك عبر بصمة الإصبع أو الوجه للمتابعة.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white70, fontSize: 13),
                            ),
                            const SizedBox(height: 24),
                            ElevatedButton.icon(
                              onPressed: _promptBiometricUnlock,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.emerald,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                              ),
                              icon: const Icon(Icons.fingerprint),
                              label: const Text('فتح التطبيق'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },

      home: widget.home ?? const SplashScreen(),
    );
  }
}
