import 'package:flutter/material.dart';
import '../../config/api_config.dart';
import '../../config/theme.dart';
import '../../core/api_client.dart';
import '../../core/date_utils.dart';
import '../../core/error_handler.dart';

/// 3-tab hub wiring orphaned parent backend endpoints:
/// - Tab 1: Smart Family Insights (GET /api/family/insights)
/// - Tab 2: Family Activity Feed (GET /api/family/activity)
/// - Tab 3: Family Security Audit Logs (GET /api/audit-logs)
/// Also provides [ChildTransactionsSheet] wired to GET /api/transactions/child/{childId}.
class ParentInsightsActivityScreen extends StatefulWidget {
  final int initialTabIndex;

  const ParentInsightsActivityScreen({
    super.key,
    this.initialTabIndex = 0,
  });

  @override
  State<ParentInsightsActivityScreen> createState() => _ParentInsightsActivityScreenState();
}

class _ParentInsightsActivityScreenState extends State<ParentInsightsActivityScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  bool _loadingInsights = true;
  bool _loadingActivity = true;
  bool _loadingAudit = true;

  String? _insightsError;
  String? _activityError;
  String? _auditError;

  List<Map<String, dynamic>> _insights = [];
  List<Map<String, dynamic>> _activities = [];
  List<Map<String, dynamic>> _auditLogs = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 2),
    );
    _loadAll();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    await Future.wait([
      _loadInsights(),
      _loadActivity(),
      _loadAuditLogs(),
    ]);
  }

  Future<void> _loadInsights() async {
    if (!mounted) return;
    setState(() {
      _loadingInsights = true;
      _insightsError = null;
    });
    try {
      final res = await ApiClient().get(ApiConfig.familyInsights);
      final raw = res.data is List ? res.data as List : [];
      if (!mounted) return;
      setState(() {
        _insights = raw.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
        _loadingInsights = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _insightsError = ApiErrorHandler.getErrorMessage(e);
        _loadingInsights = false;
      });
    }
  }

  Future<void> _loadActivity() async {
    if (!mounted) return;
    setState(() {
      _loadingActivity = true;
      _activityError = null;
    });
    try {
      final res = await ApiClient().get(ApiConfig.familyActivity);
      final raw = res.data is List ? res.data as List : [];
      if (!mounted) return;
      setState(() {
        _activities = raw.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
        _loadingActivity = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _activityError = ApiErrorHandler.getErrorMessage(e);
        _loadingActivity = false;
      });
    }
  }

  Future<void> _loadAuditLogs() async {
    if (!mounted) return;
    setState(() {
      _loadingAudit = true;
      _auditError = null;
    });
    try {
      final res = await ApiClient().get(
        ApiConfig.auditLogs,
        queryParameters: {'limit': 50},
      );
      final raw = res.data is List ? res.data as List : [];
      if (!mounted) return;
      setState(() {
        _auditLogs = raw.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
        _loadingAudit = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _auditError = ApiErrorHandler.getErrorMessage(e);
        _loadingAudit = false;
      });
    }
  }

  String _pickLocalized(Map<String, dynamic> map, String arKey, String fallbackKey, [String defaultVal = '']) {
    final ar = map[arKey]?.toString().trim();
    if (ar != null && ar.isNotEmpty) return ar;
    final fb = map[fallbackKey]?.toString().trim();
    if (fb != null && fb.isNotEmpty) return fb;
    return defaultVal;
  }

  Color _severityColor(String severity) {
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

  IconData _insightIcon(String iconKey, String severity) {
    switch (iconKey.toLowerCase()) {
      case 'alert':
      case 'warning':
      case 'shield':
        return Icons.warning_amber_rounded;
      case 'savings':
      case 'goal':
      case 'piggy':
        return Icons.savings_rounded;
      case 'chore':
      case 'mission':
      case 'check':
        return Icons.task_alt_rounded;
      case 'card':
      case 'spending':
      case 'purchase':
        return Icons.credit_card_rounded;
      case 'star':
      case 'trophy':
      case 'badge':
        return Icons.emoji_events_rounded;
      default:
        return severity == 'good' ? Icons.lightbulb_rounded : Icons.insights_rounded;
    }
  }

  Color _parseHexColor(String? raw, Color fallback) {
    if (raw == null) return fallback;
    final cleaned = raw.trim().replaceFirst('#', '');
    if (cleaned.length == 6) {
      final v = int.tryParse('FF$cleaned', radix: 16);
      if (v != null) return Color(v);
    } else if (cleaned.length == 8) {
      final v = int.tryParse(cleaned, radix: 16);
      if (v != null) return Color(v);
    }
    return fallback;
  }

  String _formatDateTime(Object? raw) {
    final dt = parseServerDateTime(raw);
    if (dt == null) return '';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }

  String _translateAuditAction(String action) {
    switch (action) {
      case 'card_status_changed':
        return 'تغيير حالة كارت ميزة';
      case 'admin_card_status_override':
        return 'تدخل إداري على حالة الكارت';
      case 'card_replaced':
        return 'استخراج كارت ميزة بديل';
      case 'limits_updated':
      case 'spending_limits_updated':
        return 'تحديث حدود الصرف والفئات';
      case 'allowance_sent':
      case 'allowance_transferred':
        return 'تحويل مصروف للطفل';
      case 'mission_approved':
        return 'الموافقة على مهمة منزلية';
      case 'mission_rejected':
        return 'رفض مهمة منزلية';
      case 'purchase_approved':
        return 'الموافقة على عملية شراء';
      case 'purchase_rejected':
        return 'رفض عملية شراء';
      case 'password_changed':
        return 'تغيير كلمة المرور';
      case 'mfa_enabled':
        return 'تفعيل التحقق بخطوتين (2FA)';
      case 'mfa_disabled':
        return 'تعطيل التحقق بخطوتين (2FA)';
      case 'mfa_failed':
      case 'google_login_mfa_failed':
        return 'محاولة تحقق ثنائي فاشلة';
      case 'family_code_rotated':
        return 'تغيير كود العائلة';
      case 'child_created':
        return 'إضافة طفل جديد للعائلة';
      case 'child_deleted':
        return 'حذف حساب طفل';
      case 'child_pin_reset':
        return 'إعادة تعيين رمز PIN لطفل';
      case 'login_success':
      case 'parent_login_success':
        return 'تسجيل دخول ناجح';
      default:
        return action.replaceAll('_', ' ');
    }
  }

  String _translateActorRole(String? role) {
    switch (role?.toLowerCase()) {
      case 'parent':
        return 'ولي الأمر';
      case 'child':
        return 'بطل مالي (طفل)';
      case 'admin':
        return 'الإدارة المركزية';
      default:
        return role ?? 'النظام';
    }
  }

  Widget _scrollableMessage({
    required IconData icon,
    required Color iconColor,
    required String title,
    String? subtitle,
    VoidCallback? onRetry,
  }) {
    return LayoutBuilder(
      builder: (ctx, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 52, color: iconColor),
                  const SizedBox(height: 12),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.titleColor(ctx),
                    ),
                  ),
                  if (subtitle != null && subtitle.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      subtitle,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12.5, color: AppTheme.subtitleColor(ctx)),
                    ),
                  ],
                  if (onRetry != null) ...[
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('إعادة المحاولة'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInsightsTab() {
    final isDark = AppTheme.isDark(context);
    return RefreshIndicator(
      onRefresh: _loadInsights,
      color: isDark ? AppTheme.emerald : AppTheme.navy,
      child: _loadingInsights
          ? _scrollableMessage(
              icon: Icons.hourglass_top_rounded,
              iconColor: AppTheme.emerald,
              title: 'جاري تحليل نشاط العائلة...',
            )
          : _insightsError != null
              ? _scrollableMessage(
                  icon: Icons.error_outline,
                  iconColor: AppTheme.coral,
                  title: 'تعذر تحميل التنبيهات الذكية',
                  subtitle: _insightsError,
                  onRetry: _loadInsights,
                )
              : _insights.isEmpty
                  ? _scrollableMessage(
                      icon: Icons.tips_and_updates_outlined,
                      iconColor: AppTheme.emerald,
                      title: 'لا توجد تنبيهات ذكية حالياً',
                      subtitle: 'ستظهر هنا توصيات وتنبيهات مالية مخصصة مع نشاط أبنائك.',
                    )
                  : ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(20),
                      itemCount: _insights.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final item = _insights[index];
                        final severity = (item['severity'] ?? 'info').toString();
                        final color = _severityColor(severity);
                        final headline = _pickLocalized(item, 'text_ar', 'text', 'تنبيه مالي');
                        final detail = _pickLocalized(item, 'detail_ar', 'detail');

                        return Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: AppTheme.cardBg(context),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: color.withValues(alpha: 0.35)),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Icon(
                                  _insightIcon((item['icon'] ?? '').toString(), severity),
                                  color: color,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      headline,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14,
                                        color: AppTheme.titleColor(context),
                                      ),
                                    ),
                                    if (detail.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        detail,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color: AppTheme.subtitleColor(context),
                                          height: 1.45,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
    );
  }

  Widget _buildActivityTab() {
    final isDark = AppTheme.isDark(context);
    return RefreshIndicator(
      onRefresh: _loadActivity,
      color: isDark ? AppTheme.emerald : AppTheme.navy,
      child: _loadingActivity
          ? _scrollableMessage(
              icon: Icons.hourglass_top_rounded,
              iconColor: AppTheme.blue,
              title: 'جاري تحميل سجل نشاط العائلة...',
            )
          : _activityError != null
              ? _scrollableMessage(
                  icon: Icons.error_outline,
                  iconColor: AppTheme.coral,
                  title: 'تعذر تحميل سجل النشاط',
                  subtitle: _activityError,
                  onRetry: _loadActivity,
                )
              : _activities.isEmpty
                  ? _scrollableMessage(
                      icon: Icons.timeline_rounded,
                      iconColor: AppTheme.blue,
                      title: 'لا توجد أنشطة مسجلة بعد',
                      subtitle: 'سيظهر هنا السجل الزمني للمهام والمصروف والمدخرات والمشتريات.',
                    )
                  : ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(20),
                      itemCount: _activities.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final item = _activities[index];
                        final title = _pickLocalized(item, 'title_ar', 'title', 'نشاط عائلي');
                        final body = _pickLocalized(item, 'body_ar', 'body');
                        final childName = item['child_name']?.toString().trim();
                        final dateStr = _formatDateTime(item['created_date']);
                        final accent = _parseHexColor(item['color']?.toString(), AppTheme.emerald);

                        return Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppTheme.cardBg(context),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppTheme.borderColor(context)),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 10,
                                height: 10,
                                margin: const EdgeInsets.only(top: 6),
                                decoration: BoxDecoration(
                                  color: accent,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            title,
                                            style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 13.5,
                                              color: AppTheme.titleColor(context),
                                            ),
                                          ),
                                        ),
                                        if (childName != null && childName.isNotEmpty)
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: accent.withValues(alpha: 0.14),
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              childName,
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.bold,
                                                color: accent,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    if (body.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        body,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: AppTheme.subtitleColor(context),
                                          height: 1.4,
                                        ),
                                      ),
                                    ],
                                    if (dateStr.isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      Text(
                                        dateStr,
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          color: AppTheme.textMuted,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
    );
  }

  Widget _buildAuditTab() {
    final isDark = AppTheme.isDark(context);
    return RefreshIndicator(
      onRefresh: _loadAuditLogs,
      color: isDark ? AppTheme.emerald : AppTheme.navy,
      child: _loadingAudit
          ? _scrollableMessage(
              icon: Icons.shield_outlined,
              iconColor: AppTheme.navy,
              title: 'جاري تحميل سجل الأمان...',
            )
          : _auditError != null
              ? _scrollableMessage(
                  icon: Icons.error_outline,
                  iconColor: AppTheme.coral,
                  title: 'تعذر تحميل سجل الأمان',
                  subtitle: _auditError,
                  onRetry: _loadAuditLogs,
                )
              : _auditLogs.isEmpty
                  ? _scrollableMessage(
                      icon: Icons.verified_user_outlined,
                      iconColor: AppTheme.emerald,
                      title: 'سجل الأمان فارغ حالياً',
                      subtitle: 'سيتم توثيق كافة التعديلات الأمنية وتغييرات البطاقات والحدود هنا.',
                    )
                  : ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(20),
                      itemCount: _auditLogs.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final log = _auditLogs[index];
                        final actionRaw = (log['action'] ?? '').toString();
                        final actionLabel = _translateAuditAction(actionRaw);
                        final actorRole = _translateActorRole(log['actor_role']?.toString());
                        final dateStr = _formatDateTime(log['created_date']);
                        final isAlert = actionRaw.contains('failed') ||
                            actionRaw.contains('deleted') ||
                            actionRaw.contains('disabled');
                        final accent = isAlert ? AppTheme.coral : AppTheme.navy;

                        return Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppTheme.cardBg(context),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppTheme.borderColor(context)),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: (isDark && !isAlert ? AppTheme.emerald : accent)
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  isAlert ? Icons.gpp_maybe_outlined : Icons.security_rounded,
                                  color: isDark && !isAlert ? AppTheme.emerald : accent,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      actionLabel,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13.5,
                                        color: AppTheme.titleColor(context),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'بواسطة: $actorRole${dateStr.isNotEmpty ? ' · $dateStr' : ''}',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: AppTheme.subtitleColor(context),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final accent = isDark ? AppTheme.emerald : AppTheme.navy;

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      appBar: AppBar(
        title: const Text('التنبيهات وسجل العائلة 📊'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'تحديث',
            onPressed: _loadAll,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: accent,
          labelColor: accent,
          unselectedLabelColor: AppTheme.textMuted,
          labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
          tabs: const [
            Tab(icon: Icon(Icons.lightbulb_outline, size: 18), text: 'التنبيهات الذكية'),
            Tab(icon: Icon(Icons.history_rounded, size: 18), text: 'سجل النشاط'),
            Tab(icon: Icon(Icons.shield_outlined, size: 18), text: 'سجل الأمان'),
          ],
        ),
      ),
      body: SafeArea(
        child: TabBarView(
          controller: _tabController,
          children: [
            _buildInsightsTab(),
            _buildActivityTab(),
            _buildAuditTab(),
          ],
        ),
      ),
    );
  }
}

/// Modal bottom sheet displaying the full transaction statement for a single child
/// via GET /api/transactions/child/{childId}.
class ChildTransactionsSheet extends StatefulWidget {
  final String childId;
  final String childName;
  final String avatar;

  const ChildTransactionsSheet({
    super.key,
    required this.childId,
    required this.childName,
    this.avatar = '👦',
  });

  static Future<void> show(
    BuildContext context, {
    required String childId,
    required String childName,
    String avatar = '👦',
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ChildTransactionsSheet(
        childId: childId,
        childName: childName,
        avatar: avatar,
      ),
    );
  }

  @override
  State<ChildTransactionsSheet> createState() => _ChildTransactionsSheetState();
}

class _ChildTransactionsSheetState extends State<ChildTransactionsSheet> {
  bool _isLoading = true;
  String? _error;
  List<Map<String, dynamic>> _transactions = [];
  String _filter = 'all'; // 'all' | 'credit' | 'debit'

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final res = await ApiClient().get(
        ApiConfig.childTransactions(widget.childId),
        queryParameters: {'limit': 100},
      );
      final raw = res.data is List ? res.data as List : [];
      if (!mounted) return;
      setState(() {
        _transactions = raw.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = ApiErrorHandler.getErrorMessage(e);
        _isLoading = false;
      });
    }
  }

  String _formatDate(Object? raw) {
    final dt = parseServerDateTime(raw);
    if (dt == null) return '';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }

  String _typeLabel(String type) {
    switch (type.toLowerCase()) {
      case 'allowance':
        return 'مصروف';
      case 'chore_reward':
      case 'mission':
        return 'مكافأة مهمة';
      case 'card_purchase':
      case 'purchase':
        return 'شراء بالكارت';
      case 'savings_deposit':
        return 'إيداع ادخار';
      case 'savings_withdraw':
        return 'سحب من الادخار';
      case 'game_reward':
        return 'مكافأة لعبة';
      case 'redemption':
        return 'استبدال مكافأة';
      default:
        return 'معاملة مالية';
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _transactions.where((t) {
      if (_filter == 'all') return true;
      final dir = (t['direction'] ?? '').toString().toLowerCase();
      return dir == _filter;
    }).toList();

    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      builder: (ctx, scrollController) => Container(
        decoration: BoxDecoration(
          color: AppTheme.scaffoldBg(ctx),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: AppTheme.borderColor(ctx),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: AppTheme.emerald.withValues(alpha: 0.14),
                    child: Text(widget.avatar, style: const TextStyle(fontSize: 22)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'كشف حساب ${widget.childName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.titleColor(ctx),
                          ),
                        ),
                        Text(
                          '${_transactions.length} معاملة مسجلة',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.subtitleColor(ctx),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
              child: Row(
                children: [
                  _chip('الكل', 'all'),
                  const SizedBox(width: 8),
                  _chip('إيداعات', 'credit'),
                  const SizedBox(width: 8),
                  _chip('مصروفات', 'debit'),
                ],
              ),
            ),
            const Divider(height: 16),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator(color: AppTheme.emerald))
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.error_outline, color: AppTheme.coral, size: 42),
                                const SizedBox(height: 10),
                                Text(
                                  _error!,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: AppTheme.coral, fontSize: 13),
                                ),
                                const SizedBox(height: 12),
                                ElevatedButton.icon(
                                  onPressed: _load,
                                  icon: const Icon(Icons.refresh, size: 18),
                                  label: const Text('إعادة المحاولة'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : filtered.isEmpty
                          ? Center(
                              child: Text(
                                'لا توجد معاملات مطابقة حالياً',
                                style: TextStyle(color: AppTheme.subtitleColor(ctx)),
                              ),
                            )
                          : ListView.separated(
                              controller: scrollController,
                              padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 10),
                              itemBuilder: (context, index) {
                                final t = filtered[index];
                                final isCredit = (t['direction'] ?? '').toString().toLowerCase() == 'credit';
                                final amount = ((t['amount'] as num?) ?? 0).toDouble();
                                final desc = (t['description'] ?? t['title'] ?? t['merchant'] ?? 'معاملة').toString();
                                final typeText = _typeLabel((t['type'] ?? '').toString());
                                final dateText = _formatDate(t['created_date'] ?? t['date']);

                                return Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: AppTheme.cardBg(context),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: AppTheme.borderColor(context)),
                                  ),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        radius: 20,
                                        backgroundColor: (isCredit ? AppTheme.emerald : AppTheme.coral)
                                            .withValues(alpha: 0.14),
                                        child: Icon(
                                          isCredit ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                                          color: isCredit ? AppTheme.emerald : AppTheme.coral,
                                          size: 18,
                                        ),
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
                                                fontSize: 13.5,
                                                color: AppTheme.titleColor(context),
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '$typeText${dateText.isNotEmpty ? ' · $dateText' : ''}',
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
                                      const SizedBox(width: 8),
                                      Text(
                                        '${isCredit ? '+' : '-'}${amount.toStringAsFixed(2)} ج.م',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13.5,
                                          color: isCredit ? AppTheme.emeraldDark : AppTheme.coral,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String label, String key) {
    final selected = _filter == key;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (v) {
        if (v) setState(() => _filter = key);
      },
      selectedColor: AppTheme.navy,
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.bold,
        color: selected ? Colors.white : AppTheme.subtitleColor(context),
      ),
    );
  }
}
