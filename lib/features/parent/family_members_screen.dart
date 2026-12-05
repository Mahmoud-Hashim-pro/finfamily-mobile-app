import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/theme.dart';
import '../../core/api_client.dart';
import '../../config/api_config.dart';
import '../../core/auth_state.dart';
import '../../core/error_handler.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/custom_text_field.dart';
import '../auth/auth_input_utils.dart';

/// Normalizes a child PIN typed by the parent (Arabic-Indic / Persian digits → ASCII).
/// Returns the 6 ASCII digits, or null when the input is not a 6-digit PIN.
@visibleForTesting
String? normalizeChildPin(String raw) {
  final pin = normalizeArabicDigits(raw.trim());
  return RegExp(r'^\d{6}$').hasMatch(pin) ? pin : null;
}

class FamilyMembersScreen extends StatefulWidget {
  const FamilyMembersScreen({super.key, this.refreshSignal});

  /// Bumped by ParentNavShell when the Family tab becomes active (the tab lives in an IndexedStack).
  final ValueNotifier<int>? refreshSignal;

  @override
  State<FamilyMembersScreen> createState() => _FamilyMembersScreenState();
}

class _FamilyMembersScreenState extends State<FamilyMembersScreen> {
  String _familyCode = '---';
  String _familyName = '';
  List<dynamic> _children = [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    widget.refreshSignal?.addListener(_handleRefresh);
    _loadData();
  }

  void _handleRefresh() {
    _loadData();
  }

  @override
  void dispose() {
    widget.refreshSignal?.removeListener(_handleRefresh);
    super.dispose();
  }

  Future<void> _loadData() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final codeRes = await ApiClient().get(ApiConfig.familyCode);
      // /family/overview (parent-only) carries each child's real card_number and avatar
      final childrenRes = await ApiClient().get(ApiConfig.familyOverview);

      if (!mounted) return;
      setState(() {
        _familyCode = codeRes.data['family_code']?.toString() ?? '---';
        _familyName = codeRes.data['family_name']?.toString() ?? '';
        _children = childrenRes.data['children'] ?? [];
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = ApiErrorHandler.getErrorMessage(e);
      });
    }
  }

  Future<void> _showAddChildDialog() async {
    final createdName = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      backgroundColor: AppTheme.cardBg(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const _AddChildBottomSheet(),
    );

    if (!mounted || createdName == null || createdName.isEmpty) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('تم تسجيل $createdName وتوليد كارت ميزة بنجاح! 💳'),
        backgroundColor: AppTheme.emerald,
      ),
    );
    _loadData();
  }

  Future<void> _confirmRotateFamilyCode() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('تغيير كود العائلة 🔄', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        content: const Text(
          'هل أنت متأكد من تغيير كود العائلة؟ سيتم إلغاء الكود الحالي فوراً وسيتعين على أفراد العائلة استخدام الكود الجديد.',
          style: TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.coral),
            child: const Text('تأكيد التغيير', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      final res = await ApiClient().post(ApiConfig.familyCodeRotate);
      final newCode = res.data['family_code']?.toString() ?? '';
      if (!mounted) return;
      setState(() => _familyCode = newCode);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم تغيير كود العائلة بنجاح: $newCode 🔑'),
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
    }
  }

  Future<void> _showResetPinDialog(Map child) async {
    final childId = (child['id'] ?? '').toString();
    final childName = (child['full_name'] ?? child['name'] ?? 'الطفل').toString();

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ResetPinDialog(childId: childId, childName: childName),
    );

    if (!mounted || saved != true) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('تم إعادة تعيين رمز PIN لـ $childName بنجاح! 🔒'),
        backgroundColor: AppTheme.emerald,
      ),
    );
  }

  Future<void> _showDeleteChildDialog(Map child) async {
    final childId = (child['id'] ?? '').toString();
    final childName = (child['full_name'] ?? child['name'] ?? 'الطفل').toString();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'حذف حساب $childName ⚠️',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppTheme.coral),
        ),
        content: Text(
          'هل أنت متأكد تماماً من حذف حساب $childName؟ سيتم حذف جميع بيانات الطفل ومحفظته وبطاقته وسجلاته نهائياً ولا يمكن استرجاعها.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.coral),
            child: const Text('نعم، حذف الحساب نهائياً', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      await ApiClient().delete(ApiConfig.childDelete(childId));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم حذف حساب $childName بنجاح 🗑️'),
          backgroundColor: AppTheme.emerald,
        ),
      );
      _loadData();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ApiErrorHandler.getErrorMessage(e)),
          backgroundColor: AppTheme.coral,
        ),
      );
    }
  }

  void _copyFamilyCode() {
    final code = _familyCode.trim();
    if (code.isEmpty || code == '---') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('لم يتم تحميل كود العائلة بعد'),
          backgroundColor: AppTheme.coral,
        ),
      );
      return;
    }
    Clipboard.setData(ClipboardData(text: code));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('تم نسخ كود العائلة إلى الحافظة! 📋'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthState>(context);
    final isDark = AppTheme.isDark(context);
    final hasValidCode = _familyCode.trim().isNotEmpty && _familyCode.trim() != '---';

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      appBar: AppBar(
        title: const Text('أفراد العائلة والكود'),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadData,
          color: isDark ? AppTheme.emerald : AppTheme.navy,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_errorMessage != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.coral.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.coral.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline, color: AppTheme.coral),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: const TextStyle(color: AppTheme.coral, fontSize: 13),
                          ),
                        ),
                        TextButton(
                          onPressed: _loadData,
                          child: const Text('إعادة المحاولة'),
                        ),
                      ],
                    ),
                  ),

                // Family Code Banner
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0F2D52), Color(0xFF1E3A8A)],
                    ),
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.navy.withValues(alpha: 0.25),
                        blurRadius: 14,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Text(
                        _familyName.isNotEmpty
                            ? 'كود عائلة $_familyName'
                            : 'كود العائلة الخاص بكم (Family Code)',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _familyCode,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 32,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 4,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          IconButton(
                            onPressed: hasValidCode ? _copyFamilyCode : null,
                            tooltip: 'نسخ كود العائلة',
                            icon: Icon(
                              Icons.copy,
                              color: hasValidCode ? AppTheme.gold : Colors.white24,
                            ),
                          ),
                          IconButton(
                            tooltip: 'تغيير كود العائلة',
                            onPressed: _confirmRotateFamilyCode,
                            icon: const Icon(Icons.autorenew, color: Colors.white70),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'أعطِ هذا الكود لأولادك ليسجلوا به في تطبيق الهاتف مع الـ PIN الخاص بهم.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white60, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'أعضاء العائلة المسجلين:',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.titleColor(context),
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _showAddChildDialog,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('إضافة طفل'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Parent Card
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppTheme.cardBg(context),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppTheme.borderColor(context)),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 24,
                        backgroundColor: (isDark ? AppTheme.emerald : AppTheme.navy)
                            .withValues(alpha: 0.14),
                        child: Icon(
                          Icons.person_rounded,
                          color: isDark ? AppTheme.emerald : AppTheme.navy,
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              auth.user?['full_name'] ?? 'ولي الأمر',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: AppTheme.titleColor(context),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'ولي الأمر (المسؤول)',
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

                // Children List or Empty State
                if (_isLoading)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: CircularProgressIndicator(),
                    ),
                  )
                else if (_children.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: AppTheme.cardBg(context),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppTheme.borderColor(context)),
                    ),
                    child: Column(
                      children: [
                        const Text('🧒', style: TextStyle(fontSize: 36)),
                        const SizedBox(height: 8),
                        Text(
                          'لا يوجد أطفال مسجلون في هذه العائلة بعد',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: AppTheme.titleColor(context),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'اضغط على زر "إضافة طفل" بالأعلى لإنشاء أول حساب',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: AppTheme.subtitleColor(context)),
                        ),
                      ],
                    ),
                  )
                else
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _children.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final c = _children[index];
                      // The real (masked) card number from the child's wallet — never derived from the id
                      final cardNumber = c['card_number']?.toString() ?? '';
                      final avatar = childAvatarOf(c is Map ? c : null);

                      return Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppTheme.cardBg(context),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: AppTheme.borderColor(context)),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 24,
                              backgroundColor: AppTheme.emerald.withValues(alpha: 0.14),
                              child: Text(avatar, style: const TextStyle(fontSize: 26)),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    (c['full_name'] ?? 'بطل مالي').toString(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                      color: AppTheme.titleColor(context),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'بطل مالي',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppTheme.subtitleColor(context),
                                    ),
                                  ),
                                  if (cardNumber.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      cardNumber,
                                      style: const TextStyle(
                                        fontSize: 10,
                                        color: AppTheme.textMuted,
                                        fontFamily: 'monospace',
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            PopupMenuButton<String>(
                              icon: Icon(Icons.more_vert, color: AppTheme.titleColor(context)),
                              onSelected: (val) {
                                if (val == 'reset_pin') {
                                  _showResetPinDialog(c);
                                } else if (val == 'delete_child') {
                                  _showDeleteChildDialog(c);
                                }
                              },
                              itemBuilder: (ctx) => [
                                PopupMenuItem(
                                  value: 'reset_pin',
                                  child: Row(
                                    children: [
                                      Icon(Icons.lock_reset, size: 18, color: AppTheme.titleColor(ctx)),
                                      const SizedBox(width: 8),
                                      const Text('إعادة تعيين PIN'),
                                    ],
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: 'delete_child',
                                  child: Row(
                                    children: [
                                      Icon(Icons.delete_outline, size: 18, color: AppTheme.coral),
                                      SizedBox(width: 8),
                                      Text('حذف الحساب', style: TextStyle(color: AppTheme.coral)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AddChildBottomSheet extends StatefulWidget {
  const _AddChildBottomSheet();

  @override
  State<_AddChildBottomSheet> createState() => _AddChildBottomSheetState();
}

class _AddChildBottomSheetState extends State<_AddChildBottomSheet> {
  final _nameController = TextEditingController();
  final _pinController = TextEditingController();
  String _selectedAvatar = '👦';
  bool _obscurePin = true;
  bool _isSubmitting = false;
  String? _dialogError;

  @override
  void dispose() {
    _nameController.dispose();
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameController.text.trim();
    // Arabic-Indic digits are accepted and sent as ASCII (C6)
    final pin = normalizeChildPin(_pinController.text);

    if (name.isEmpty) {
      setState(() => _dialogError = 'يرجى إدخال اسم الطفل');
      return;
    }
    if (pin == null) {
      setState(() => _dialogError = 'رمز الـ PIN يجب أن يتكون من 6 أرقام');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _dialogError = null;
    });

    try {
      await ApiClient().post(
        ApiConfig.createChild,
        data: {
          'full_name': name,
          'pin': pin,
          'avatar': _selectedAvatar,
        },
      );
      if (!mounted) return;
      Navigator.pop(context, name);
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
      child: Padding(
        padding: EdgeInsets.only(
          left: 24,
          right: 24,
          top: 24,
          bottom: MediaQuery.of(context).viewInsets.bottom + 24,
        ),
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'إضافة بطل مالي جديد 🧒',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.titleColor(context),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: _isSubmitting ? null : () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'سيتم إنشاء حساب للطفل وتوليد كارت ميزة افتراضي له فوراً',
                style: TextStyle(fontSize: 12, color: AppTheme.subtitleColor(context)),
              ),
              const SizedBox(height: 16),
              if (_dialogError != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.coral.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _dialogError!,
                    style: const TextStyle(color: AppTheme.coral, fontSize: 12),
                  ),
                ),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
                runSpacing: 8,
                children: ['👦', '👧', '🦁', '🚀', '⭐'].map((emoji) {
                  final isSelected = _selectedAvatar == emoji;
                  return GestureDetector(
                    onTap: () => setState(() => _selectedAvatar = emoji),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? AppTheme.emerald.withValues(alpha: 0.2)
                            : AppTheme.scaffoldBg(context),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isSelected ? AppTheme.emerald : AppTheme.borderColor(context),
                          width: 2,
                        ),
                      ),
                      child: Text(emoji, style: const TextStyle(fontSize: 26)),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              CustomTextField(
                controller: _nameController,
                label: 'اسم الطفل بالكامل',
                hint: 'مثلاً: عمر أحمد',
              ),
              const SizedBox(height: 12),
              CustomTextField(
                controller: _pinController,
                label: 'رمز PIN الخاص به (6 أرقام)',
                hint: '123456',
                keyboardType: TextInputType.number,
                obscureText: _obscurePin,
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePin ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                    size: 18,
                  ),
                  onPressed: () => setState(() => _obscurePin = !_obscurePin),
                ),
              ),
              const SizedBox(height: 24),
              CustomButton(
                text: 'إنشاء حساب الطفل والكارت',
                backgroundColor: AppTheme.emerald,
                isLoading: _isSubmitting,
                onPressed: _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ResetPinDialog extends StatefulWidget {
  final String childId;
  final String childName;

  const _ResetPinDialog({
    required this.childId,
    required this.childName,
  });

  @override
  State<_ResetPinDialog> createState() => _ResetPinDialogState();
}

class _ResetPinDialogState extends State<_ResetPinDialog> {
  final _pinController = TextEditingController();
  bool _obscurePin = true;
  bool _isSubmitting = false;
  String? _dialogError;

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final pin = normalizeChildPin(_pinController.text);
    if (pin == null) {
      setState(() => _dialogError = 'يجب أن يتكون رمز PIN من 6 أرقام');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _dialogError = null;
    });

    try {
      await ApiClient().post(
        ApiConfig.childResetPin(widget.childId),
        data: {'new_pin': pin},
      );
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
          'إعادة تعيين PIN لـ ${widget.childName} 🔒',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'أدخل رمز PIN جديد مكوّن من 6 أرقام للطفل:',
                style: TextStyle(fontSize: 12, color: AppTheme.subtitleColor(context)),
              ),
              const SizedBox(height: 12),
              if (_dialogError != null) ...[
                Text(_dialogError!, style: const TextStyle(color: AppTheme.coral, fontSize: 12)),
                const SizedBox(height: 8),
              ],
              TextField(
                controller: _pinController,
                keyboardType: TextInputType.number,
                maxLength: 6,
                obscureText: _obscurePin,
                decoration: InputDecoration(
                  labelText: 'رمز PIN الجديد',
                  prefixIcon: const Icon(Icons.pin, color: AppTheme.navy),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePin ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                      size: 18,
                    ),
                    onPressed: () => setState(() => _obscurePin = !_obscurePin),
                  ),
                  filled: true,
                  fillColor: AppTheme.scaffoldBg(context),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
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
                : const Text('حفظ الرمز الجديد'),
          ),
        ],
      ),
    );
  }
}
