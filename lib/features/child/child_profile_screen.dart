import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../config/api_config.dart';
import '../../config/theme.dart';
import '../../core/api_client.dart';
import '../../core/app_preferences.dart';
import '../../core/auth_state.dart';
import '../../core/notification_service.dart';
import '../auth/auth_input_utils.dart';
import '../auth/role_select_screen.dart';
import '../shared/notifications_screen.dart';

/// Arabic fallback dictionary matching backend `services/badges.py` BADGE_DEFS.
const Map<String, Map<String, String>> _arabicBadgeFallbacks = {
  'first_chore': {
    'name': 'الخطوات الأولى',
    'desc': 'أتممت أول مهمة تمت الموافقة عليها',
  },
  'game_explorer': {
    'name': 'مستكشف الألعاب',
    'desc': 'لعبت كل لعبة تعليمية مرة واحدة على الأقل',
  },
  'perfect_day': {
    'name': 'اليوم المثالي',
    'desc': 'أتممت جميع الألعاب التعليمية في يوم واحد',
  },
  'week_streak': {
    'name': 'سلسلة 7 أيام',
    'desc': '7 أيام متتالية من النشاط والتعلم',
  },
  'super_saver': {
    'name': 'المدّخر الخارق',
    'desc': 'حققت هدف ادخار بالكامل',
  },
  'big_earner': {
    'name': 'النجم المتميّز',
    'desc': 'حصلت على 500 نقطة خبرة إجمالاً',
  },
};

const Map<String, String> _englishBadgeNameMap = {
  'first steps': 'first_chore',
  'game explorer': 'game_explorer',
  'perfect day': 'perfect_day',
  '7-day streak': 'week_streak',
  'super saver': 'super_saver',
  'big earner': 'big_earner',
};

class ChildProfileScreen extends StatefulWidget {
  const ChildProfileScreen({super.key, this.refreshSignal});

  /// Bumped by ChildNavShell when this tab is reopened, so the IndexedStack tab refetches.
  final ValueNotifier<int>? refreshSignal;

  @override
  State<ChildProfileScreen> createState() => _ChildProfileScreenState();
}

class _ChildProfileScreenState extends State<ChildProfileScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  Map<String, dynamic>? _walletData;
  List<Map<String, dynamic>> _badges = [];
  bool _badgesError = false;

  @override
  void initState() {
    super.initState();
    widget.refreshSignal?.addListener(_handleRefresh);
    // checkAuth has just fetched /auth/me, so skip the duplicate user refresh on first load
    _loadProfileData(refreshUser: false);
  }

  @override
  void dispose() {
    widget.refreshSignal?.removeListener(_handleRefresh);
    super.dispose();
  }

  void _handleRefresh() {
    _loadProfileData();
  }

  Map<String, dynamic> _parseBadge(dynamic raw) {
    final Map<dynamic, dynamic> b = raw is Map ? raw : const {};
    final String id = (b['id'] ?? '').toString().trim();
    final String rawName = (b['name'] ?? '').toString().trim();
    final String nameAr = (b['name_ar'] ?? '').toString().trim();
    final String rawDesc = (b['desc'] ?? b['description'] ?? '').toString().trim();
    final String descAr = (b['desc_ar'] ?? b['description_ar'] ?? '').toString().trim();

    final String fallbackKey = _arabicBadgeFallbacks.containsKey(id)
        ? id
        : (_englishBadgeNameMap[rawName.toLowerCase()] ?? '');
    final fallback = _arabicBadgeFallbacks[fallbackKey];

    return {
      'id': id,
      'name': nameAr.isNotEmpty
          ? nameAr
          : (fallback?['name'] ?? (rawName.isNotEmpty ? rawName : 'وسام')),
      'icon': (b['icon'] ?? '🏅').toString(),
      'earned': b['unlocked'] == true || b['earned'] == true,
      'desc': descAr.isNotEmpty
          ? descAr
          : (fallback?['desc'] ?? rawDesc),
    };
  }

  Future<void> _loadProfileData({bool refreshUser = true}) async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    AuthState? auth;
    try {
      auth = Provider.of<AuthState>(context, listen: false);
    } catch (_) {
      auth = null;
    }

    // XP / level / streak come from AuthState: refresh them alongside the wallet fetch
    final Future<void> userRefresh = (refreshUser && auth != null)
        ? auth.refreshCurrentUser()
        : Future<void>.value();

    try {
      final client = ApiClient();
      final walletRes = await client.get(ApiConfig.walletMe);

      // Badges come only from the server (BUG-044); on failure keep the last server list
      List<dynamic>? rawBadges;
      try {
        final bRes = await client.get(ApiConfig.badgesMine);
        if (bRes.data is List) {
          rawBadges = bRes.data;
        } else if (bRes.data is Map && bRes.data['badges'] is List) {
          rawBadges = bRes.data['badges'];
        }
      } catch (_) {}

      if (!mounted) return;
      setState(() {
        if (walletRes.data != null && walletRes.data is Map) {
          _walletData = Map<String, dynamic>.from(walletRes.data as Map);
        }

        if (rawBadges != null) {
          _badges = rawBadges.map<Map<String, dynamic>>(_parseBadge).toList();
        }
        _badgesError = rawBadges == null;
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorMessage =
              'تعذر تحميل بيانات المحفظة والملف الشخصي. يرجى التحقق من الاتصال وإعادة المحاولة.';
          _isLoading = false;
        });
      }
    }
    // refreshCurrentUser never throws (keeps the old state on failure)
    await userRefresh;
  }

  Future<void> _openExternalLink(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذر فتح الرابط حالياً، يرجى المحاولة لاحقاً'),
            backgroundColor: AppTheme.coral,
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تعذر فتح الرابط حالياً، يرجى المحاولة لاحقاً'),
          backgroundColor: AppTheme.coral,
        ),
      );
    }
  }

  Future<void> _confirmAndLogout(AuthState? auth) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'تأكيد تسجيل الخروج 👋',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: Text(
          'هل أنت متأكد أنك تريد تسجيل الخروج من حسابك؟ ستحتاج كود العائلة ورمز الـ PIN للدخول مرة أخرى.',
          style: TextStyle(fontSize: 13, color: AppTheme.subtitleColor(context)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.coral),
            child: const Text('تسجيل الخروج'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    if (auth != null) {
      await auth.logout();
    }
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const RoleSelectScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    AuthState? auth;
    try {
      auth = Provider.of<AuthState>(context);
    } catch (_) {
      auth = null;
    }
    AppPreferencesProvider? prefs;
    try {
      prefs = Provider.of<AppPreferencesProvider>(context);
    } catch (_) {
      prefs = null;
    }
    NotificationService? notifService;
    try {
      notifService = Provider.of<NotificationService>(context);
    } catch (_) {
      notifService = null;
    }

    final user = auth?.user ?? const <String, dynamic>{};
    final bool isDark = AppTheme.isDark(context);
    final int unreadCount = notifService?.unreadCount ?? 0;

    final String name = (user['full_name'] ?? user['name'] ?? 'البطل المالي').toString();
    final String avatar = childAvatarOf(user);
    final int level = user['level'] is int ? user['level'] as int : int.tryParse('${user['level']}') ?? 1;
    final int xp = user['xp'] is int ? user['xp'] as int : int.tryParse('${user['xp']}') ?? 0;
    final int streak = user['streak'] is int ? user['streak'] as int : int.tryParse('${user['streak']}') ?? 0;

    final double savingsBalance = ((_walletData?['savings_balance'] as num?) ?? 0.0).toDouble();
    final double totalBalance = ((_walletData?['balance'] as num?) ?? 0.0).toDouble();
    final int financialScore = ((_walletData?['financial_score'] as num?) ?? 50).toInt();

    if (_isLoading && _walletData == null) {
      return Scaffold(
        backgroundColor: AppTheme.scaffoldBg(context),
        appBar: AppBar(title: const Text('الملف الشخصي للبطل 🌟')),
        body: const Center(child: CircularProgressIndicator(color: AppTheme.emerald)),
      );
    }

    if (_errorMessage != null && _walletData == null) {
      return Scaffold(
        backgroundColor: AppTheme.scaffoldBg(context),
        appBar: AppBar(title: const Text('الملف الشخصي للبطل 🌟')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.error_outline, size: 64, color: AppTheme.coral),
                const SizedBox(height: 16),
                Text(
                  _errorMessage!,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, color: AppTheme.titleColor(context)),
                ),
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: _loadProfileData,
                  icon: const Icon(Icons.refresh),
                  label: const Text('إعادة المحاولة'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      appBar: AppBar(
        title: const Text('الملف الشخصي للبطل 🌟'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadProfileData,
            tooltip: 'تحديث البيانات',
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadProfileData,
          color: AppTheme.emerald,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Column(
              children: [
                if (_errorMessage != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.coral.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.coral.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.warning_amber_rounded, color: AppTheme.coral),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: const TextStyle(color: AppTheme.coral, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),

                // Avatar & Name Card
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: AppTheme.cardBg(context),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: AppTheme.borderColor(context)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.16 : 0.02),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Container(
                        width: 80,
                        height: 80,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppTheme.emerald.withValues(alpha: 0.15),
                          border: Border.all(color: AppTheme.emerald, width: 3),
                        ),
                        child: Center(
                          child: Text(avatar, style: const TextStyle(fontSize: 42)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.titleColor(context),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppTheme.emerald.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          'المستوى $level 🏅',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: isDark ? AppTheme.emerald : AppTheme.emeraldDark,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),

                      // Stats Row (Expanded items prevent narrow-screen overflow)
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                        decoration: BoxDecoration(
                          color: AppTheme.scaffoldBg(context),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          children: [
                            Expanded(child: _buildStat('نقاط الخبرة', '$xp XP', AppTheme.gold)),
                            Container(width: 1, height: 28, color: AppTheme.borderColor(context)),
                            Expanded(child: _buildStat('الحماسة المتتالية', '$streak أيام 🔥', AppTheme.coral)),
                            Container(width: 1, height: 28, color: AppTheme.borderColor(context)),
                            Expanded(child: _buildStat('الوعي المالي', '$financialScore%', AppTheme.emerald)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Financial Overview Card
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
                      Text(
                        'ملخص الأموال والادخار:',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.titleColor(context),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: AppTheme.navy.withValues(alpha: isDark ? 0.3 : 0.04),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: AppTheme.borderColor(context)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'رصيد الكارت المتاح',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
                                  ),
                                  const SizedBox(height: 4),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: AlignmentDirectional.centerStart,
                                    child: Text(
                                      '${totalBalance.toStringAsFixed(2)} ج.م',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 16,
                                        color: AppTheme.titleColor(context),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: AppTheme.emerald.withValues(alpha: isDark ? 0.14 : 0.06),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: AppTheme.emerald.withValues(alpha: 0.25)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'محفوظ في الأهداف',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
                                  ),
                                  const SizedBox(height: 4),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: AlignmentDirectional.centerStart,
                                    child: Text(
                                      '${savingsBalance.toStringAsFixed(2)} ج.م',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 16,
                                        color: isDark ? AppTheme.emerald : AppTheme.emeraldDark,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Badges & Achievements Section (BUG-044)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'أوسمة وإنجازات البطل 🏆',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.titleColor(context),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${_badges.where((b) => b['earned'] == true).length}/${_badges.length} مفتوح',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: isDark ? AppTheme.emerald : AppTheme.emeraldDark,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                if (_badgesError && _badges.isEmpty)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.coral.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Text(
                      'تعذر تحميل الأوسمة، اسحب للتحديث 🔄',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.coral,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  )
                else if (_badges.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppTheme.cardBg(context),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppTheme.borderColor(context)),
                    ),
                    child: Column(
                      children: [
                        const Text('🏅', style: TextStyle(fontSize: 32)),
                        const SizedBox(height: 8),
                        Text(
                          'ابدأ رحلة الأوسمة!',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: AppTheme.titleColor(context),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'أنجز مهامك والألعاب التعليمية لتحصل على أول وسام شرف.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: AppTheme.subtitleColor(context)),
                        ),
                      ],
                    ),
                  )
                else
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _badges.length,
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                      childAspectRatio: 0.85,
                    ),
                    itemBuilder: (context, index) {
                      final b = _badges[index];
                      final bool isEarned = b['earned'] == true;

                      return Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: isEarned
                              ? AppTheme.cardBg(context)
                              : (isDark
                                  ? Colors.white.withValues(alpha: 0.04)
                                  : Colors.grey.shade100),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isEarned
                                ? AppTheme.gold.withValues(alpha: 0.5)
                                : AppTheme.borderColor(context),
                            width: isEarned ? 1.5 : 1,
                          ),
                          boxShadow: isEarned
                              ? [
                                  BoxShadow(
                                    color: AppTheme.gold.withValues(alpha: 0.08),
                                    blurRadius: 8,
                                    offset: const Offset(0, 3),
                                  ),
                                ]
                              : null,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              isEarned ? (b['icon'] ?? '🏅').toString() : '🔒',
                              style: TextStyle(
                                fontSize: 28,
                                color: isEarned ? null : Colors.grey,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              (b['name'] ?? '').toString(),
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 11,
                                color: isEarned
                                    ? AppTheme.titleColor(context)
                                    : AppTheme.textMuted,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              (b['desc'] ?? '').toString(),
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 9, color: AppTheme.textMuted),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                const SizedBox(height: 24),

                // Preferences & Shortcuts Card (Dark Mode, Notifications, Privacy & Terms)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: AppTheme.cardBg(context),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppTheme.borderColor(context)),
                  ),
                  child: Column(
                    children: [
                      if (prefs != null)
                        ListTile(
                          leading: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppTheme.purple.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              prefs.isDarkMode ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                              color: AppTheme.purple,
                              size: 20,
                            ),
                          ),
                          title: Text(
                            'الوضع الداكن',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                              color: AppTheme.titleColor(context),
                            ),
                          ),
                          subtitle: Text(
                            prefs.isDarkMode ? 'مفعل لراحة العينين 🌙' : 'الوضع النهاري الساطع ☀️',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppTheme.subtitleColor(context),
                            ),
                          ),
                          trailing: Switch(
                            value: prefs.isDarkMode,
                            activeColor: AppTheme.emerald,
                            onChanged: (val) => prefs!.setThemeMode(
                              val ? ThemeMode.dark : ThemeMode.light,
                            ),
                          ),
                        ),
                      if (prefs != null)
                        Divider(color: AppTheme.borderColor(context), height: 1, indent: 16, endIndent: 16),
                      ListTile(
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppTheme.emerald.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.notifications_active_outlined,
                            color: AppTheme.emerald,
                            size: 20,
                          ),
                        ),
                        title: Text(
                          'مركز الإشعارات 🔔',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                            color: AppTheme.titleColor(context),
                          ),
                        ),
                        subtitle: Text(
                          unreadCount > 0
                              ? 'لديك $unreadCount إشعارات غير مقروءة'
                              : 'تنبيهات المهام والمصروف والأوسمة',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppTheme.subtitleColor(context),
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (unreadCount > 0)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppTheme.coral,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  unreadCount > 9 ? '9+' : '$unreadCount',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            const SizedBox(width: 4),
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
                      Divider(color: AppTheme.borderColor(context), height: 1, indent: 16, endIndent: 16),
                      ListTile(
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppTheme.blue.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.privacy_tip_outlined, color: AppTheme.blue, size: 20),
                        ),
                        title: Text(
                          'سياسة الخصوصية',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                            color: AppTheme.titleColor(context),
                          ),
                        ),
                        trailing: const Icon(Icons.open_in_new_rounded, size: 18, color: AppTheme.textMuted),
                        onTap: () => _openExternalLink(ApiConfig.privacyPolicyUrl),
                      ),
                      Divider(color: AppTheme.borderColor(context), height: 1, indent: 16, endIndent: 16),
                      ListTile(
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppTheme.gold.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.description_outlined, color: AppTheme.gold, size: 20),
                        ),
                        title: Text(
                          'شروط الاستخدام',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                            color: AppTheme.titleColor(context),
                          ),
                        ),
                        trailing: const Icon(Icons.open_in_new_rounded, size: 18, color: AppTheme.textMuted),
                        onTap: () => _openExternalLink(ApiConfig.termsOfServiceUrl),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // Logout Button with Confirmation Dialog
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _confirmAndLogout(auth),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: AppTheme.coral),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    icon: const Icon(Icons.logout, color: AppTheme.coral),
                    label: const Text(
                      'تسجيل الخروج من الحساب',
                      style: TextStyle(
                        color: AppTheme.coral,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // App Version Badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.cardBg(context),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.borderColor(context)),
                  ),
                  child: const Text(
                    'FinFamily v${ApiConfig.currentAppVersion}',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppTheme.textMuted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStat(String title, String val, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              val,
              maxLines: 1,
              style: TextStyle(
                fontWeight: FontWeight.w900,
                fontSize: 14,
                color: color,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 10, color: AppTheme.textMuted),
          ),
        ],
      ),
    );
  }
}
