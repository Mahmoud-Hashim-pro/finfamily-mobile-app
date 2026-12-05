import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/auth_state.dart';
import '../../core/api_client.dart';
import '../../core/notification_service.dart';
import '../../config/api_config.dart';
import '../../config/theme.dart';
import '../../widgets/stat_card.dart';
import '../../core/error_handler.dart';
import '../../core/date_utils.dart';
import '../auth/auth_input_utils.dart';
import '../auth/role_select_screen.dart';
import '../admin/admin_dashboard_screen.dart';
import '../shared/notifications_screen.dart';
import 'approvals_screen.dart';
import 'family_cards_screen.dart';
import 'spending_limits_screen.dart';
import 'family_members_screen.dart';
import 'parent_mfa_settings_screen.dart';
import 'parent_insights_activity_screen.dart';

final RegExp _explicitOffset = RegExp(r'\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}(:?\d{2})?)$', caseSensitive: false);

/// Formats a /family/overview transaction date for display.
/// The backend already sends `date` as a ready-to-display Egypt-local 'YYYY-MM-DD HH:MM' string
/// (C14 / #175), so a value without an offset is shown as is — converting it again would shift it
/// by the full UTC offset. Only a timestamp with an explicit offset ('Z' / '+02:00') is converted
/// to the device's local time.
@visibleForTesting
String formatOverviewTxnDate(Object? raw) {
  final text = raw?.toString().trim() ?? '';
  if (text.isEmpty || !_explicitOffset.hasMatch(text)) return text;
  final dt = parseServerDateTime(text);
  if (dt == null) return text;
  String two(int v) => v.toString().padLeft(2, '0');
  return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
}

class ParentDashboardScreen extends StatefulWidget {
  const ParentDashboardScreen({
    super.key,
    this.refreshSignal,
    this.onNavigateTab,
  });

  final ValueNotifier<int>? refreshSignal;
  final ValueChanged<int>? onNavigateTab;

  @override
  State<ParentDashboardScreen> createState() => _ParentDashboardScreenState();
}

class _ParentDashboardScreenState extends State<ParentDashboardScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  Map<String, dynamic>? _overview;
  List<dynamic> _children = [];
  List<dynamic> _transactions = [];
  List<Map<String, dynamic>> _insights = [];
  Map<String, double> _childSavings = {};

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

  T? _maybeRead<T>(BuildContext context, {bool listen = true}) {
    try {
      return Provider.of<T>(context, listen: listen);
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadData() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    // Fetch live family insights in parallel (non-blocking)
    final insightsFuture = _fetchInsightsSafe();

    try {
      final res = await ApiClient().get(ApiConfig.familyOverview);
      final data = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : <String, dynamic>{};
      final loadedChildren = (data['children'] as List<dynamic>?) ?? [];
      final loadedTxns = (data['recent_transactions'] as List<dynamic>?) ?? [];
      final insights = await insightsFuture;

      if (!mounted) return;
      setState(() {
        _overview = data;
        _children = loadedChildren;
        _transactions = loadedTxns;
        _insights = insights;
        _isLoading = false;
      });

      // Fetch per-child savings balances in parallel (non-blocking) for the comparison chart
      if (loadedChildren.isNotEmpty) {
        _fetchChildSavingsSafe(loadedChildren);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = ApiErrorHandler.getErrorMessage(e);
      });
    }
  }

  Future<List<Map<String, dynamic>>> _fetchInsightsSafe() async {
    try {
      final res = await ApiClient().get(ApiConfig.familyInsights);
      if (res.data is List) {
        return (res.data as List)
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
      }
    } catch (_) {
      // Non-blocking: insights banner stays hidden on failure
    }
    return const [];
  }

  Future<void> _fetchChildSavingsSafe(List<dynamic> children) async {
    final Map<String, double> updated = {};
    final targets = children.take(6).toList();
    await Future.wait(
      targets.map((c) async {
        final id = c is Map ? c['id']?.toString() : null;
        if (id == null || id.isEmpty) return;
        try {
          final res = await ApiClient().get(ApiConfig.childWallet(id));
          if (res.data is Map) {
            final sav = (res.data['savings_balance'] as num?)?.toDouble() ?? 0.0;
            updated[id] = sav;
          }
        } catch (_) {
          // Fallback to any savings_balance on overview object or 0
          final fallback = c is Map ? ((c['savings_balance'] as num?)?.toDouble() ?? 0.0) : 0.0;
          updated[id] = fallback;
        }
      }),
    );
    if (!mounted || updated.isEmpty) return;
    setState(() {
      _childSavings = updated;
    });
  }

  String _initialsOf(String? name) {
    final trimmed = (name ?? '').trim();
    if (trimmed.isEmpty) return '';
    final parts = trimmed.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.length == 1) return parts.first.characters.first.toUpperCase();
    return '${parts.first.characters.first}${parts.last.characters.first}'.toUpperCase();
  }

  Future<void> _confirmLogout(AuthState auth) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('تسجيل الخروج', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        content: const Text(
          'هل أنت متأكد من رغبتك في تسجيل الخروج من حساب ولي الأمر؟',
          style: TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.coral),
            child: const Text('تسجيل الخروج', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await auth.logout();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const RoleSelectScreen()),
      (route) => false,
    );
  }

  void _copyFamilyCode() {
    final code = (_overview?['family_code'] ?? '').toString().trim();
    if (code.isEmpty || code == '---') return;
    Clipboard.setData(ClipboardData(text: code));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('تم نسخ كود العائلة ($code) إلى الحافظة 📋'),
        backgroundColor: AppTheme.emerald,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Color _insightSeverityColor(String severity) {
    switch (severity.toLowerCase()) {
      case 'alert':
        return AppTheme.coral;
      case 'warn':
      case 'warning':
        return Colors.amber.shade800;
      case 'good':
      case 'success':
        return AppTheme.emerald;
      default:
        return AppTheme.blue;
    }
  }

  String _insightHeadline(Map<String, dynamic> item) {
    final ar = item['text_ar']?.toString().trim();
    if (ar != null && ar.isNotEmpty) return ar;
    return (item['text'] ?? 'تنبيه مالي').toString();
  }

  String _insightDetail(Map<String, dynamic> item) {
    final ar = item['detail_ar']?.toString().trim();
    if (ar != null && ar.isNotEmpty) return ar;
    return (item['detail'] ?? '').toString();
  }

  Widget _buildInsightsBanner(BuildContext context) {
    final top = _insights.first;
    final severity = (top['severity'] ?? 'info').toString();
    final color = _insightSeverityColor(severity);
    final headline = _insightHeadline(top);
    final detail = _insightDetail(top);

    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => const ParentInsightsActivityScreen(initialTabIndex: 0),
          ),
        );
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppTheme.cardBg(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.4), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.08),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.lightbulb_rounded, color: color, size: 18),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'تنبيهات العائلة الذكية 💡',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.titleColor(context),
                    ),
                  ),
                ),
                if (_insights.length > 1)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '+${_insights.length - 1}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                    ),
                  ),
                const SizedBox(width: 4),
                const Icon(Icons.chevron_right_rounded, size: 18, color: AppTheme.textMuted),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              headline,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppTheme.titleColor(context),
              ),
            ),
            if (detail.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(
                detail,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: AppTheme.subtitleColor(context),
                  height: 1.4,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBalancesChart(BuildContext context) {
    final chartChildren = _children.take(6).toList();
    double maxVal = 50.0;
    for (final c in chartChildren) {
      final id = c['id']?.toString() ?? '';
      final bal = ((c['balance'] as num?) ?? 0).toDouble();
      final sav = _childSavings[id] ?? ((c['savings_balance'] as num?) ?? 0).toDouble();
      if (bal > maxVal) maxVal = bal;
      if (sav > maxVal) maxVal = sav;
    }
    final maxY = (maxVal * 1.25).ceilToDouble();
    final isDark = AppTheme.isDark(context);

    return Container(
      width: double.infinity,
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
            children: [
              Expanded(
                child: Text(
                  'مقارنة أرصدة ومدخرات الأبناء 📊',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.titleColor(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              _legendItem('رصيد الكارت', isDark ? AppTheme.blue : AppTheme.navy),
              _legendItem('الادخار', AppTheme.emerald),
            ],
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 190,
            child: BarChart(
              BarChartData(
                alignment: BarChartAlignment.spaceAround,
                maxY: maxY,
                barTouchData: BarTouchData(
                  enabled: true,
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipItem: (group, groupIndex, rod, rodIndex) {
                      final label = rodIndex == 0 ? 'الكارت' : 'الادخار';
                      return BarTooltipItem(
                        '$label\n${rod.toY.toStringAsFixed(0)} ج.م',
                        const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                        ),
                      );
                    },
                  ),
                ),
                titlesData: FlTitlesData(
                  show: true,
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 42,
                      getTitlesWidget: (value, meta) => Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: Text(
                          value.toInt().toString(),
                          style: TextStyle(
                            fontSize: 10,
                            color: AppTheme.subtitleColor(context),
                          ),
                        ),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 28,
                      getTitlesWidget: (value, meta) {
                        final idx = value.toInt();
                        if (idx < 0 || idx >= chartChildren.length) {
                          return const SizedBox.shrink();
                        }
                        final rawName = (chartChildren[idx]['full_name'] ?? 'طفل').toString().trim();
                        final firstName = rawName.split(RegExp(r'\s+')).first;
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            firstName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.titleColor(context),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (value) => FlLine(
                    color: AppTheme.borderColor(context),
                    strokeWidth: 1,
                  ),
                ),
                borderData: FlBorderData(show: false),
                barGroups: List.generate(chartChildren.length, (i) {
                  final c = chartChildren[i];
                  final id = c['id']?.toString() ?? '';
                  final bal = ((c['balance'] as num?) ?? 0).toDouble();
                  final sav = _childSavings[id] ?? ((c['savings_balance'] as num?) ?? 0).toDouble();
                  return BarChartGroupData(
                    x: i,
                    barsSpace: 4,
                    barRods: [
                      BarChartRodData(
                        toY: bal,
                        color: isDark ? AppTheme.blue : AppTheme.navy,
                        width: 14,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                      ),
                      BarChartRodData(
                        toY: sav,
                        color: AppTheme.emerald,
                        width: 14,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                      ),
                    ],
                  );
                }),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _legendItem(String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: AppTheme.subtitleColor(context),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthState>(context);
    final notifService = _maybeRead<NotificationService>(context);
    final unreadCount = notifService?.unreadCount ?? 0;
    final isDark = AppTheme.isDark(context);
    final initials = _initialsOf(auth.user?['full_name']?.toString());
    final familyCode = (_overview?['family_code'] ?? '---').toString();

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadData,
          color: isDark ? AppTheme.emerald : AppTheme.navy,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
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
                          child: const Text('إعادة المحاولة', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  ),

                if (_isLoading && _overview == null)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24.0),
                      child: CircularProgressIndicator(
                        color: isDark ? AppTheme.emerald : AppTheme.navy,
                      ),
                    ),
                  ),

                // Header: Profile, Notifications Bell, Settings & Logout
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: const LinearGradient(
                                colors: [AppTheme.navy, AppTheme.navyLight],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              border: Border.all(
                                color: AppTheme.gold.withValues(alpha: 0.5),
                                width: 1.2,
                              ),
                            ),
                            child: Center(
                              child: initials.isNotEmpty
                                  ? Text(
                                      initials,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 15,
                                      ),
                                    )
                                  : const Icon(Icons.person_rounded, color: Colors.white, size: 22),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  auth.user?['full_name'] ?? 'ولي الأمر',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.titleColor(context),
                                  ),
                                ),
                                Text(
                                  _overview?['family_name'] ??
                                      (auth.user?['full_name'] != null
                                          ? 'عائلة ${auth.user!['full_name']}'
                                          : 'عائلتي'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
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
                    const SizedBox(width: 6),
                    // Notifications Bell with live unread red badge
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        IconButton(
                          constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                          padding: EdgeInsets.zero,
                          icon: Icon(
                            Icons.notifications_outlined,
                            size: 22,
                            color: AppTheme.titleColor(context),
                          ),
                          tooltip: 'الإشعارات',
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const NotificationsScreen()),
                            );
                          },
                        ),
                        if (unreadCount > 0)
                          Positioned(
                            right: 4,
                            top: 4,
                            child: IgnorePointer(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                decoration: BoxDecoration(
                                  color: AppTheme.coral,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: AppTheme.scaffoldBg(context), width: 1.2),
                                ),
                                child: Text(
                                  unreadCount > 9 ? '9+' : '$unreadCount',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    IconButton(
                      constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        Icons.settings_outlined,
                        size: 21,
                        color: AppTheme.titleColor(context),
                      ),
                      tooltip: 'إعدادات الحساب والأمان',
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const ParentMfaSettingsScreen()),
                        );
                      },
                    ),
                    IconButton(
                      constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                      padding: EdgeInsets.zero,
                      icon: const Icon(Icons.logout, size: 20, color: AppTheme.coral),
                      tooltip: 'تسجيل الخروج',
                      onPressed: () => _confirmLogout(auth),
                    ),
                  ],
                ),

                // Tappable Family Code Badge (copy to clipboard)
                const SizedBox(height: 10),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: _copyFamilyCode,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppTheme.gold.withValues(alpha: isDark ? 0.18 : 0.22),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppTheme.gold),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.tag,
                            size: 14,
                            color: isDark ? AppTheme.gold : AppTheme.navy,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'كود العائلة: $familyCode',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              color: isDark ? AppTheme.gold : AppTheme.navy,
                              letterSpacing: 0.8,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            Icons.copy_rounded,
                            size: 13,
                            color: isDark ? AppTheme.gold : AppTheme.navy,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                if (auth.isSuperAdmin) ...[
                  const SizedBox(height: 14),
                  InkWell(
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const AdminDashboardScreen(),
                        ),
                      );
                    },
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF0F172A), Color(0xFF1E3A8A)],
                        ),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppTheme.gold, width: 1.5),
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.gold.withValues(alpha: 0.2),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppTheme.gold.withValues(alpha: 0.2),
                              shape: BoxShape.circle,
                            ),
                            child: const Text('👑', style: TextStyle(fontSize: 18)),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        'لوحة الإدارة والرقابة العليا',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                    SizedBox(width: 6),
                                    Text(
                                      'Super Admin',
                                      style: TextStyle(
                                        color: AppTheme.gold,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(height: 2),
                                Text(
                                  'متابعة أسطول الكروت، السيولة، ورادار الأمان',
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.arrow_forward_ios,
                            size: 14,
                            color: AppTheme.gold,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],

                // Data sections render only after a successful load: a failed or in-flight first load
                // must not look like an empty family (0.00 balance, "no children registered").
                if (_overview != null) ...[
                  const SizedBox(height: 18),

                  // Main Family Balance Card
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      gradient: const LinearGradient(
                        colors: [AppTheme.navy, Color(0xFF1E3A8A)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AppTheme.navy.withValues(alpha: 0.3),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'إجمالي رصيد العائلة',
                          style: TextStyle(color: Colors.white70, fontSize: 13),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                ((_overview?['total_balance'] ?? 0.0) as num).toDouble().toStringAsFixed(2),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 32,
                                  fontWeight: FontWeight.w900,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Text(
                              'ج.م',
                              style: TextStyle(
                                color: AppTheme.gold,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.trending_down, size: 16, color: AppTheme.gold),
                              const SizedBox(width: 6),
                              Text(
                                'مصروف اليوم: ${((_overview?['total_spent_today'] ?? 0.0) as num).toDouble().toStringAsFixed(2)} ج.م',
                                style: const TextStyle(color: Colors.white, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Interactive Stat Cards Grid
                  Row(
                    children: [
                      Expanded(
                        child: StatCard(
                          title: 'الأبطال الماليين',
                          value: '${_children.length}',
                          icon: Icons.face,
                          iconColor: AppTheme.emerald,
                          onTap: () {
                            if (widget.onNavigateTab != null) {
                              widget.onNavigateTab!(4);
                            } else {
                              Navigator.push(
                                context,
                                MaterialPageRoute(builder: (_) => const FamilyMembersScreen()),
                              ).then((_) => _loadData());
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: StatCard(
                          title: 'موافقات معلقة',
                          value: '${_overview?['pending_approvals_count'] ?? 0}',
                          icon: Icons.pending_actions,
                          iconColor: AppTheme.coral,
                          onTap: () {
                            if (widget.onNavigateTab != null) {
                              widget.onNavigateTab!(2);
                            } else {
                              Navigator.push(
                                context,
                                MaterialPageRoute(builder: (_) => const ApprovalsScreen()),
                              ).then((_) => _loadData());
                            }
                          },
                        ),
                      ),
                    ],
                  ),

                  // Live Smart Family Insights Banner
                  if (_insights.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    _buildInsightsBanner(context),
                  ],

                  // Spending & Savings Balance Chart
                  if (_children.isNotEmpty) ...[
                    const SizedBox(height: 22),
                    _buildBalancesChart(context),
                  ],

                  const SizedBox(height: 24),

                  // Children Cards & Controls
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'كروت الأبناء ومصاريفهم',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.titleColor(context),
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const FamilyCardsScreen(),
                            ),
                          );
                          _loadData();
                        },
                        child: const Text('إدارة الكروت'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Children List or Empty State
                  if (_children.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                      decoration: BoxDecoration(
                        color: AppTheme.cardBg(context),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: AppTheme.borderColor(context)),
                      ),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: AppTheme.emerald.withValues(alpha: 0.1),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.person_add_alt_1_outlined,
                              size: 36,
                              color: AppTheme.emerald,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'لا يوجد أطفال مسجلون بعد',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.titleColor(context),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'أضف أطفالك للبدء في تعيين كروت ميزة ومتابعة مصاريفهم ومهامهم',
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
                              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                            ),
                            onPressed: () async {
                              await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const FamilyMembersScreen(),
                                ),
                              );
                              _loadData();
                            },
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text('إضافة بطل مالي جديد'),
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
                        final childId = c['id']?.toString() ?? '';
                        final childName = (c['full_name'] ?? 'ابن').toString();
                        final avatar = childAvatarOf(c is Map ? c : null);

                        return InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: childId.isEmpty
                              ? null
                              : () => ChildTransactionsSheet.show(
                                    context,
                                    childId: childId,
                                    childName: childName,
                                    avatar: avatar,
                                  ),
                          child: Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: AppTheme.cardBg(context),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: AppTheme.borderColor(context)),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 48,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: AppTheme.emerald.withValues(alpha: 0.14),
                                  ),
                                  child: Center(
                                    child: Text(avatar, style: const TextStyle(fontSize: 24)),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        childName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                          color: AppTheme.titleColor(context),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        c['card_number']?.toString() ?? '5061 •••• •••• 1234',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: AppTheme.textMuted,
                                          fontFamily: 'monospace',
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'اضغط لعرض كشف الحساب الكامل',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          color: isDark ? AppTheme.emerald : AppTheme.blue,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      '${((c['balance'] as num?) ?? 0).toDouble().toStringAsFixed(2)} ج.م',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 15,
                                        color: AppTheme.emeraldDark,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    GestureDetector(
                                      onTap: () {
                                        // Open the limits of THIS child (not the first one in the family)
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) => SpendingLimitsScreen(initialChildId: childId),
                                          ),
                                        );
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: (isDark ? AppTheme.emerald : AppTheme.navy)
                                              .withValues(alpha: 0.1),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          'حدود الصرف ⚙️',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: isDark ? AppTheme.emerald : AppTheme.navy,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  const SizedBox(height: 24),

                  // Recent Transactions Feed + Full Activity & Insights Hub Button
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'أحدث معاملات العائلة',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.titleColor(context),
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const ParentInsightsActivityScreen(initialTabIndex: 1),
                            ),
                          );
                        },
                        icon: const Icon(Icons.insights_rounded, size: 16),
                        label: const Text(
                          'عرض السجل الكامل والتنبيهات',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  if (_transactions.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(24),
                      alignment: Alignment.center,
                      child: const Text(
                        'لا توجد معاملات مسجلة حتى الآن',
                        style: TextStyle(color: AppTheme.textMuted),
                      ),
                    )
                  else
                    ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _transactions.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final t = _transactions[index];
                        final isIncome = (t['amount'] as num?)?.toDouble() != null &&
                            (t['amount'] as num) > 0;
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
                                    CircleAvatar(
                                      backgroundColor: isIncome
                                          ? AppTheme.emerald.withValues(alpha: 0.14)
                                          : AppTheme.coral.withValues(alpha: 0.14),
                                      radius: 20,
                                      child: Icon(
                                        isIncome
                                            ? Icons.arrow_downward
                                            : Icons.shopping_bag_outlined,
                                        color: isIncome ? AppTheme.emerald : AppTheme.coral,
                                        size: 18,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            (t['merchant'] ?? 'مشتريات').toString(),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14,
                                              color: AppTheme.titleColor(context),
                                            ),
                                          ),
                                          Text(
                                            '${t['child_name'] ?? 'الطفل'} · ${formatOverviewTxnDate(t['date'])}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: AppTheme.textMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${((t['amount'] as num?) ?? 0).toDouble().toStringAsFixed(2)} ج.م',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                  color: isIncome ? AppTheme.emeraldDark : AppTheme.coral,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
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
