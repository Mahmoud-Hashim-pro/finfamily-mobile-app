import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../../config/api_config.dart';
import '../../config/theme.dart';
import '../../core/api_client.dart';
import '../../core/date_utils.dart';
import '../../core/error_handler.dart';
import 'goals_screen.dart';

/// Core card purchase categories (same labels as the parent's spending limits screen).
const Map<String, String> _corePurchaseCategoryLabels = {
  'Gaming': 'ألعاب الفيديو والشحن الإلكتروني 🎮',
  'Food': 'الوجبات السريعة والمطاعم 🍔',
  'Shopping': 'المشتريات والتسوق أونلاين 🛍️',
  'Entertainment': 'السينما والترفيه 🎬',
  'Electronics': 'الأجهزة الإلكترونية والتقنية 📱',
  'Toys': 'الألعاب والدمى 🧸',
};

/// Full backend card purchase categories (ALLOWED_SPENDING_CATEGORIES).
const Map<String, String> _purchaseCategoryLabels = {
  ..._corePurchaseCategoryLabels,
  'Groceries': 'السوبرماركت والبقالة 🛒',
  'Education': 'التعليم والدورات 🎓',
  'Books': 'الكتب والقصص 📚',
  'Sports': 'الرياضة واللياقة ⚽',
  'Home': 'المنزل والأسرة 🏠',
  'School': 'المدرسة والأدوات 🎒',
  'Learning': 'التعلم والمهارات 💡',
  'Sweets & Snacks': 'الحلويات والتسالي 🍬',
  'Other': 'أخرى 📦',
};

/// Non-card spending, bucketed by transaction type.
const Map<String, String> _debitTypeLabels = {
  'redemption': 'مكافآت مصروفة 🏆',
  'adjustment': 'تعديلات ⚖️',
};

/// This month's spending per category (label → amount, rounded to piastres).
/// - Completed card purchases (/card/purchases/mine) are grouped by their real category.
/// - Other debits from /transactions/mine are grouped by type, excluding savings_transfer (the child's own
///   saving, not spending) and card_purchase (already counted from the purchases list).
/// Server timestamps are naive UTC and are converted to local time before the month check.
@visibleForTesting
Map<String, double> computeMonthlySpending(
  List<dynamic> transactions,
  List<dynamic> purchases, {
  DateTime? now,
  bool includeExtendedCategories = false,
}) {
  final localNow = (now ?? DateTime.now()).toLocal();
  final labels = includeExtendedCategories
      ? _purchaseCategoryLabels
      : _corePurchaseCategoryLabels;

  bool inThisMonth(Object? raw) {
    final dt = parseServerDateTime(raw);
    return dt != null && dt.year == localNow.year && dt.month == localNow.month;
  }

  final Map<String, double> sums = {};
  void add(String label, Object? amount) {
    final amt = (amount as num?)?.toDouble() ?? 0.0;
    if (amt <= 0) return;
    sums[label] = double.parse(((sums[label] ?? 0.0) + amt).toStringAsFixed(2));
  }

  for (final p in purchases) {
    if (p is! Map) continue;
    if (p['status']?.toString() != 'completed') continue;
    if (!inThisMonth(p['created_date'])) continue;
    add(labels[p['category']?.toString()] ?? 'أخرى', p['amount']);
  }

  for (final t in transactions) {
    if (t is! Map) continue;
    if (t['direction']?.toString() != 'debit') continue;
    final type = t['type']?.toString() ?? '';
    if (type == 'savings_transfer' || type == 'card_purchase') continue;
    if (!inThisMonth(t['created_date'])) continue;
    add(_debitTypeLabels[type] ?? 'أخرى', t['amount']);
  }
  return sums;
}

class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key, this.refreshSignal});

  /// Bumped by ChildNavShell when this tab is reopened, so the IndexedStack tab refetches.
  final ValueNotifier<int>? refreshSignal;

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  bool _isLoading = true;
  bool _hasLoadedOnce = false;
  String? _errorMessage;
  bool _spendingLoadFailed = false;
  double _walletBalance = 0.0;
  double _savingsBalance = 0.0;
  String? _firstGoalName;

  List<Map<String, dynamic>> _categories = [];
  int _touchedIndex = -1;

  static const List<Color> _chartPalette = [
    AppTheme.emerald,
    AppTheme.gold,
    AppTheme.blue,
    AppTheme.purple,
    AppTheme.coral,
    Color(0xFF0EA5E9),
    Color(0xFFF97316),
    Color(0xFFEC4899),
    Color(0xFF14B8A6),
    AppTheme.navyLight,
  ];

  @override
  void initState() {
    super.initState();
    widget.refreshSignal?.addListener(_handleRefresh);
    _loadWallet();
  }

  @override
  void dispose() {
    widget.refreshSignal?.removeListener(_handleRefresh);
    super.dispose();
  }

  void _handleRefresh() {
    _loadWallet();
  }

  Future<void> _loadWallet() async {
    if (!mounted) return;
    setState(() {
      if (!_hasLoadedOnce) _isLoading = true;
      _errorMessage = null;
    });

    try {
      final res = await ApiClient().get(ApiConfig.walletMe);
      final data = res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : <String, dynamic>{};
      final goals = (data['savings_goals'] as List?) ?? [];

      // Spending sources (null = request failed: keep the previously shown breakdown)
      List<dynamic>? txList;
      List<dynamic>? purchaseList;
      try {
        final results = await Future.wait([
          ApiClient().get(ApiConfig.transactionsMine, queryParameters: {'limit': 100}),
          ApiClient().get(ApiConfig.cardPurchasesMine),
        ]);
        txList = (results[0].data as List?) ?? [];
        purchaseList = (results[1].data as List?) ?? [];
      } catch (_) {}

      List<Map<String, dynamic>>? calculated;
      if (txList != null && purchaseList != null) {
        final categorySums = computeMonthlySpending(
          txList,
          purchaseList,
          includeExtendedCategories: true,
        );

        final List<Map<String, dynamic>> rows = [];
        int colorIdx = 0;
        categorySums.forEach((cat, amt) {
          rows.add({
            'name': cat,
            'amount': amt,
            'color': _chartPalette[colorIdx % _chartPalette.length],
          });
          colorIdx++;
        });
        rows.sort((a, b) => (b['amount'] as double).compareTo(a['amount'] as double));
        calculated = rows;
      }

      if (!mounted) return;
      setState(() {
        _walletBalance = (data['balance'] as num?)?.toDouble() ?? 0.0;
        _savingsBalance = (data['savings_balance'] as num?)?.toDouble() ?? 0.0;
        // Clear the name when the last goal was deleted
        _firstGoalName = goals.isNotEmpty ? goals.first['name']?.toString() : null;
        if (calculated != null) {
          _categories = calculated;
          _touchedIndex = -1;
        }
        _spendingLoadFailed = calculated == null;
        _isLoading = false;
        _hasLoadedOnce = true;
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

  Widget _buildBalanceSkeletonCard(List<Color> colors, String label) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: colors),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70, fontSize: 11),
            ),
            const SizedBox(height: 10),
            Container(
              width: 90,
              height: 22,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSpendingSection(BuildContext context) {
    if (_isLoading && !_hasLoadedOnce) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppTheme.cardBg(context),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: AppTheme.borderColor(context)),
        ),
        child: const Center(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: CircularProgressIndicator(color: AppTheme.emerald),
          ),
        ),
      );
    }

    if (_spendingLoadFailed && _categories.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: AppTheme.cardBg(context),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: AppTheme.coral.withValues(alpha: 0.3)),
        ),
        child: Column(
          children: [
            const Icon(Icons.pie_chart_outline_rounded, color: AppTheme.coral, size: 36),
            const SizedBox(height: 8),
            Text(
              'تعذر تحميل تحليل المصروفات الشهرية',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: AppTheme.titleColor(context),
              ),
            ),
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: _loadWallet,
              icon: const Icon(Icons.refresh, size: 16, color: AppTheme.emerald),
              label: const Text(
                'إعادة المحاولة',
                style: TextStyle(color: AppTheme.emerald, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      );
    }

    final double total = _categories.fold<double>(
      0.0,
      (sum, c) => sum + ((c['amount'] as num?)?.toDouble() ?? 0.0),
    );

    if (_categories.isEmpty || total <= 0) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppTheme.cardBg(context),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: AppTheme.borderColor(context)),
        ),
        child: Column(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: AppTheme.emerald.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Center(child: Text('🎉', style: TextStyle(fontSize: 28))),
            ),
            const SizedBox(height: 12),
            Text(
              'لا توجد مصروفات هذا الشهر بعد!',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 15,
                color: AppTheme.titleColor(context),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'رائع يا بطل! لم تصرف أي مبلغ هذا الشهر — سيظهر هنا رسم بياني لتوزيع مشترياتك فور استخدام كارت ميزة.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: AppTheme.subtitleColor(context),
                height: 1.4,
              ),
            ),
          ],
        ),
      );
    }

    final bool hasTouched = _touchedIndex >= 0 && _touchedIndex < _categories.length;
    final touchedCat = hasTouched ? _categories[_touchedIndex] : null;
    final double centerAmount =
        hasTouched ? ((touchedCat!['amount'] as num).toDouble()) : total;
    final String centerLabel =
        hasTouched ? (touchedCat!['name'] as String) : 'إجمالي الشهر';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppTheme.borderColor(context)),
      ),
      child: Column(
        children: [
          if (_spendingLoadFailed)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.coral.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Text(
                'تعذر تحديث المصروفات، يتم عرض آخر بيانات محملة. اسحب للتحديث 🔄',
                style: TextStyle(
                  fontSize: 11,
                  color: AppTheme.coral,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),

          // Interactive fl_chart Donut Chart
          SizedBox(
            height: 210,
            child: Stack(
              alignment: Alignment.center,
              children: [
                PieChart(
                  PieChartData(
                    pieTouchData: PieTouchData(
                      touchCallback: (FlTouchEvent event, PieTouchResponse? response) {
                        if (!mounted) return;
                        setState(() {
                          if (!event.isInterestedForInteractions ||
                              response == null ||
                              response.touchedSection == null) {
                            _touchedIndex = -1;
                            return;
                          }
                          _touchedIndex = response.touchedSection!.touchedSectionIndex;
                        });
                      },
                    ),
                    borderData: FlBorderData(show: false),
                    sectionsSpace: 2,
                    centerSpaceRadius: 52,
                    sections: List.generate(_categories.length, (i) {
                      final cat = _categories[i];
                      final isTouched = i == _touchedIndex;
                      final amt = (cat['amount'] as num).toDouble();
                      final pct = total > 0 ? (amt / total * 100) : 0.0;
                      return PieChartSectionData(
                        color: cat['color'] as Color,
                        value: amt,
                        title: pct >= 9 ? '${pct.round()}%' : '',
                        radius: isTouched ? 54 : 46,
                        titleStyle: TextStyle(
                          fontSize: isTouched ? 13 : 11,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      );
                    }),
                  ),
                ),
                SizedBox(
                  width: 94,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${centerAmount.toStringAsFixed(0)} ج.م',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                            color: AppTheme.titleColor(context),
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        centerLabel,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 10,
                          color: AppTheme.subtitleColor(context),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Divider(color: AppTheme.borderColor(context), height: 1),
          const SizedBox(height: 10),

          // Category Breakdown Rows
          ...List.generate(_categories.length, (index) {
            final cat = _categories[index];
            final double amt = (cat['amount'] as num).toDouble();
            final double ratio = total > 0 ? (amt / total) : 0.0;
            final Color color = cat['color'] as Color;
            final bool isHighlighted = index == _touchedIndex;

            return GestureDetector(
              onTap: () {
                setState(() {
                  _touchedIndex = _touchedIndex == index ? -1 : index;
                });
              },
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                decoration: isHighlighted
                    ? BoxDecoration(
                        color: color.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                      )
                    : null,
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            cat['name'].toString(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: AppTheme.titleColor(context),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${amt.toStringAsFixed(2)} ج.م (${(ratio * 100).round()}%)',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                            color: AppTheme.titleColor(context),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 6,
                        backgroundColor: AppTheme.borderColor(context),
                        valueColor: AlwaysStoppedAnimation<Color>(color),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      appBar: AppBar(
        title: const Text('محفظتي وحصالتي 👛'),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadWallet,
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
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppTheme.cardBg(context),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppTheme.coral.withValues(alpha: 0.3)),
                    ),
                    child: Column(
                      children: [
                        const Icon(Icons.error_outline, color: AppTheme.coral, size: 36),
                        const SizedBox(height: 8),
                        Text(
                          _errorMessage!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppTheme.titleColor(context),
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 12),
                        ElevatedButton.icon(
                          onPressed: _loadWallet,
                          icon: const Icon(Icons.refresh, size: 18),
                          label: const Text('إعادة المحاولة'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.emerald,
                            foregroundColor: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),

                // Balances Row (with loading skeleton before first fetch completes)
                if (_isLoading && !_hasLoadedOnce)
                  Row(
                    children: [
                      _buildBalanceSkeletonCard(
                        const [Color(0xFF0F2D52), Color(0xFF1E3A8A)],
                        'كارت ميزة المتاح',
                      ),
                      const SizedBox(width: 12),
                      _buildBalanceSkeletonCard(
                        const [Color(0xFF00B894), Color(0xFF059669)],
                        'في الحصالة 🐷',
                      ),
                    ],
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF0F2D52), Color(0xFF1E3A8A)],
                            ),
                            borderRadius: BorderRadius.circular(22),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'كارت ميزة المتاح',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: Colors.white70, fontSize: 11),
                              ),
                              const SizedBox(height: 6),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerStart,
                                child: Text(
                                  '${_walletBalance.toStringAsFixed(2)} ج.م',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w900,
                                    fontFamily: 'monospace',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF00B894), Color(0xFF059669)],
                            ),
                            borderRadius: BorderRadius.circular(22),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'في الحصالة 🐷',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: Colors.white70, fontSize: 11),
                              ),
                              const SizedBox(height: 6),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerStart,
                                child: Text(
                                  '${_savingsBalance.toStringAsFixed(2)} ج.م',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w900,
                                    fontFamily: 'monospace',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 24),

                // Save Money Action Card
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: AppTheme.cardBg(context),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppTheme.borderColor(context)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: AppTheme.emerald.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: const Center(
                          child: Text('🎯', style: TextStyle(fontSize: 24)),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'حوّش في أهدافك المستقبلية',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: AppTheme.titleColor(context),
                              ),
                            ),
                            Text(
                              _firstGoalName != null
                                  ? 'هدف: $_firstGoalName 🚲'
                                  : 'ابدأ تحديد أهداف الادخار 🎯',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: AppTheme.subtitleColor(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const GoalsScreen()),
                          ).then((_) => _loadWallet());
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.emerald,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        ),
                        child: const Text('تحويش', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),

                // Spending by Category Header
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'أين تذهب أموالك هذا الشهر؟ 📊',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.titleColor(context),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                _buildSpendingSection(context),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
