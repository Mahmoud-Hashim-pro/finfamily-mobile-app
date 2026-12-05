import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/api_config.dart';
import '../../config/theme.dart';
import '../../core/api_client.dart';
import '../../core/auth_state.dart';
import '../../core/date_utils.dart';
import '../../core/error_handler.dart';
import '../../core/idempotency.dart';
import '../../models/card_model.dart';
import '../../widgets/custom_text_field.dart';
import '../../widgets/meeza_card_widget.dart';

/// Today's spending counted the way the backend enforces daily_limit (_debit_spend_since):
/// debit transactions of type card_purchase or redemption since the start of the local day.
/// Server timestamps are naive UTC, so they go through parseServerDateTime (→ local time).
@visibleForTesting
double computeTodaySpent(List<dynamic> transactions, {DateTime? now}) {
  final localNow = (now ?? DateTime.now()).toLocal();
  final todayStart = DateTime(localNow.year, localNow.month, localNow.day);
  double total = 0.0;
  for (final t in transactions) {
    if (t is! Map) continue;
    if (t['direction'] != 'debit') continue;
    if (t['type'] != 'card_purchase' && t['type'] != 'redemption') continue;
    final dt = parseServerDateTime(t['created_date']);
    if (dt != null && !dt.isBefore(todayStart)) {
      total += ((t['amount'] as num?)?.toDouble() ?? 0.0);
    }
  }
  return total;
}

const List<Map<String, String>> _cardThemes = [
  {'id': 'blue', 'label': 'أزرق ميزة'},
  {'id': 'purple', 'label': 'بنفسجي ملكي'},
  {'id': 'green', 'label': 'أخضر زمردي'},
  {'id': 'gold', 'label': 'ذهبي فاخر'},
  {'id': 'pink', 'label': 'وردي مشرق'},
  {'id': 'dark', 'label': 'كربوني داكن'},
];

const List<Map<String, String>> _posCategories = [
  {'id': 'Food', 'label': 'مطاعم وأكل 🍔'},
  {'id': 'Groceries', 'label': 'سوبرماركت 🛒'},
  {'id': 'Shopping', 'label': 'تسوق 🛍️'},
  {'id': 'Gaming', 'label': 'ألعاب فيديو 🎮'},
  {'id': 'Entertainment', 'label': 'ترفيه وسينما 🎬'},
  {'id': 'Education', 'label': 'تعليم 🎓'},
  {'id': 'Books', 'label': 'كتب وقصص 📚'},
  {'id': 'Sports', 'label': 'رياضة ⚽'},
  {'id': 'Electronics', 'label': 'إلكترونيات 📱'},
  {'id': 'Toys', 'label': 'ألعاب ودمى 🧸'},
];

String _translateDeclineReason(String? rawReason) {
  final trimmed = rawReason?.trim() ?? '';
  if (trimmed.isEmpty) return 'تجاوزت الحد المسموح أو الكارت غير متاح';
  final lower = trimmed.toLowerCase();
  if (lower.contains('frozen')) return 'الكارت مجمد حالياً';
  if (lower.contains('deactivated')) return 'الكارت ملغي نهائياً';
  if (lower.contains('blocked')) return 'هذه الفئة محظورة من قِبل ولي الأمر';
  if (lower.contains('insufficient') || lower.contains('not enough balance') || lower.contains('balance')) {
    return 'الرصيد المتاح غير كافٍ لإتمام العملية';
  }
  if (lower.contains('daily')) return 'تجاوزت حد الصرف اليومي المسموح';
  if (lower.contains('weekly')) return 'تجاوزت حد الصرف الأسبوعي المسموح';
  if (lower.contains('monthly')) return 'تجاوزت حد الصرف الشهري المسموح';
  return ApiErrorHandler.getErrorMessage(trimmed);
}

class MeezaCardScreen extends StatefulWidget {
  const MeezaCardScreen({super.key, this.refreshSignal});

  /// Bumped by ChildNavShell when this tab is reopened, so the IndexedStack tab refetches.
  final ValueNotifier<int>? refreshSignal;

  @override
  State<MeezaCardScreen> createState() => _MeezaCardScreenState();
}

class _MeezaCardScreenState extends State<MeezaCardScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  double? _dailyLimit;
  // Server-computed spend for the limit window, when the backend provides it
  double? _dailySpent;
  String _cardTheme = 'blue';
  bool _isUpdatingTheme = false;
  String _txFilter = 'all'; // 'all' | 'debit' | 'credit'
  List<dynamic> _transactions = [];
  // /transactions/mine failed on the last load (the list / today's spend may be stale)
  bool _txLoadFailed = false;

  CardModel? _card;

  @override
  void initState() {
    super.initState();
    widget.refreshSignal?.addListener(_handleRefresh);
    _loadCardData();
  }

  @override
  void dispose() {
    widget.refreshSignal?.removeListener(_handleRefresh);
    super.dispose();
  }

  void _handleRefresh() {
    _loadCardData();
  }

  Future<void> _loadCardData() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      AuthState? auth;
      try {
        auth = Provider.of<AuthState>(context, listen: false);
      } catch (_) {
        auth = null;
      }

      final walletRes = await ApiClient().get(ApiConfig.walletMe);
      final data = walletRes.data is Map
          ? Map<String, dynamic>.from(walletRes.data as Map)
          : <String, dynamic>{};

      // Load child transactions (null = request failed, keep the previously loaded list)
      List<dynamic>? txList;
      try {
        final txRes = await ApiClient().get(ApiConfig.transactionsMine);
        txList = (txRes.data as List?) ?? [];
      } catch (_) {}

      final rawTheme = (data['card_theme']?.toString().trim().toLowerCase() ?? '');
      if (!mounted) return;
      setState(() {
        _dailyLimit = (data['daily_limit'] as num?)?.toDouble();
        _dailySpent = (data['daily_spent'] as num?)?.toDouble() ??
            (data['spent_today'] as num?)?.toDouble();
        if (rawTheme.isNotEmpty) {
          _cardTheme = rawTheme;
        }
        _card = CardModel(
          id: data['id']?.toString() ?? '',
          userId: data['owner_id']?.toString() ?? auth?.user?['id']?.toString() ?? '',
          cardNumber: data['card_number']?.toString() ?? '',
          cardholderName: auth?.user?['full_name']?.toString() ??
              auth?.user?['username']?.toString() ??
              'بطل مالي',
          status: data['card_status']?.toString() ?? 'active',
          expiryDate: data['card_expiry']?.toString() ?? data['expiry_date']?.toString(),
        );
        if (txList != null) _transactions = txList;
        _txLoadFailed = txList == null;
        _isLoading = false;
        _errorMessage = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = ApiErrorHandler.getErrorMessage(e);
      });
    }
  }

  double _getTodaySpent() => _dailySpent ?? computeTodaySpent(_transactions);

  String _formatTransactionDate(Object? raw) {
    final dt = parseServerDateTime(raw);
    if (dt == null) return '';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} · ${two(dt.hour)}:${two(dt.minute)}';
  }

  String _getTransactionTypeLabel(Map<String, dynamic> t, bool isCredit) {
    final type = (t['type'] ?? '').toString();
    switch (type) {
      case 'card_purchase':
        return 'مشتريات كارت ميزة 💳';
      case 'savings_transfer':
        return 'تحويل لحصالة الأهداف 🎯';
      case 'allowance':
        return 'مصروف من ولي الأمر 🎁';
      case 'game_reward':
        return 'مكافأة ألعاب مالية 🎮';
      case 'mission_reward':
        return 'مكافأة مهمة منزلية 🧹';
      case 'redemption':
        return 'استبدال مكافأة 🏆';
      case 'adjustment':
        return 'تسوية رصيد ⚖️';
      default:
        return isCredit ? 'إيداع في المحفظة 📥' : 'خصم من المحفظة 📤';
    }
  }

  String _getTransactionIcon(Map<String, dynamic> t, bool isCredit) {
    final type = (t['type'] ?? '').toString();
    switch (type) {
      case 'card_purchase':
        return '🛒';
      case 'savings_transfer':
        return '🎯';
      case 'allowance':
        return '🎁';
      case 'game_reward':
        return '🎮';
      case 'mission_reward':
        return '🧹';
      case 'redemption':
        return '🏆';
      case 'adjustment':
        return '⚖️';
      default:
        return isCredit ? '📥' : '📤';
    }
  }

  Future<void> _updateCardTheme(String themeId) async {
    if (_isUpdatingTheme || themeId == _cardTheme) return;
    final previous = _cardTheme;
    setState(() {
      _cardTheme = themeId;
      _isUpdatingTheme = true;
    });
    try {
      await ApiClient().patch(
        ApiConfig.walletCardTheme,
        data: {'theme': themeId},
      );
      if (!mounted) return;
      setState(() => _isUpdatingTheme = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تم تغيير تصميم كارت ميزة بنجاح! 🎨✨'),
          backgroundColor: AppTheme.emerald,
          duration: Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cardTheme = previous;
        _isUpdatingTheme = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ApiErrorHandler.getErrorMessage(e)),
          backgroundColor: AppTheme.coral,
        ),
      );
    }
  }

  void _showThemePickerSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.cardBg(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'تخصيص لون كارت ميزة 🎨',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                          color: AppTheme.titleColor(context),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'اختر اللون المفضل لبطاقتك التعليمية:',
                  style: TextStyle(fontSize: 12, color: AppTheme.subtitleColor(context)),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  alignment: WrapAlignment.center,
                  children: _cardThemes.map((t) {
                    final id = t['id']!;
                    final label = t['label']!;
                    final isSelected = _cardTheme == id;
                    final colors = MeezaCardWidget.gradientForTheme(id);
                    return GestureDetector(
                      onTap: () {
                        Navigator.pop(ctx);
                        _updateCardTheme(id);
                      },
                      child: SizedBox(
                        width: 96,
                        child: Column(
                          children: [
                            Container(
                              width: 64,
                              height: 44,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                gradient: LinearGradient(
                                  colors: colors,
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                border: Border.all(
                                  color: isSelected ? AppTheme.emerald : Colors.transparent,
                                  width: 3,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: colors.first.withValues(alpha: 0.3),
                                    blurRadius: 8,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: isSelected
                                  ? const Icon(Icons.check_circle, color: Colors.white, size: 22)
                                  : null,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                                color: isSelected
                                    ? AppTheme.emerald
                                    : AppTheme.titleColor(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showSimulatePurchaseSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.cardBg(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _SimulatePurchaseSheet(
        onPurchaseResult: (status, amount, declineReason) {
          if (!mounted) return;
          if (status == 'completed') {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('تمت العملية بنجاح! خصم ${amount.toStringAsFixed(2)} ج.م من الكارت 🎉'),
                backgroundColor: AppTheme.emerald,
              ),
            );
          } else if (status == 'pending') {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('العملية تجاوزت حد الصرف ومُعلّقة في انتظار موافقة ولي الأمر ⏳'),
                backgroundColor: AppTheme.gold,
              ),
            );
          } else {
            final reasonText = _translateDeclineReason(declineReason);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('تم رفض العملية: $reasonText 🛑'),
                backgroundColor: AppTheme.coral,
              ),
            );
          }
          _loadCardData();
        },
      ),
    );
  }

  List<dynamic> get _filteredTransactions {
    if (_txFilter == 'debit') {
      return _transactions
          .where((t) => t is Map && t['direction']?.toString() == 'debit')
          .toList();
    }
    if (_txFilter == 'credit') {
      return _transactions
          .where((t) => t is Map && t['direction']?.toString() == 'credit')
          .toList();
    }
    return _transactions;
  }

  @override
  Widget build(BuildContext context) {
    final bool isCardInactive = _card != null && (_card!.isFrozen || _card!.isDeactivated);
    final filteredTx = _filteredTransactions;

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      appBar: AppBar(
        title: const Text('كارت ميزة الخاص بي 💳'),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadCardData,
          color: AppTheme.emerald,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_errorMessage != null)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 20),
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppTheme.cardBg(context),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppTheme.coral.withValues(alpha: 0.3)),
                    ),
                    child: Column(
                      children: [
                        const Icon(Icons.error_outline, size: 40, color: AppTheme.coral),
                        const SizedBox(height: 10),
                        Text(
                          _errorMessage!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppTheme.titleColor(context),
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 14),
                        ElevatedButton.icon(
                          onPressed: _loadCardData,
                          icon: const Icon(Icons.refresh, size: 18),
                          label: const Text('إعادة المحاولة'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.emerald,
                            foregroundColor: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  )
                else if (_card != null)
                  Column(
                    children: [
                      MeezaCardWidget(
                        card: _card!,
                        showControls: false,
                        cardTheme: _cardTheme,
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppTheme.navy.withValues(alpha: AppTheme.isDark(context) ? 0.35 : 0.06),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppTheme.borderColor(context)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.school, size: 15, color: AppTheme.titleColor(context)),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'بطاقة ميزة تعليمية آمنة (محاكاة مالية تفاعلية)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.titleColor(context),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: ElevatedButton.icon(
                              onPressed: isCardInactive ? null : _showSimulatePurchaseSheet,
                              icon: const Icon(Icons.shopping_bag_outlined, size: 18),
                              label: Text(
                                _card!.isDeactivated
                                    ? 'الكارت ملغي نهائياً'
                                    : (_card!.isFrozen
                                        ? 'الكارت مجمد حالياً ❄️'
                                        : 'محاكاة شراء (POS) 🛍️'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.navy,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: OutlinedButton.icon(
                              onPressed: _isUpdatingTheme ? null : _showThemePickerSheet,
                              icon: _isUpdatingTheme
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: AppTheme.emerald,
                                      ),
                                    )
                                  : const Icon(Icons.palette_outlined, size: 18),
                              label: const Text(
                                'تخصيص لون الكارت 🎨',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppTheme.titleColor(context),
                                side: BorderSide(color: AppTheme.borderColor(context)),
                                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  )
                else if (_isLoading)
                  Container(
                    height: 200,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: AppTheme.cardBg(context),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppTheme.borderColor(context)),
                    ),
                    child: const Center(child: CircularProgressIndicator(color: AppTheme.emerald)),
                  ),

                const SizedBox(height: 24),

                // Spending Limit Indicator (if set by parent)
                if (_dailyLimit != null && _dailyLimit! > 0)
                  Builder(
                    builder: (context) {
                      final todaySpent = _getTodaySpent();
                      final double ratio = (todaySpent / _dailyLimit!).clamp(0.0, 1.0);
                      // Without today's transactions (and no server figure) the usage would be a guess
                      final bool usageUnknown = _txLoadFailed && _dailySpent == null;
                      return Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: AppTheme.cardBg(context),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: AppTheme.borderColor(context)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    'استهلاك حد الصرف اليومي',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                      color: AppTheme.titleColor(context),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  usageUnknown
                                      ? '? / ${_dailyLimit!.toStringAsFixed(2)} ج.م'
                                      : '${todaySpent.toStringAsFixed(2)} / ${_dailyLimit!.toStringAsFixed(2)} ج.م',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: ratio > 0.85 ? AppTheme.coral : AppTheme.emerald,
                                  ),
                                ),
                              ],
                            ),
                            if (!usageUnknown) ...[
                              const SizedBox(height: 10),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: LinearProgressIndicator(
                                  value: ratio,
                                  minHeight: 8,
                                  backgroundColor: AppTheme.borderColor(context),
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    ratio > 0.85 ? AppTheme.coral : AppTheme.emerald,
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 8),
                            Text(
                              usageUnknown
                                  ? 'تعذر تحميل عمليات اليوم، اسحب للتحديث 🔄'
                                  : ratio >= 1.0
                                      ? 'وصلت للحد الأقصى المسموح به لليوم! 🛑'
                                      : 'متبقي لك اليوم: ${(_dailyLimit! - todaySpent).clamp(0.0, _dailyLimit!).toStringAsFixed(2)} ج.م 👍',
                              style: TextStyle(
                                fontSize: 11,
                                color: (ratio >= 1.0 || usageUnknown)
                                    ? AppTheme.coral
                                    : AppTheme.subtitleColor(context),
                                fontWeight: (ratio >= 1.0 || usageUnknown)
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),

                const SizedBox(height: 24),

                // Recent Card Activity Header & Filter Chips
                Text(
                  'مشتريات وعمليات الكارت الأخيرة:',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.titleColor(context),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _buildFilterChip('all', 'الكل'),
                    _buildFilterChip('debit', 'مشتريات'),
                    _buildFilterChip('credit', 'إيداعات'),
                  ],
                ),
                const SizedBox(height: 12),

                if (_txLoadFailed && _transactions.isNotEmpty && !_isLoading)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: AppTheme.coral.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text(
                      'تعذر تحديث العمليات، قد تكون القائمة غير محدثة. اسحب للتحديث 🔄',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppTheme.coral,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),

                if (_isLoading && _transactions.isEmpty)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: CircularProgressIndicator(color: AppTheme.emerald),
                    ),
                  )
                else if (_txLoadFailed && _transactions.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppTheme.cardBg(context),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppTheme.coral.withValues(alpha: 0.3)),
                    ),
                    child: Column(
                      children: [
                        const Icon(Icons.error_outline, size: 36, color: AppTheme.coral),
                        const SizedBox(height: 8),
                        Text(
                          'تعذر تحميل عمليات الكارت',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppTheme.titleColor(context),
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 12),
                        ElevatedButton.icon(
                          onPressed: _loadCardData,
                          icon: const Icon(Icons.refresh, size: 18),
                          label: const Text('إعادة المحاولة'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.emerald,
                            foregroundColor: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  )
                else if (filteredTx.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: AppTheme.cardBg(context),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppTheme.borderColor(context)),
                    ),
                    child: Column(
                      children: [
                        const Text('💳', style: TextStyle(fontSize: 34)),
                        const SizedBox(height: 8),
                        Text(
                          _transactions.isEmpty
                              ? 'لا توجد عمليات مسجلة بعد'
                              : 'لا توجد عمليات في هذا التصنيف',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: AppTheme.titleColor(context),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'ستظهر مشتريات كارت ميزة والتحويلات هنا تلقائياً.',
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
                    itemCount: filteredTx.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final t = Map<String, dynamic>.from(filteredTx[index] as Map);
                      final isCredit = t['direction'] == 'credit';
                      final amount = (t['amount'] as num?)?.toDouble() ?? 0.0;
                      final desc = (t['description'] ?? 'عملية كارت').toString();
                      final typeLabel = _getTransactionTypeLabel(t, isCredit);
                      final iconStr = _getTransactionIcon(t, isCredit);
                      final dateStr = _formatTransactionDate(t['created_date']);

                      return Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppTheme.cardBg(context),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppTheme.borderColor(context)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: isCredit
                                          ? AppTheme.emerald.withValues(alpha: 0.12)
                                          : AppTheme.navy.withValues(
                                              alpha: AppTheme.isDark(context) ? 0.35 : 0.06,
                                            ),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Text(iconStr, style: const TextStyle(fontSize: 18)),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          desc,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                            color: AppTheme.titleColor(context),
                                          ),
                                        ),
                                        Text(
                                          typeLabel,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: AppTheme.subtitleColor(context),
                                          ),
                                        ),
                                        if (dateStr.isNotEmpty) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            dateStr,
                                            style: const TextStyle(
                                              fontSize: 10,
                                              color: AppTheme.textMuted,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              '${isCredit ? "+" : "-"}${amount.toStringAsFixed(2)} ج.م',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 13.5,
                                color: isCredit ? AppTheme.emerald : AppTheme.coral,
                              ),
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

  Widget _buildFilterChip(String value, String label) {
    final isSelected = _txFilter == value;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      selectedColor: AppTheme.emerald,
      backgroundColor: AppTheme.cardBg(context),
      side: BorderSide(
        color: isSelected ? AppTheme.emerald : AppTheme.borderColor(context),
      ),
      labelStyle: TextStyle(
        color: isSelected ? Colors.white : AppTheme.titleColor(context),
        fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
        fontSize: 12,
      ),
      onSelected: (_) => setState(() => _txFilter = value),
    );
  }
}

/// Dedicated StatefulWidget for the POS purchase simulator sheet so controllers are properly
/// disposed on every dismissal path and idempotency keys persist safely across retries.
class _SimulatePurchaseSheet extends StatefulWidget {
  final void Function(String status, double amount, String? declineReason) onPurchaseResult;

  const _SimulatePurchaseSheet({required this.onPurchaseResult});

  @override
  State<_SimulatePurchaseSheet> createState() => _SimulatePurchaseSheetState();
}

class _SimulatePurchaseSheetState extends State<_SimulatePurchaseSheet> {
  final TextEditingController _amountController = TextEditingController(text: '50.00');
  final TextEditingController _merchantController = TextEditingController(text: 'سوبرماركت مترو');
  String _selectedCategory = 'Groceries';
  bool _isSubmitting = false;
  String? _sheetError;
  // Persisted across retries of the exact same attempt; cleared on input edit or success.
  String? _pendingIdempotencyKey;

  @override
  void dispose() {
    _amountController.dispose();
    _merchantController.dispose();
    super.dispose();
  }

  void _invalidateIdempotencyKey() {
    _pendingIdempotencyKey = null;
  }

  Future<void> _submit() async {
    final normalizedAmt = normalizeArabicDigits(_amountController.text.trim());
    final amt = double.tryParse(normalizedAmt);
    if (amt == null || amt <= 0) {
      setState(() => _sheetError = 'يرجى إدخال مبلغ صحيح');
      return;
    }
    final merchant = _merchantController.text.trim();
    if (merchant.isEmpty) {
      setState(() => _sheetError = 'يرجى كتابة اسم المتجر');
      return;
    }

    _pendingIdempotencyKey ??= generateIdempotencyKey('pos');

    setState(() {
      _isSubmitting = true;
      _sheetError = null;
    });

    try {
      final res = await ApiClient().post(
        ApiConfig.cardPurchases,
        data: {
          'amount': amt,
          'merchant': merchant,
          'category': _selectedCategory,
          'idempotency_key': _pendingIdempotencyKey,
        },
      );

      _pendingIdempotencyKey = null;
      final data = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : <String, dynamic>{};
      final status = data['status']?.toString() ?? 'completed';
      final declineReason = (data['decline_reason'] ?? data['review_note'])?.toString();

      if (mounted) Navigator.pop(context);
      widget.onPurchaseResult(status, amt, declineReason);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _sheetError = ApiErrorHandler.getErrorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isSubmitting,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.only(
            top: 24,
            left: 20,
            right: 20,
            bottom: MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'محاكاة عملية شراء (POS Simulator) 💳',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: AppTheme.titleColor(context),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: _isSubmitting ? null : () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'جرّب الدفع بكارت ميزة الافتراضي كأنك في محل أو متجر حقيقي!',
                style: TextStyle(fontSize: 12, color: AppTheme.subtitleColor(context)),
              ),
              const SizedBox(height: 16),
              if (_sheetError != null)
                Container(
                  padding: const EdgeInsets.all(10),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: AppTheme.coral.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _sheetError!,
                    style: const TextStyle(
                      color: AppTheme.coral,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              TextField(
                controller: _merchantController,
                onChanged: (_) => _invalidateIdempotencyKey(),
                decoration: InputDecoration(
                  labelText: 'اسم المتجر / التاجر',
                  prefixIcon: Icon(Icons.storefront, color: AppTheme.titleColor(context)),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _amountController,
                onChanged: (_) => _invalidateIdempotencyKey(),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'المبلغ (جنيه مصري)',
                  prefixIcon: Icon(Icons.monetization_on_outlined, color: AppTheme.emerald),
                  suffixText: 'ج.م',
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'اختر فئة المشتريات:',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.titleColor(context),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _posCategories.map((cat) {
                  final id = cat['id']!;
                  final label = cat['label']!;
                  final isSelected = id == _selectedCategory;
                  return ChoiceChip(
                    label: Text(label),
                    selected: isSelected,
                    selectedColor: AppTheme.navy,
                    backgroundColor: AppTheme.scaffoldBg(context),
                    labelStyle: TextStyle(
                      color: isSelected ? Colors.white : AppTheme.titleColor(context),
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                      fontSize: 12,
                    ),
                    onSelected: _isSubmitting
                        ? null
                        : (val) {
                            if (val) {
                              _invalidateIdempotencyKey();
                              setState(() => _selectedCategory = id);
                            }
                          },
                  );
                }).toList(),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: _isSubmitting ? null : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.emerald,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                child: _isSubmitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text(
                        'تنفيذ عملية الشراء 💳',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
