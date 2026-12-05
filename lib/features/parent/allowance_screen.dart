import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../config/theme.dart';
import '../../core/api_client.dart';
import '../../config/api_config.dart';
import '../../core/error_handler.dart';
import '../../core/idempotency.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/custom_text_field.dart';
import '../auth/auth_input_utils.dart';
import 'family_members_screen.dart';

/// A 409 from the allowance endpoint means the idempotency key was already consumed by a committed
/// allowance (every 409 branch needs an existing IdempotencyRecord), so the key must be retired.
@visibleForTesting
bool isIdempotencyKeyConsumed(Object error) =>
    error is DioException && error.response?.statusCode == 409;

class AllowanceScreen extends StatefulWidget {
  const AllowanceScreen({super.key, this.refreshSignal});

  /// Bumped by ParentNavShell when the Allowance tab becomes active (the tab lives in an IndexedStack).
  final ValueNotifier<int>? refreshSignal;

  @override
  State<AllowanceScreen> createState() => _AllowanceScreenState();
}

class _AllowanceScreenState extends State<AllowanceScreen> {
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();
  String? _selectedChildId;
  String? _currentAllowanceIdempotencyKey;
  bool _isLoading = true;
  bool _isSending = false;
  String? _errorMessage;
  List<dynamic> _children = [];

  @override
  void initState() {
    super.initState();
    widget.refreshSignal?.addListener(_handleRefresh);
    _loadChildren();
  }

  void _handleRefresh() {
    _loadChildren();
  }

  Future<void> _loadChildren() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final res = await ApiClient().get(ApiConfig.familyOverview);
      final raw = (res.data['children'] as List<dynamic>?) ?? [];
      if (!mounted) return;
      setState(() {
        _children = raw;
        if (_children.isNotEmpty) {
          final exists = _children.any((c) => c['id']?.toString() == _selectedChildId);
          if (!exists) {
            _selectedChildId = _children.first['id']?.toString();
          }
        } else {
          _selectedChildId = null;
        }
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

  @override
  void dispose() {
    widget.refreshSignal?.removeListener(_handleRefresh);
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _sendAllowance() async {
    final rawText = normalizeArabicDigits(_amountController.text.trim());
    final amount = double.tryParse(rawText);
    if (amount == null || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يرجى إدخال مبلغ صحيح للمصروف'),
          backgroundColor: AppTheme.coral,
        ),
      );
      return;
    }

    if (amount > 100000) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('الحد الأقصى للتحويل هو 100,000 ج.م'),
          backgroundColor: AppTheme.coral,
        ),
      );
      return;
    }

    if (_selectedChildId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يرجى اختيار الطفل المستلم'),
          backgroundColor: AppTheme.coral,
        ),
      );
      return;
    }

    setState(() => _isSending = true);

    try {
      final note = _noteController.text.trim();
      // FF-12: Retain key across network retries so retry of timed-out request never creates duplicate allowance
      _currentAllowanceIdempotencyKey ??= generateIdempotencyKey('allowance');
      final idemKey = _currentAllowanceIdempotencyKey!;

      await ApiClient().post(
        ApiConfig.childAllowance(_selectedChildId!),
        data: {
          'amount': amount,
          'label': note.isNotEmpty ? note : 'المصروف',
          'idempotency_key': idemKey,
        },
      );

      if (!mounted) return;
      setState(() => _isSending = false);
      // Succeeded! Reset the idempotency key for the next separate operation
      _currentAllowanceIdempotencyKey = null;
      _amountController.clear();
      _noteController.clear();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم تحويل ${amount.toStringAsFixed(2)} ج.م بنجاح إلى المحفظة! 🎉'),
          backgroundColor: AppTheme.emerald,
        ),
      );

      _loadChildren();
    } catch (e) {
      if (!mounted) return;
      // 409: this key already belongs to a committed allowance (e.g. a timed-out send that succeeded).
      // Retire it so the next send is a new operation, and reload so the parent sees the real balance.
      final keyConsumed = isIdempotencyKeyConsumed(e);
      setState(() {
        _isSending = false;
        if (keyConsumed) _currentAllowanceIdempotencyKey = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            keyConsumed
                ? 'تم تنفيذ هذا التحويل مسبقاً بطلب سابق. تم تحديث الرصيد، راجعه قبل الإرسال مرة أخرى'
                : ApiErrorHandler.getErrorMessage(e),
          ),
          backgroundColor: AppTheme.coral,
        ),
      );
      if (keyConsumed) _loadChildren();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      appBar: AppBar(
        title: const Text('إرسال المصروف (Allowance)'),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () {
            // After a manual refresh the parent has seen the real balance, so the next send is a new operation.
            // Never while a send is in flight: that balance may predate its commit, and retiring the key
            // would let a retry after a lost response credit the child twice (FF-12).
            if (!_isSending) _currentAllowanceIdempotencyKey = null;
            return _loadChildren();
          },
          color: isDark ? AppTheme.emerald : AppTheme.navy,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header Card
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0F2D52), Color(0xFF1E3A8A)],
                    ),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: const Row(
                    children: [
                      Text('💸', style: TextStyle(fontSize: 36)),
                      SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'تحويل يدوي فوري إلى كارت ميزة',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'تحويل مباشر يصل لحظياً لمحفظة الطفل وكارته البنكي',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                if (_isLoading)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: CircularProgressIndicator(),
                    ),
                  )
                else if (_errorMessage != null)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppTheme.coral.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        Text(
                          _errorMessage!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AppTheme.coral),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: _loadChildren,
                          child: const Text('إعادة المحاولة'),
                        ),
                      ],
                    ),
                  )
                else if (_children.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: AppTheme.cardBg(context),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppTheme.borderColor(context)),
                    ),
                    child: Column(
                      children: [
                        const Text('👶', style: TextStyle(fontSize: 40)),
                        const SizedBox(height: 12),
                        Text(
                          'لا يوجد أطفال في العائلة بعد',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: AppTheme.titleColor(context),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'يجب إضافة طفل أولاً لتتمكن من إرسال المصروف إلى محفظته',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: AppTheme.subtitleColor(context)),
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.navy,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                          ),
                          onPressed: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const FamilyMembersScreen(),
                              ),
                            );
                            _loadChildren();
                          },
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('إضافة بطل مالي جديد'),
                        ),
                      ],
                    ),
                  )
                else ...[
                  // Child Selection (horizontally scrollable so 4+ children never crush or overflow)
                  Text(
                    'اختر الطفل المستلم:',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: AppTheme.titleColor(context),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: _children.map((c) {
                        final childId = c['id']?.toString();
                        final isSelected = _selectedChildId == childId;
                        final bal = (c['balance'] as num?)?.toDouble() ?? 0.0;
                        final avatar = childAvatarOf(c is Map ? c : null);

                        return GestureDetector(
                          // The recipient can't change mid-send: switching retires the retained key (FF-12)
                          onTap: _isSending
                              ? null
                              : () {
                                  if (_selectedChildId != childId) {
                                    setState(() {
                                      _selectedChildId = childId;
                                      _currentAllowanceIdempotencyKey = null;
                                    });
                                  }
                                },
                          child: Container(
                            width: 120,
                            margin: const EdgeInsetsDirectional.only(end: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? AppTheme.emerald.withValues(alpha: 0.14)
                                  : AppTheme.cardBg(context),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isSelected ? AppTheme.emerald : AppTheme.borderColor(context),
                                width: isSelected ? 2 : 1,
                              ),
                            ),
                            child: Column(
                              children: [
                                Text(avatar, style: const TextStyle(fontSize: 28)),
                                const SizedBox(height: 6),
                                Text(
                                  (c['full_name'] ?? 'ابن').toString(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                                    fontSize: 13,
                                    color: AppTheme.titleColor(context),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${bal.toStringAsFixed(2)} ج.م',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppTheme.emeraldDark,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Quick Amount Chips
                  Text(
                    'المبلغ (ج.م):',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: AppTheme.titleColor(context),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [50, 100, 150, 200].map((val) {
                      return GestureDetector(
                        onTap: () {
                          _amountController.text = val.toString();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          decoration: BoxDecoration(
                            color: AppTheme.cardBg(context),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppTheme.borderColor(context)),
                          ),
                          child: Text(
                            '$val ج.م',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              color: AppTheme.titleColor(context),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),

                  CustomTextField(
                    controller: _amountController,
                    label: 'أو أدخل مبلغاً مخصصاً',
                    hint: 'مثلاً: 120',
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  ),
                  const SizedBox(height: 14),

                  CustomTextField(
                    controller: _noteController,
                    label: 'ملاحظة أو سبب التحويل (اختياري)',
                    hint: 'مثلاً: مصروف نهاية الأسبوع ⭐',
                  ),
                  const SizedBox(height: 24),

                  CustomButton(
                    text: 'تحويل المصروف الآن 🚀',
                    backgroundColor: AppTheme.navy,
                    isLoading: _isSending,
                    onPressed: _sendAllowance,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
