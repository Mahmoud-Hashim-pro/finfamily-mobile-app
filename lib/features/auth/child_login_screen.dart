import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/auth_state.dart';
import '../../core/api_client.dart';
import '../../core/error_handler.dart';
import '../../config/api_config.dart';
import '../../config/theme.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/custom_text_field.dart';
import '../child/child_nav_shell.dart';
import 'auth_input_utils.dart';

class ChildLoginScreen extends StatefulWidget {
  const ChildLoginScreen({super.key});

  @override
  State<ChildLoginScreen> createState() => _ChildLoginScreenState();
}

class _ChildLoginScreenState extends State<ChildLoginScreen> {
  final _familyCodeController = TextEditingController();
  final _pinController = TextEditingController();

  bool _isLookingUp = false;
  bool _obscurePin = true;
  List<dynamic>? _children;
  Map<String, dynamic>? _selectedChild;
  String? _error;

  @override
  void dispose() {
    _familyCodeController.dispose();
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _lookupFamily() async {
    final code = normalizeArabicDigits(_familyCodeController.text.trim()).toUpperCase();
    if (code.length != 6) {
      setState(() => _error = 'يرجى كتابة كود العائلة المكون من 6 خانات بالضبط');
      return;
    }

    setState(() {
      _isLookingUp = true;
      _error = null;
    });

    try {
      final res = await ApiClient().post(
        ApiConfig.childLookup,
        data: {'family_code': code},
      );

      final list = res.data['children'] as List<dynamic>? ?? [];
      if (!mounted) return;
      if (list.isEmpty) {
        setState(() {
          _error = 'لم يتم العثور على أطفال مسجلين في هذه العائلة بعد';
          _isLookingUp = false;
        });
      } else {
        setState(() {
          _children = list;
          _isLookingUp = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = ApiErrorHandler.getErrorMessage(e);
        _isLookingUp = false;
      });
    }
  }

  Future<void> _handleChildLogin() async {
    if (_selectedChild == null) return;
    // Arabic-Indic digits (٠-٩) are mapped to ASCII before validating and sending the PIN.
    // Accepts 4–6 digits to support legacy 4-digit children alongside new 6-digit PINs.
    final pin = normalizeNumericCode(_pinController.text);
    if (!RegExp(r'^[0-9]{4,6}$').hasMatch(pin)) {
      setState(() => _error = 'رمز PIN يجب أن يتكون من 4 إلى 6 أرقام');
      return;
    }

    setState(() => _error = null);
    final auth = Provider.of<AuthState>(context, listen: false);
    final success = await auth.loginChild(
      normalizeArabicDigits(_familyCodeController.text.trim()),
      _selectedChild!['id'],
      pin,
    );

    if (!mounted) return;

    if (success) {
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const ChildNavShell()),
        (route) => false,
      );
    } else if (auth.errorMessage != null) {
      setState(() => _error = auth.errorMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthState>(context);

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      appBar: AppBar(
        title: const Text('دخول الأبطال الماليين 🚀'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [AppTheme.emerald, AppTheme.emeraldDark],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.emerald.withValues(alpha: 0.35),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: const Center(
                    child: Text('🌟', style: TextStyle(fontSize: 40)),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'مرحباً يا بطل! 💳',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: AppTheme.titleColor(context),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'أدخل كود العائلة اللي بابا أو ماما عطاهولك',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: AppTheme.subtitleColor(context)),
              ),
              const SizedBox(height: 28),

              if (_error != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.coral.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.coral.withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppTheme.coral,
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Step 1: Family Code
              if (_children == null) ...[
                CustomTextField(
                  controller: _familyCodeController,
                  label: 'كود العائلة (6 أحرف أو أرقام)',
                  hint: 'مثلاً: AB12CD',
                  keyboardType: TextInputType.text,
                  prefixIcon: Icons.family_restroom,
                ),
                const SizedBox(height: 24),
                CustomButton(
                  text: 'البحث عن عائلتي',
                  backgroundColor: AppTheme.emerald,
                  isLoading: _isLookingUp,
                  onPressed: _lookupFamily,
                ),
              ] else if (_selectedChild == null) ...[
                // Step 2: Select Avatar / Profile
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'اختر حسابك:',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.titleColor(context),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        _pinController.clear();
                        setState(() {
                          _children = null;
                          _selectedChild = null;
                          _error = null;
                        });
                      },
                      child: const Text('تغيير الكود'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 16,
                    childAspectRatio: 1.05,
                  ),
                  itemCount: _children!.length,
                  itemBuilder: (context, index) {
                    final c = _children![index];
                    return GestureDetector(
                      onTap: () {
                        _pinController.clear();
                        setState(() {
                          _selectedChild = Map<String, dynamic>.from(c as Map);
                          _error = null;
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppTheme.cardBg(context),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: AppTheme.emerald.withValues(alpha: 0.5),
                            width: 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: AppTheme.emerald.withValues(alpha: 0.08),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              childAvatarOf(c),
                              style: const TextStyle(fontSize: 38),
                            ),
                            const SizedBox(height: 8),
                            // The public lookup intentionally exposes no level (privacy), so none is shown here
                            Text(
                              c['full_name'] ?? 'بطل مالي',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: AppTheme.titleColor(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ] else ...[
                // Step 3: Enter PIN
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Text(
                            childAvatarOf(_selectedChild),
                            style: const TextStyle(fontSize: 28),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              (_selectedChild!['full_name'] ?? '').toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.titleColor(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        _pinController.clear();
                        setState(() {
                          _selectedChild = null;
                          _error = null;
                        });
                      },
                      child: const Text('تغيير البطل'),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'رمز الـ PIN السري الخاص بك (4–6 أرقام)',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.titleColor(context),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _pinController,
                      keyboardType: TextInputType.number,
                      obscureText: _obscurePin,
                      maxLength: 6,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: 2),
                      decoration: InputDecoration(
                        hintText: '••••••',
                        counterText: '',
                        hintStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 14),
                        prefixIcon: Icon(
                          Icons.lock_clock_outlined,
                          color: AppTheme.emerald.withValues(alpha: 0.8),
                          size: 20,
                        ),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscurePin
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            size: 20,
                            color: AppTheme.textMuted,
                          ),
                          onPressed: () => setState(() => _obscurePin = !_obscurePin),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 28),
                CustomButton(
                  text: 'دخول إلى حسابي 🚀',
                  backgroundColor: AppTheme.emerald,
                  isLoading: auth.status == AuthStatus.loading,
                  onPressed: _handleChildLogin,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
