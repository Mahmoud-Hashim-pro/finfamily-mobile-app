import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../config/theme.dart';
import '../../config/api_config.dart';
import '../../core/api_client.dart';
import '../../core/app_preferences.dart';
import '../../core/auth_state.dart';
import '../../core/biometric_service.dart';
import '../../core/error_handler.dart';
import '../../core/notification_service.dart';
import '../../core/update_checker.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/custom_text_field.dart';
import '../auth/role_select_screen.dart';
import '../shared/notifications_screen.dart';

/// Normalizes a TOTP code typed by the parent (Arabic-Indic / Persian digits, spaces).
/// Returns the 6 ASCII digits, or null when the input is not a 6-digit code.
@visibleForTesting
String? normalizeTotpInput(String raw) {
  final code = normalizeArabicDigits(raw).replaceAll(RegExp(r'\s'), '');
  return RegExp(r'^\d{6}$').hasMatch(code) ? code : null;
}

/// Second factor for MFA disable / recovery-code regeneration:
/// a 6-digit TOTP → {'code': ...}; a recovery code (8 or 16 letters/digits, case-insensitive,
/// dashes and spaces ignored, e.g. XXXX-XXXX-XXXX-XXXX) → {'recovery_code': normalized}. Null when invalid.
@visibleForTesting
Map<String, String>? buildMfaSecondFactor(String raw) {
  final totp = normalizeTotpInput(raw);
  if (totp != null) return {'code': totp};
  final recovery = normalizeArabicDigits(raw).toUpperCase().replaceAll(RegExp(r'[\s\-‐‑–—]'), '');
  if (RegExp(r'^(?:[A-Z0-9]{8}|[A-Z0-9]{16})$').hasMatch(recovery)) {
    return {'recovery_code': recovery};
  }
  return null;
}

class ParentMfaSettingsScreen extends StatefulWidget {
  const ParentMfaSettingsScreen({super.key});

  @override
  State<ParentMfaSettingsScreen> createState() => _ParentMfaSettingsScreenState();
}

class _ParentMfaSettingsScreenState extends State<ParentMfaSettingsScreen> {
  bool _isLoading = true;
  bool _mfaEnabled = false;
  // Set when /auth/mfa/status failed: the real state is unknown, so no enable/disable controls are shown
  String? _loadError;

  // Recovery codes status
  int? _recoveryRemaining;
  int? _recoveryTotal;

  // Setup state
  bool _isSettingUp = false;
  bool _isEnabling = false;
  String? _setupSecret;
  String? _setupOtpauthUrl;
  final _totpController = TextEditingController();
  List<String> _recoveryCodes = [];

  // Biometrics & update check state
  bool _biometricsAvailable = false;
  bool _isCheckingUpdate = false;

  @override
  void initState() {
    super.initState();
    _loadMfaStatus();
    _checkBiometricsAvailability();
  }

  @override
  void dispose() {
    _totpController.dispose();
    super.dispose();
  }

  T? _maybeRead<T>(BuildContext context, {bool listen = true}) {
    try {
      return Provider.of<T>(context, listen: listen);
    } catch (_) {
      return null;
    }
  }

  Future<void> _checkBiometricsAvailability() async {
    final available = await BiometricService().isAvailable();
    if (!mounted) return;
    setState(() => _biometricsAvailable = available);
  }

  Future<void> _loadMfaStatus() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    try {
      final res = await ApiClient().get(ApiConfig.mfaStatus);
      final data = res.data;
      final enabled = data is Map && (data['mfa_enabled'] == true || data['enabled'] == true);
      if (!mounted) return;
      setState(() {
        _mfaEnabled = enabled;
        _loadError = null;
        _isLoading = false;
      });
      if (enabled) {
        await _loadRecoveryStatus();
      } else {
        if (mounted) {
          setState(() {
            _recoveryRemaining = null;
            _recoveryTotal = null;
          });
        }
      }
    } catch (e) {
      // Never guess the status from cached data: show the error with a retry instead
      if (!mounted) return;
      setState(() {
        _loadError = ApiErrorHandler.getErrorMessage(e);
        _isLoading = false;
      });
    }
  }

  Future<void> _loadRecoveryStatus() async {
    try {
      final res = await ApiClient().get(ApiConfig.mfaRecoveryStatus);
      final data = res.data;
      if (!mounted || data is! Map) return;
      setState(() {
        _recoveryRemaining = (data['remaining'] as num?)?.toInt();
        _recoveryTotal = (data['total'] as num?)?.toInt();
      });
    } catch (_) {
      // Non-blocking: recovery status badge simply stays hidden if unavailable
    }
  }

  /// C13: password accounts confirm with their password (sent exactly as typed — never trimmed, C5);
  /// Google-only accounts (no password) confirm with a fresh Google ID token instead.
  /// Returns null when the Google confirmation was cancelled or failed.
  Future<Map<String, dynamic>?> _identityProof(AuthState auth, bool usesGoogle, String password) async {
    if (!usesGoogle) return {'password': password};
    final idToken = await auth.obtainGoogleIdToken();
    if (idToken == null || idToken.isEmpty) return null;
    return {'google_id_token': idToken};
  }

  String _googleCancelledMessage(AuthState auth) =>
      auth.errorMessage ?? 'لم يتم تأكيد هويتك عبر Google، يرجى المحاولة مرة أخرى';

  Widget _googleConfirmNote(BuildContext ctx) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.scaffoldBg(ctx),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.borderColor(ctx)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.verified_user_outlined,
            size: 18,
            color: AppTheme.isDark(ctx) ? AppTheme.emerald : AppTheme.navy,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'حسابك مسجل عبر Google بدون كلمة مرور، سنطلب منك تأكيد هويتك بحساب Google عند المتابعة.',
              style: TextStyle(fontSize: 12, color: AppTheme.titleColor(ctx)),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _launchExternalUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _handleToggleBiometrics(bool enable, AppPreferencesProvider? prefs) async {
    if (prefs == null) return;
    if (!enable) {
      await prefs.setBiometricLockEnabled(false);
      return;
    }

    final available = await BiometricService().isAvailable();
    if (!mounted) return;
    if (!available) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('البصمة أو التعرف على الوجه غير مفعّلة على هذا الجهاز حالياً'),
          backgroundColor: AppTheme.coral,
        ),
      );
      return;
    }

    final verified = await BiometricService().authenticate(
      reason: 'تأكيد الهوية لتفعيل قفل البصمة لحساب FinFamily',
    );
    if (!mounted) return;
    if (verified) {
      await prefs.setBiometricLockEnabled(true);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تم تفعيل قفل التطبيق بالبصمة بنجاح 🔒'),
          backgroundColor: AppTheme.emerald,
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('لم يتم تأكيد البصمة، تم إلغاء التفعيل'),
          backgroundColor: AppTheme.navy,
        ),
      );
    }
  }

  Future<void> _handleManualUpdateCheck() async {
    if (_isCheckingUpdate) return;
    setState(() => _isCheckingUpdate = true);
    try {
      await UpdateChecker.checkForUpdates(context, force: true);
    } finally {
      if (mounted) {
        setState(() => _isCheckingUpdate = false);
      }
    }
  }

  Future<void> _startMfaSetup() async {
    final auth = Provider.of<AuthState>(context, listen: false);
    final usesGoogle = !auth.hasPassword;
    final passwordController = TextEditingController();
    String? dialogError;
    bool isSubmitting = false;

    final data = await showDialog<Map>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => PopScope(
          canPop: !isSubmitting,
          child: AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Text(
              usesGoogle ? 'تأكيد هويتك للمتابعة 🔒' : 'تأكيد كلمة المرور للمتابعة 🔒',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    usesGoogle
                        ? 'يرجى تأكيد هويتك عبر Google للبدء في ربط تطبيق التحقق بخطوتين:'
                        : 'يرجى إدخال كلمة مرور حسابك للبدء في ربط تطبيق التحقق بخطوتين:',
                    style: TextStyle(fontSize: 12, color: AppTheme.subtitleColor(ctx)),
                  ),
                  const SizedBox(height: 14),
                  if (usesGoogle)
                    _googleConfirmNote(ctx)
                  else
                    TextField(
                      controller: passwordController,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: 'كلمة المرور الحالية',
                        filled: true,
                        fillColor: AppTheme.scaffoldBg(ctx),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  if (dialogError != null) ...[
                    const SizedBox(height: 8),
                    Text(dialogError!, style: const TextStyle(color: AppTheme.coral, fontSize: 12)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              ElevatedButton(
                onPressed: isSubmitting
                    ? null
                    : () async {
                        // C5: the password is sent exactly as typed (no trim), like login/register
                        final password = passwordController.text;
                        if (!usesGoogle && password.isEmpty) {
                          setDialogState(() => dialogError = 'أدخل كلمة المرور');
                          return;
                        }
                        setDialogState(() {
                          isSubmitting = true;
                          dialogError = null;
                        });
                        try {
                          final proof = await _identityProof(auth, usesGoogle, password);
                          if (proof == null) {
                            if (!ctx.mounted) return;
                            setDialogState(() {
                              isSubmitting = false;
                              dialogError = _googleCancelledMessage(auth);
                            });
                            return;
                          }
                          final res = await ApiClient().post(ApiConfig.mfaSetup, data: proof);
                          final result = res.data is Map ? res.data as Map : const {};
                          if (ctx.mounted) {
                            Navigator.pop(ctx, result);
                          } else {
                            _onSetupStarted(result);
                          }
                        } catch (e) {
                          if (!ctx.mounted) return;
                          setDialogState(() {
                            isSubmitting = false;
                            dialogError = ApiErrorHandler.getErrorMessage(e);
                          });
                        }
                      },
                style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emerald),
                child: isSubmitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : Text(usesGoogle ? 'متابعة مع Google' : 'متابعة'),
              ),
            ],
          ),
        ),
      ),
    );
    passwordController.dispose();
    if (data != null) _onSetupStarted(data);
  }

  void _onSetupStarted(Map data) {
    if (!mounted) return;
    final rawUrl = (data['otpauth_url'] ?? data['provisioning_uri'] ?? '').toString().trim();
    setState(() {
      _isSettingUp = true;
      _setupSecret = (data['secret'] ?? data['secret_key'] ?? '').toString();
      _setupOtpauthUrl = rawUrl.isNotEmpty ? rawUrl : null;
      _totpController.clear();
    });
  }

  Future<void> _confirmEnableMfa() async {
    // In-flight guard: a double tap must not send a second /mfa/enable (it fails after the first succeeds)
    if (_isEnabling) return;
    final code = normalizeTotpInput(_totpController.text);
    if (code == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('أدخل رمز التحقق المكون من 6 أرقام من تطبيق الموثق'),
          backgroundColor: AppTheme.coral,
        ),
      );
      return;
    }

    setState(() => _isEnabling = true);
    try {
      final res = await ApiClient().post(
        ApiConfig.mfaEnable,
        data: {'code': code},
      );
      final rawCodes = ((res.data['codes'] ?? res.data['recovery_codes']) as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [];

      if (!mounted) return;
      setState(() {
        _mfaEnabled = true;
        _isSettingUp = false;
        _setupOtpauthUrl = null;
        _recoveryCodes = rawCodes;
        _totpController.clear();
      });
      // Keep the cached user (mfa_enabled) in sync for other screens
      Provider.of<AuthState>(context, listen: false).refreshCurrentUser();
      _loadRecoveryStatus();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تم تفعيل التحقق بخطوتين (2FA) بنجاح! 🔒'),
          backgroundColor: AppTheme.emerald,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ApiErrorHandler.getErrorMessage(e)),
          backgroundColor: AppTheme.coral,
        ),
      );
    } finally {
      if (mounted) setState(() => _isEnabling = false);
    }
  }

  Future<void> _disableMfa() async {
    final auth = Provider.of<AuthState>(context, listen: false);
    final usesGoogle = !auth.hasPassword;
    final passwordController = TextEditingController();
    final codeController = TextEditingController();
    bool isSubmitting = false;
    String? dialogError;

    // Not dismissible while a request runs, and the result is applied by this State (not the dialog),
    // so a successful server change is never thrown away
    final disabled = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => PopScope(
          canPop: !isSubmitting,
          child: AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Text('تعطيل التحقق بخطوتين ⚠️', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    usesGoogle
                        ? 'أدخل رمز التحقق (أو كود الاستعادة) ثم أكد هويتك عبر Google لتأكيد التعطيل:'
                        : 'أدخل كلمة المرور الحالية ورمز التحقق (أو كود الاستعادة) لتأكيد التعطيل:',
                    style: TextStyle(fontSize: 12, color: AppTheme.subtitleColor(ctx)),
                  ),
                  const SizedBox(height: 14),
                  if (usesGoogle)
                    _googleConfirmNote(ctx)
                  else
                    TextField(
                      controller: passwordController,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: 'كلمة المرور الحالية',
                        filled: true,
                        fillColor: AppTheme.scaffoldBg(ctx),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: codeController,
                    decoration: InputDecoration(
                      labelText: 'رمز التحقق (6 أرقام) أو كود الاستعادة',
                      hintText: '123456 أو XXXX-XXXX-XXXX-XXXX',
                      filled: true,
                      fillColor: AppTheme.scaffoldBg(ctx),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  if (dialogError != null) ...[
                    const SizedBox(height: 8),
                    Text(dialogError!, style: const TextStyle(color: AppTheme.coral, fontSize: 12)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              ElevatedButton(
                onPressed: isSubmitting
                    ? null
                    : () async {
                        // C5: the password is sent exactly as typed (no trim)
                        final password = passwordController.text;
                        final rawCode = codeController.text;
                        if ((!usesGoogle && password.isEmpty) || rawCode.trim().isEmpty) {
                          setDialogState(() => dialogError = usesGoogle
                              ? 'يرجى إدخال رمز التحقق'
                              : 'يرجى إدخال كلمة المرور ورمز التحقق');
                          return;
                        }
                        final secondFactor = buildMfaSecondFactor(rawCode);
                        if (secondFactor == null) {
                          setDialogState(() => dialogError =
                              'أدخل رمز تحقق من 6 أرقام أو كود استعادة بالصيغة XXXX-XXXX-XXXX-XXXX');
                          return;
                        }
                        setDialogState(() {
                          isSubmitting = true;
                          dialogError = null;
                        });

                        try {
                          final proof = await _identityProof(auth, usesGoogle, password);
                          if (proof == null) {
                            if (!ctx.mounted) return;
                            setDialogState(() {
                              isSubmitting = false;
                              dialogError = _googleCancelledMessage(auth);
                            });
                            return;
                          }
                          await ApiClient().post(ApiConfig.mfaDisable, data: {...proof, ...secondFactor});
                          if (ctx.mounted) {
                            Navigator.pop(ctx, true);
                          } else {
                            _onMfaDisabled();
                          }
                        } catch (e) {
                          if (!ctx.mounted) return;
                          setDialogState(() {
                            isSubmitting = false;
                            dialogError = ApiErrorHandler.getErrorMessage(e);
                          });
                        }
                      },
                style: ElevatedButton.styleFrom(backgroundColor: AppTheme.coral),
                child: isSubmitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('تعطيل'),
              ),
            ],
          ),
        ),
      ),
    );
    passwordController.dispose();
    codeController.dispose();
    if (disabled == true) _onMfaDisabled();
  }

  void _onMfaDisabled() {
    if (!mounted) return;
    setState(() {
      _mfaEnabled = false;
      _isSettingUp = false;
      _recoveryCodes = [];
      _recoveryRemaining = null;
      _recoveryTotal = null;
    });
    // Keep the cached user (mfa_enabled) in sync for other screens
    Provider.of<AuthState>(context, listen: false).refreshCurrentUser();

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('تم تعطيل التحقق بخطوتين بنجاح'),
        backgroundColor: AppTheme.navy,
      ),
    );
  }

  Future<void> _regenerateRecoveryCodes() async {
    final auth = Provider.of<AuthState>(context, listen: false);
    final usesGoogle = !auth.hasPassword;
    final passwordController = TextEditingController();
    final codeController = TextEditingController();
    bool isSubmitting = false;
    String? dialogError;

    // The server deletes the old codes and returns the new ones only once: the dialog cannot be
    // dismissed mid-request and the codes are always handed back to this State
    final codes = await showDialog<List<String>>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => PopScope(
          canPop: !isSubmitting,
          child: AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Text('توليد أكواد استعادة جديدة 🔑', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    usesGoogle
                        ? 'لتوليد أكواد جديدة، أدخل رمز التحقق الحالي من التطبيق ثم أكد هويتك عبر Google:'
                        : 'لتوليد أكواد جديدة، أدخل كلمة المرور ورمز التحقق الحالي من التطبيق:',
                    style: TextStyle(fontSize: 12, color: AppTheme.subtitleColor(ctx)),
                  ),
                  const SizedBox(height: 14),
                  if (usesGoogle)
                    _googleConfirmNote(ctx)
                  else
                    TextField(
                      controller: passwordController,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: 'كلمة المرور الحالية',
                        filled: true,
                        fillColor: AppTheme.scaffoldBg(ctx),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: codeController,
                    decoration: InputDecoration(
                      labelText: 'رمز التحقق (6 أرقام) أو كود استعادة قديم',
                      hintText: '123456 أو XXXX-XXXX-XXXX-XXXX',
                      filled: true,
                      fillColor: AppTheme.scaffoldBg(ctx),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  if (dialogError != null) ...[
                    const SizedBox(height: 8),
                    Text(dialogError!, style: const TextStyle(color: AppTheme.coral, fontSize: 12)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              ElevatedButton(
                onPressed: isSubmitting
                    ? null
                    : () async {
                        // C5: the password is sent exactly as typed (no trim)
                        final password = passwordController.text;
                        final rawCode = codeController.text;
                        if ((!usesGoogle && password.isEmpty) || rawCode.trim().isEmpty) {
                          setDialogState(() => dialogError = usesGoogle
                              ? 'يرجى إدخال رمز التحقق'
                              : 'يرجى إدخال كلمة المرور ورمز التحقق');
                          return;
                        }
                        final secondFactor = buildMfaSecondFactor(rawCode);
                        if (secondFactor == null) {
                          setDialogState(() => dialogError =
                              'أدخل رمز تحقق من 6 أرقام أو كود استعادة بالصيغة XXXX-XXXX-XXXX-XXXX');
                          return;
                        }
                        setDialogState(() {
                          isSubmitting = true;
                          dialogError = null;
                        });

                        try {
                          final proof = await _identityProof(auth, usesGoogle, password);
                          if (proof == null) {
                            if (!ctx.mounted) return;
                            setDialogState(() {
                              isSubmitting = false;
                              dialogError = _googleCancelledMessage(auth);
                            });
                            return;
                          }
                          final res = await ApiClient().post(
                            ApiConfig.mfaRecoveryRegenerate,
                            data: {...proof, ...secondFactor},
                          );
                          final rawCodes = ((res.data['codes'] ?? res.data['recovery_codes']) as List<dynamic>?)
                                  ?.map((e) => e.toString())
                                  .toList() ??
                              <String>[];

                          if (ctx.mounted) {
                            Navigator.pop(ctx, rawCodes);
                          } else {
                            _onRecoveryCodesRegenerated(rawCodes);
                          }
                        } catch (e) {
                          if (!ctx.mounted) return;
                          setDialogState(() {
                            isSubmitting = false;
                            dialogError = ApiErrorHandler.getErrorMessage(e);
                          });
                        }
                      },
                style: ElevatedButton.styleFrom(backgroundColor: AppTheme.navy),
                child: isSubmitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('توليد'),
              ),
            ],
          ),
        ),
      ),
    );
    passwordController.dispose();
    codeController.dispose();
    if (codes != null) _onRecoveryCodesRegenerated(codes);
  }

  void _onRecoveryCodesRegenerated(List<String> codes) {
    if (!mounted) return;
    setState(() {
      _recoveryCodes = codes;
    });
    _loadRecoveryStatus();

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('تم توليد أكواد استعادة جديدة بنجاح! احفظها في مكان آمن 🔑'),
        backgroundColor: AppTheme.emerald,
      ),
    );
  }

  Future<void> _showChangePasswordDialog() async {
    final auth = Provider.of<AuthState>(context, listen: false);
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ChangePasswordDialog(usesGoogle: !auth.hasPassword),
    );

    if (!mounted || changed != true) return;
    // Backend revokes active sessions (token_version bump) after password change
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('تم تحديث كلمة المرور بنجاح! يرجى تسجيل الدخول مجدداً 🔑'),
        backgroundColor: AppTheme.emerald,
      ),
    );
    await auth.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const RoleSelectScreen()),
      (route) => false,
    );
  }

  Future<void> _showDeleteAccountDialog() async {
    final auth = Provider.of<AuthState>(context, listen: false);
    final usesGoogle = !auth.hasPassword;
    final passwordController = TextEditingController();
    final mfaController = TextEditingController();
    bool isSubmitting = false;
    String? dialogError;

    try {
      final deleted = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) => PopScope(
            canPop: !isSubmitting,
            child: AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: const Row(
                children: [
                  Icon(Icons.warning_amber_rounded, color: AppTheme.coral, size: 28),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'حذف الحساب نهائياً ⚠️',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppTheme.coral),
                    ),
                  ),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'تحذير حرج: سيؤدي هذا الإجراء إلى حذف حسابك وحسابات جميع الأطفال، وإلغاء جميع البطاقات والمحافظ والبيانات المالية نهائياً بدون إمكانية للاسترجاع.',
                      style: TextStyle(fontSize: 12, height: 1.4, color: AppTheme.titleColor(ctx)),
                    ),
                    const SizedBox(height: 14),
                    if (dialogError != null)
                      Container(
                        padding: const EdgeInsets.all(8),
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: AppTheme.coral.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          dialogError!,
                          style: const TextStyle(color: AppTheme.coral, fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ),
                    if (usesGoogle)
                      _googleConfirmNote(ctx)
                    else
                      TextField(
                        controller: passwordController,
                        obscureText: true,
                        decoration: InputDecoration(
                          labelText: 'كلمة المرور الحالية للتأكيد',
                          prefixIcon: const Icon(Icons.lock_outline, color: AppTheme.navy),
                          filled: true,
                          fillColor: AppTheme.scaffoldBg(ctx),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    if (_mfaEnabled) ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: mfaController,
                        textCapitalization: TextCapitalization.characters,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: InputDecoration(
                          labelText: 'رمز التحقق (2FA) أو كود الاستعادة',
                          hintText: '123456 أو XXXX-XXXX-XXXX-XXXX',
                          prefixIcon: const Icon(Icons.security, color: AppTheme.emerald),
                          filled: true,
                          fillColor: AppTheme.scaffoldBg(ctx),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSubmitting ? null : () => Navigator.pop(ctx, false),
                  child: const Text('إلغاء'),
                ),
                ElevatedButton(
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          // C5: preserve password whitespace exactly as typed
                          final pwd = passwordController.text;
                          final mfaRaw = mfaController.text;

                          if (!usesGoogle && pwd.isEmpty) {
                            setDialogState(() => dialogError = 'يرجى إدخال كلمة المرور لتأكيد الحذف');
                            return;
                          }

                          String? normalizedMfaCode;
                          if (_mfaEnabled) {
                            final secondFactor = buildMfaSecondFactor(mfaRaw);
                            if (secondFactor == null) {
                              setDialogState(() => dialogError =
                                  'أدخل رمز تحقق من 6 أرقام أو كود استعادة بالصيغة XXXX-XXXX-XXXX-XXXX');
                              return;
                            }
                            normalizedMfaCode = AuthState.normalizeMfaCode(mfaRaw);
                          }

                          setDialogState(() {
                            isSubmitting = true;
                            dialogError = null;
                          });

                          try {
                            final proof = await _identityProof(auth, usesGoogle, pwd);
                            if (proof == null) {
                              if (!ctx.mounted) return;
                              setDialogState(() {
                                isSubmitting = false;
                                dialogError = _googleCancelledMessage(auth);
                              });
                              return;
                            }

                            await ApiClient().delete(
                              ApiConfig.deleteAccount,
                              data: {
                                ...proof,
                                if (_mfaEnabled && normalizedMfaCode != null) 'mfa_code': normalizedMfaCode,
                              },
                            );

                            if (ctx.mounted) Navigator.pop(ctx, true);
                          } catch (e) {
                            if (ctx.mounted) {
                              setDialogState(() {
                                isSubmitting = false;
                                dialogError = ApiErrorHandler.getErrorMessage(e);
                              });
                            }
                          }
                        },
                  style: ElevatedButton.styleFrom(backgroundColor: AppTheme.coral),
                  child: isSubmitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text(
                          'حذف الحساب نهائياً',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                        ),
                ),
              ],
            ),
          ),
        ),
      );

      if (deleted == true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تم حذف الحساب والبيانات العائلية نهائياً 👋'),
            backgroundColor: AppTheme.navy,
          ),
        );
        await auth.logout();
        if (mounted) {
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (_) => const RoleSelectScreen()),
            (route) => false,
          );
        }
      }
    } finally {
      passwordController.dispose();
      mfaController.dispose();
    }
  }

  Widget _scrollableState(Widget child) {
    return LayoutBuilder(
      builder: (ctx, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(child: child),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = _maybeRead<AuthState>(context);
    final prefs = _maybeRead<AppPreferencesProvider>(context);
    final notifService = _maybeRead<NotificationService>(context);
    final isDark = AppTheme.isDark(context);
    final usesGoogle = auth != null ? !auth.hasPassword : false;
    final unreadCount = notifService?.unreadCount ?? 0;

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      appBar: AppBar(
        title: const Text('إعدادات الحساب والأمان 🔒'),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadMfaStatus,
          color: isDark ? AppTheme.emerald : AppTheme.navy,
          child: _isLoading
              ? _scrollableState(
                  CircularProgressIndicator(color: isDark ? AppTheme.emerald : AppTheme.navy),
                )
              : _loadError != null
                  ? _scrollableState(
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.error_outline, color: AppTheme.coral, size: 48),
                            const SizedBox(height: 12),
                            Text(
                              'تعذر التحقق من حالة التحقق بخطوتين',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: AppTheme.titleColor(context),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _loadError!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: AppTheme.coral, fontSize: 13),
                            ),
                            const SizedBox(height: 16),
                            CustomButton(
                              text: 'إعادة المحاولة',
                              backgroundColor: AppTheme.navy,
                              onPressed: _loadMfaStatus,
                            ),
                          ],
                        ),
                      ),
                    )
                  : SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // 2FA Status Header Card
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: AppTheme.cardBg(context),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: AppTheme.borderColor(context)),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: _mfaEnabled
                                        ? AppTheme.emerald.withValues(alpha: 0.14)
                                        : AppTheme.coral.withValues(alpha: 0.14),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    _mfaEnabled ? Icons.verified_user : Icons.gpp_maybe,
                                    color: _mfaEnabled ? AppTheme.emerald : AppTheme.coral,
                                    size: 28,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _mfaEnabled ? 'التحقق بخطوتين مفعّل 🔒' : 'التحقق بخطوتين معطّل ⚠️',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 16,
                                          color: AppTheme.titleColor(context),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        _mfaEnabled
                                            ? 'حسابك العائلي محمي بواسطة تطبيق المصادقة'
                                            : 'قم بتفعيل 2FA لضمان حماية عمليات الحساب والمحفظة العائلية',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: AppTheme.subtitleColor(context),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),

                          if (!_mfaEnabled && !_isSettingUp) ...[
                            // Enable 2FA Action
                            Container(
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: AppTheme.cardBg(context),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: AppTheme.borderColor(context)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'خطوات تفعيل التحقق بخطوتين:',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                      color: AppTheme.titleColor(context),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    '1. تحميل تطبيق موثق مثل Google Authenticator أو Microsoft Authenticator.\n2. الضغط على زر "بدء التفعيل" ومسح رمز QR أو نسخ المفتاح السري.\n3. إدخال الرمز المكون من 6 أرقام لتأكيد الربط.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppTheme.subtitleColor(context),
                                      height: 1.5,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  CustomButton(
                                    text: 'بدء تفعيل التحقق بخطوتين (2FA)',
                                    backgroundColor: AppTheme.emerald,
                                    onPressed: _startMfaSetup,
                                  ),
                                ],
                              ),
                            ),
                          ],

                          if (_isSettingUp && _setupSecret != null) ...[
                            // Setup Step Card with real QR Code + manual Base32 Secret
                            Container(
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: AppTheme.cardBg(context),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: AppTheme.emerald.withValues(alpha: 0.5)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'إعداد تطبيق المصادقة:',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: AppTheme.titleColor(context),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'اضغط "فتح في تطبيق المصادقة" للإضافة تلقائياً على نفس الهاتف، أو انسخ المفتاح السري وأضفه يدوياً:',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppTheme.subtitleColor(context),
                                      height: 1.45,
                                    ),
                                  ),
                                  if (_setupOtpauthUrl != null && _setupOtpauthUrl!.isNotEmpty) ...[
                                    const SizedBox(height: 12),
                                    SizedBox(
                                      width: double.infinity,
                                      child: ElevatedButton.icon(
                                        onPressed: () async {
                                          try {
                                            final uri = Uri.parse(_setupOtpauthUrl!);
                                            final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
                                            if (!opened && context.mounted) {
                                              ScaffoldMessenger.of(context).showSnackBar(
                                                const SnackBar(
                                                  content: Text('انسخ المفتاح السري بالأسفل وأضفه يدوياً داخل تطبيق المصادقة'),
                                                ),
                                              );
                                            }
                                          } catch (_) {}
                                        },
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppTheme.navy,
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(vertical: 12),
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                        ),
                                        icon: const Icon(Icons.open_in_new, size: 18),
                                        label: const Text('فتح في تطبيق المصادقة تلقائياً 🔗'),
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 12),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                    decoration: BoxDecoration(
                                      color: AppTheme.scaffoldBg(context),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: AppTheme.borderColor(context)),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: SelectableText(
                                            _setupSecret!,
                                            style: TextStyle(
                                              fontFamily: 'monospace',
                                              fontSize: 15,
                                              fontWeight: FontWeight.bold,
                                              letterSpacing: 1.5,
                                              color: AppTheme.titleColor(context),
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          icon: Icon(
                                            Icons.copy,
                                            size: 20,
                                            color: AppTheme.titleColor(context),
                                          ),
                                          onPressed: () {
                                            Clipboard.setData(ClipboardData(text: _setupSecret!));
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              const SnackBar(
                                                content: Text('تم نسخ المفتاح السري للحافظة 📋'),
                                                duration: Duration(seconds: 2),
                                              ),
                                            );
                                          },
                                          tooltip: 'نسخ المفتاح',
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (_setupOtpauthUrl != null && _setupOtpauthUrl!.isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    Theme(
                                      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                                      child: ExpansionTile(
                                        tilePadding: EdgeInsets.zero,
                                        title: Text(
                                          'أو مسح رمز QR من جهاز آخر (اختياري)',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: AppTheme.subtitleColor(context),
                                          ),
                                        ),
                                        children: [
                                          const SizedBox(height: 8),
                                          Center(
                                            child: Container(
                                              padding: const EdgeInsets.all(12),
                                              decoration: BoxDecoration(
                                                color: Colors.white,
                                                borderRadius: BorderRadius.circular(16),
                                                border: Border.all(color: AppTheme.cardBorder),
                                              ),
                                              child: QrImageView(
                                                data: _setupOtpauthUrl!,
                                                version: QrVersions.auto,
                                                size: 160,
                                                backgroundColor: Colors.white,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                        ],
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 18),
                                  Text(
                                    'أدخل الرمز الحالي من التطبيق (6 أرقام):',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                      color: AppTheme.titleColor(context),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  TextField(
                                    controller: _totpController,
                                    keyboardType: TextInputType.number,
                                    maxLength: 6,
                                    decoration: InputDecoration(
                                      hintText: '123456',
                                      filled: true,
                                      fillColor: AppTheme.scaffoldBg(context),
                                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: OutlinedButton(
                                          onPressed: _isEnabling ? null : () => setState(() => _isSettingUp = false),
                                          child: const Text('إلغاء'),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: ElevatedButton(
                                          onPressed: _isEnabling ? null : _confirmEnableMfa,
                                          style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emerald),
                                          child: _isEnabling
                                              ? const SizedBox(
                                                  width: 16,
                                                  height: 16,
                                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                                )
                                              : const Text('تأكيد وتفعيل'),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],

                          if (_mfaEnabled) ...[
                            // MFA Enabled Options + Recovery Codes Status Badge
                            Container(
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: AppTheme.cardBg(context),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: AppTheme.borderColor(context)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'أكواد استعادة الطوارئ (Recovery Codes):',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                      color: AppTheme.titleColor(context),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'تستخدم هذه الأكواد لتسجيل الدخول في حال فقدت هاتفك أو تطبيق الموثق.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppTheme.subtitleColor(context),
                                    ),
                                  ),
                                  if (_recoveryRemaining != null && _recoveryTotal != null) ...[
                                    const SizedBox(height: 10),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: (_recoveryRemaining! <= 2 ? AppTheme.coral : AppTheme.emerald)
                                            .withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: (_recoveryRemaining! <= 2 ? AppTheme.coral : AppTheme.emerald)
                                              .withValues(alpha: 0.4),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.vpn_key_outlined,
                                            size: 16,
                                            color: _recoveryRemaining! <= 2 ? AppTheme.coral : AppTheme.emerald,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            'الأكواد الاحتياطية المتبقية: $_recoveryRemaining / $_recoveryTotal',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: _recoveryRemaining! <= 2 ? AppTheme.coral : AppTheme.emerald,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 14),
                                  if (_recoveryCodes.isNotEmpty) ...[
                                    Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: AppTheme.scaffoldBg(context),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(color: AppTheme.borderColor(context)),
                                      ),
                                      child: Column(
                                        children: [
                                          for (var code in _recoveryCodes)
                                            Padding(
                                              padding: const EdgeInsets.symmetric(vertical: 4),
                                              child: Row(
                                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                children: [
                                                  Expanded(
                                                    child: SelectableText(
                                                      code,
                                                      style: TextStyle(
                                                        fontFamily: 'monospace',
                                                        fontSize: 14,
                                                        fontWeight: FontWeight.bold,
                                                        color: AppTheme.titleColor(context),
                                                      ),
                                                    ),
                                                  ),
                                                  IconButton(
                                                    icon: const Icon(Icons.copy, size: 16),
                                                    onPressed: () {
                                                      Clipboard.setData(ClipboardData(text: code));
                                                      ScaffoldMessenger.of(context).showSnackBar(
                                                        SnackBar(content: Text('تم نسخ $code')),
                                                      );
                                                    },
                                                  ),
                                                ],
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                  ],
                                  OutlinedButton.icon(
                                    onPressed: _regenerateRecoveryCodes,
                                    icon: const Icon(Icons.refresh, size: 18),
                                    label: const Text('توليد أكواد استعادة جديدة'),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: isDark ? AppTheme.emerald : AppTheme.navy,
                                      side: BorderSide(color: isDark ? AppTheme.emerald : AppTheme.navy),
                                    ),
                                  ),
                                  const SizedBox(height: 20),
                                  const Divider(),
                                  const SizedBox(height: 12),
                                  CustomButton(
                                    text: 'تعطيل التحقق بخطوتين (2FA)',
                                    backgroundColor: AppTheme.coral,
                                    onPressed: _disableMfa,
                                  ),
                                ],
                              ),
                            ),
                          ],

                          const SizedBox(height: 20),
                          // Change / Set Password Card (POST /api/auth/parent/change-password)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: AppTheme.cardBg(context),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: AppTheme.borderColor(context)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      Icons.password_rounded,
                                      color: isDark ? AppTheme.emerald : AppTheme.navy,
                                      size: 22,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        usesGoogle
                                            ? 'تعيين كلمة مرور للحساب 🔑'
                                            : 'تغيير كلمة المرور 🔑',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                          color: AppTheme.titleColor(context),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  usesGoogle
                                      ? 'حسابك مرتبط بـ Google حالياً؛ يمكنك تعيين كلمة مرور إضافية للدخول بالبريد الإلكتروني في أي وقت.'
                                      : 'حدّث كلمة مرور حسابك بشكل دوري لحماية بيانات العائلة. سيتم تسجيل الخروج من الأجهزة الأخرى تلقائياً.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.subtitleColor(context),
                                  ),
                                ),
                                const SizedBox(height: 14),
                                OutlinedButton.icon(
                                  onPressed: _showChangePasswordDialog,
                                  icon: const Icon(Icons.key_outlined, size: 18),
                                  label: Text(usesGoogle ? 'تعيين كلمة مرور الآن' : 'تغيير كلمة المرور'),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: isDark ? AppTheme.emerald : AppTheme.navy,
                                    side: BorderSide(color: isDark ? AppTheme.emerald : AppTheme.navy),
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 20),
                          // App Preferences & Appearance Settings Card
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              color: AppTheme.cardBg(context),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: AppTheme.borderColor(context)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                                  child: Text(
                                    'تفضيلات التطبيق والمظهر ⚙️',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                      color: AppTheme.titleColor(context),
                                    ),
                                  ),
                                ),
                                SwitchListTile(
                                  secondary: Icon(
                                    isDark ? Icons.dark_mode_rounded : Icons.light_mode_outlined,
                                    color: isDark ? AppTheme.gold : AppTheme.navy,
                                  ),
                                  title: Text(
                                    'الوضع الليلي (Dark Mode)',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.titleColor(context),
                                    ),
                                  ),
                                  subtitle: Text(
                                    'مظهر مريح للعين في الإضاءة المنخفضة',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: AppTheme.subtitleColor(context),
                                    ),
                                  ),
                                  value: prefs?.isDarkMode ?? isDark,
                                  activeColor: AppTheme.emerald,
                                  onChanged: prefs == null
                                      ? null
                                      : (val) => prefs.setThemeMode(val ? ThemeMode.dark : ThemeMode.light),
                                ),
                                const Divider(height: 1, indent: 20, endIndent: 20),
                                SwitchListTile(
                                  secondary: Icon(
                                    Icons.fingerprint_rounded,
                                    color: _biometricsAvailable ? AppTheme.emerald : AppTheme.textMuted,
                                  ),
                                  title: Text(
                                    'قفل التطبيق بالبصمة / الوجه',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.titleColor(context),
                                    ),
                                  ),
                                  subtitle: Text(
                                    _biometricsAvailable
                                        ? 'طلب تأكيد البصمة عند العودة للتطبيق'
                                        : 'يتطلب تفعيل البصمة أو Face ID في إعدادات الجهاز',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: AppTheme.subtitleColor(context),
                                    ),
                                  ),
                                  value: prefs?.biometricLockEnabled ?? false,
                                  activeColor: AppTheme.emerald,
                                  onChanged: prefs == null
                                      ? null
                                      : (val) => _handleToggleBiometrics(val, prefs),
                                ),
                                const Divider(height: 1, indent: 20, endIndent: 20),
                                ListTile(
                                  leading: const Icon(
                                    Icons.notifications_active_outlined,
                                    color: AppTheme.blue,
                                  ),
                                  title: Text(
                                    'مركز الإشعارات والتنبيهات',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.titleColor(context),
                                    ),
                                  ),
                                  subtitle: Text(
                                    'إدارة تنبيهات الموافقات والمصروف والأمان',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: AppTheme.subtitleColor(context),
                                    ),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (unreadCount > 0)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: AppTheme.coral,
                                            borderRadius: BorderRadius.circular(12),
                                          ),
                                          child: Text(
                                            '$unreadCount',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      const SizedBox(width: 6),
                                      const Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted),
                                    ],
                                  ),
                                  onTap: () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(builder: (_) => const NotificationsScreen()),
                                    );
                                  },
                                ),
                                const Divider(height: 1, indent: 20, endIndent: 20),
                                ListTile(
                                  leading: Icon(
                                    Icons.privacy_tip_outlined,
                                    color: AppTheme.subtitleColor(context),
                                  ),
                                  title: Text(
                                    'سياسة الخصوصية وحماية البيانات',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.titleColor(context),
                                    ),
                                  ),
                                  trailing: const Icon(Icons.open_in_new, size: 17, color: AppTheme.textMuted),
                                  onTap: () => _launchExternalUrl(ApiConfig.privacyPolicyUrl),
                                ),
                                ListTile(
                                  leading: Icon(
                                    Icons.description_outlined,
                                    color: AppTheme.subtitleColor(context),
                                  ),
                                  title: Text(
                                    'شروط الاستخدام',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.titleColor(context),
                                    ),
                                  ),
                                  trailing: const Icon(Icons.open_in_new, size: 17, color: AppTheme.textMuted),
                                  onTap: () => _launchExternalUrl(ApiConfig.termsOfServiceUrl),
                                ),
                                const Divider(height: 1, indent: 20, endIndent: 20),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'إصدار التطبيق',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: AppTheme.subtitleColor(context),
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              'v${ApiConfig.currentAppVersion} (Build ${ApiConfig.currentAppBuildNumber})',
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.bold,
                                                fontFamily: 'monospace',
                                                color: AppTheme.titleColor(context),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: _isCheckingUpdate ? null : _handleManualUpdateCheck,
                                        icon: _isCheckingUpdate
                                            ? const SizedBox(
                                                width: 14,
                                                height: 14,
                                                child: CircularProgressIndicator(strokeWidth: 2),
                                              )
                                            : const Icon(Icons.system_update_outlined, size: 16),
                                        label: const Text('التحقق من التحديثات', style: TextStyle(fontSize: 12)),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: isDark ? AppTheme.emerald : AppTheme.navy,
                                          side: BorderSide(color: AppTheme.borderColor(context)),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 20),
                          // Danger Zone: Delete Account
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: AppTheme.cardBg(context),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: AppTheme.coral.withValues(alpha: 0.35)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Row(
                                  children: [
                                    Icon(Icons.delete_forever, color: AppTheme.coral, size: 22),
                                    SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'منطقة الخطر (Danger Zone)',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                          color: AppTheme.coral,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'حذف حساب ولي الأمر وجميع بيانات العائلة نهائياً وفقاً لسياسة الخصوصية وحماية البيانات.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.subtitleColor(context),
                                  ),
                                ),
                                const SizedBox(height: 14),
                                OutlinedButton.icon(
                                  onPressed: _showDeleteAccountDialog,
                                  icon: const Icon(Icons.delete_outline, size: 18, color: AppTheme.coral),
                                  label: const Text(
                                    'حذف حساب العائلة نهائياً',
                                    style: TextStyle(color: AppTheme.coral, fontWeight: FontWeight.bold),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    side: const BorderSide(color: AppTheme.coral),
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
        ),
      ),
    );
  }
}

/// Stateful dialog for POST /api/auth/parent/change-password supporting both
/// standard password parents and Google-only parents setting their first password.
class _ChangePasswordDialog extends StatefulWidget {
  final bool usesGoogle;

  const _ChangePasswordDialog({required this.usesGoogle});

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _currentPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _isSubmitting = false;
  String? _dialogError;

  @override
  void dispose() {
    _currentPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    // C5: passwords are never trimmed
    final currentPwd = _currentPasswordController.text;
    final newPwd = _newPasswordController.text;
    final confirmPwd = _confirmPasswordController.text;

    if (!widget.usesGoogle && currentPwd.isEmpty) {
      setState(() => _dialogError = 'يرجى إدخال كلمة المرور الحالية');
      return;
    }
    if (newPwd.length < 8) {
      setState(() => _dialogError = 'كلمة المرور الجديدة يجب ألا تقل عن 8 أحرف');
      return;
    }
    if (!RegExp(r'[A-Za-z]').hasMatch(newPwd) || !RegExp(r'[0-9]').hasMatch(newPwd)) {
      setState(() => _dialogError = 'كلمة المرور الجديدة يجب أن تحتوي على حروف وأرقام معاً');
      return;
    }
    if (newPwd != confirmPwd) {
      setState(() => _dialogError = 'كلمتا المرور غير متطابقتين');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _dialogError = null;
    });

    try {
      final Map<String, dynamic> payload = {'new_password': newPwd};
      if (widget.usesGoogle) {
        final auth = Provider.of<AuthState>(context, listen: false);
        final idToken = await auth.obtainGoogleIdToken();
        if (idToken == null || idToken.isEmpty) {
          if (!mounted) return;
          setState(() {
            _isSubmitting = false;
            _dialogError = auth.errorMessage ?? 'لم يتم تأكيد هويتك عبر Google، يرجى المحاولة مرة أخرى';
          });
          return;
        }
        payload['google_id_token'] = idToken;
      } else {
        payload['current_password'] = currentPwd;
      }

      await ApiClient().post(ApiConfig.changePassword, data: payload);
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _dialogError = ApiErrorHandler.getErrorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isSubmitting,
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          widget.usesGoogle ? 'تعيين كلمة مرور جديدة 🔑' : 'تغيير كلمة المرور 🔑',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.usesGoogle
                    ? 'اختر كلمة مرور قوية من 8 أحرف على الأقل، ثم أكد هويتك بحساب Google.'
                    : 'أدخل كلمة المرور الحالية ثم كلمة المرور الجديدة:',
                style: TextStyle(fontSize: 12, color: AppTheme.subtitleColor(context)),
              ),
              const SizedBox(height: 14),
              if (!widget.usesGoogle) ...[
                TextField(
                  controller: _currentPasswordController,
                  obscureText: _obscureCurrent,
                  decoration: InputDecoration(
                    labelText: 'كلمة المرور الحالية',
                    filled: true,
                    fillColor: AppTheme.scaffoldBg(context),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscureCurrent ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                        size: 18,
                      ),
                      onPressed: () => setState(() => _obscureCurrent = !_obscureCurrent),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              TextField(
                controller: _newPasswordController,
                obscureText: _obscureNew,
                decoration: InputDecoration(
                  labelText: 'كلمة المرور الجديدة',
                  hintText: '8 أحرف على الأقل (حروف وأرقام)',
                  filled: true,
                  fillColor: AppTheme.scaffoldBg(context),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureNew ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                      size: 18,
                    ),
                    onPressed: () => setState(() => _obscureNew = !_obscureNew),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _confirmPasswordController,
                obscureText: _obscureConfirm,
                decoration: InputDecoration(
                  labelText: 'تأكيد كلمة المرور الجديدة',
                  filled: true,
                  fillColor: AppTheme.scaffoldBg(context),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureConfirm ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                      size: 18,
                    ),
                    onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
                  ),
                ),
              ),
              if (_dialogError != null) ...[
                const SizedBox(height: 10),
                Text(
                  _dialogError!,
                  style: const TextStyle(color: AppTheme.coral, fontSize: 12),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _isSubmitting ? null : () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: _isSubmitting ? null : _submit,
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emerald),
            child: _isSubmitting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : Text(widget.usesGoogle ? 'تأكيد مع Google' : 'حفظ كلمة المرور'),
          ),
        ],
      ),
    );
  }
}
