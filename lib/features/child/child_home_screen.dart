import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/api_config.dart';
import '../../config/theme.dart';
import '../../core/api_client.dart';
import '../../core/auth_state.dart';
import '../../core/error_handler.dart';
import '../../core/notification_service.dart';
import '../auth/auth_input_utils.dart';
import '../shared/notifications_screen.dart';
import 'child_coach_screen.dart';
import 'goals_screen.dart';
import 'leaderboard_screen.dart';
import 'learn_screen.dart';
import 'missions_screen.dart';

class ChildHomeScreen extends StatefulWidget {
  const ChildHomeScreen({super.key, this.refreshSignal});

  /// Bumped by ChildNavShell when this tab is reopened, so the IndexedStack tab refetches.
  final ValueNotifier<int>? refreshSignal;

  @override
  State<ChildHomeScreen> createState() => _ChildHomeScreenState();
}

class _ChildHomeScreenState extends State<ChildHomeScreen> {
  bool _isLoading = true;
  bool _hasLoadedOnce = false;
  double _balance = 0.0;
  String _cardNumber = '';
  int _activeMissionsCount = 0;
  String? _firstGoalName;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    widget.refreshSignal?.addListener(_handleRefresh);
    // checkAuth has just fetched /auth/me, so skip the duplicate user refresh on first load
    _loadData(refreshUser: false);
  }

  @override
  void dispose() {
    widget.refreshSignal?.removeListener(_handleRefresh);
    super.dispose();
  }

  void _handleRefresh() {
    _loadData();
  }

  Future<void> _loadData({bool refreshUser = true}) async {
    if (mounted && !_hasLoadedOnce) {
      setState(() => _isLoading = true);
    }

    // Refresh level/XP/streak (server-side apply_xp / touch_streak) alongside the wallet fetch
    AuthState? auth;
    try {
      auth = Provider.of<AuthState>(context, listen: false);
    } catch (_) {
      auth = null;
    }
    final Future<void> userRefresh = (refreshUser && auth != null)
        ? auth.refreshCurrentUser()
        : Future<void>.value();

    try {
      final walletRes = await ApiClient().get(ApiConfig.walletMe);
      final wallet = walletRes.data is Map
          ? Map<String, dynamic>.from(walletRes.data as Map)
          : <String, dynamic>{};

      // Optionally load the count of chores ready to do (status-filtered, so it is not capped by the
      // newest-50 page and does not count submitted items or redemption requests)
      int? missionsCount;
      try {
        final missionsRes = await ApiClient().get(
          ApiConfig.missionsMine,
          queryParameters: {'status': 'pending', 'limit': 100},
        );
        final mList = missionsRes.data as List? ?? [];
        missionsCount = mList
            .where((m) => (m['kind'] ?? 'chore') == 'chore' && m['status'] == 'pending')
            .length;
      } catch (_) {}

      final goals = (wallet['savings_goals'] as List?) ?? [];

      if (!mounted) return;
      setState(() {
        _balance = (wallet['balance'] as num?)?.toDouble() ?? 0.0;
        _cardNumber = wallet['card_number']?.toString() ?? '';
        // Keep the previous count if only the missions request failed
        if (missionsCount != null) _activeMissionsCount = missionsCount;
        // Clear the name when the last goal was deleted
        _firstGoalName = goals.isNotEmpty ? goals.first['name']?.toString() : null;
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
    // refreshCurrentUser never throws (keeps the old state on failure)
    await userRefresh;
  }

  Widget _buildBalanceLoadingCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          colors: [Color(0xFF00B894), Color(0xFF059669)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: AppTheme.emerald.withValues(alpha: 0.25),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'رصيد كارت ميزة المتاح',
                style: TextStyle(color: Colors.white, fontSize: 13),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.gold,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'meeza',
                  style: TextStyle(
                    color: AppTheme.navyDark,
                    fontWeight: FontWeight.w900,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Container(
                width: 140,
                height: 32,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.24),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(width: 12),
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            width: 190,
            height: 14,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(6),
            ),
          ),
        ],
      ),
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
    NotificationService? notifService;
    try {
      notifService = Provider.of<NotificationService>(context);
    } catch (_) {
      notifService = null;
    }
    final int unreadCount = notifService?.unreadCount ?? 0;

    final user = auth?.user;
    final childName = (user?['full_name'] ?? 'بطل مالي').toString();
    final String avatar = childAvatarOf(user);
    final int level = (user?['level'] as num?)?.toInt() ?? 1;
    final int xp = (user?['xp'] as num?)?.toInt() ?? 0;
    final int streak = (user?['streak'] as num?)?.toInt() ?? 0;
    final String greeting = DateTime.now().hour < 12
        ? 'صباح الخير يا بطل! ☀️'
        : 'مساء الخير يا بطل! 🌙';
    final bool isDark = AppTheme.isDark(context);

    // Backend LEVEL_THRESHOLDS = [(1, 0), (2, 400), (3, 900), (4, 1600), (5, 2500), (6, 3600), (7, 5000), (8, 7000)]
    const thresholds = [0, 400, 900, 1600, 2500, 3600, 5000, 7000];
    int currentFloor = 0;
    int nextCeiling = 400;
    if (level >= 1 && level <= thresholds.length) {
      currentFloor = thresholds[level - 1];
      if (level < thresholds.length) {
        nextCeiling = thresholds[level];
      } else {
        nextCeiling = currentFloor + 2500;
      }
    } else {
      currentFloor = (level - 1) * 1000;
      nextCeiling = level * 1000;
    }
    final int range = nextCeiling - currentFloor;
    final double xpProgress = range > 0 ? ((xp - currentFloor) / range).clamp(0.0, 1.0) : 1.0;

    final bool hasReadyMissions = _activeMissionsCount > 0;

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadData,
          color: AppTheme.emerald,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header: Avatar, Greeting, Name, Streak & Notifications Bell
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: AppTheme.emerald.withValues(alpha: 0.15),
                              border: Border.all(color: AppTheme.emerald, width: 2),
                            ),
                            child: Center(
                              child: Text(avatar, style: const TextStyle(fontSize: 26)),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  greeting,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.subtitleColor(context),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  childName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w900,
                                    color: AppTheme.titleColor(context),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    // Streak badge
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppTheme.gold.withValues(alpha: 0.16)
                            : Colors.amber.shade50,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppTheme.gold),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('🔥', style: TextStyle(fontSize: 14)),
                          const SizedBox(width: 3),
                          Text(
                            '$streak يوم',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: isDark ? AppTheme.gold : Colors.amber.shade900,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    // Notifications Bell with Live Unread Badge
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          decoration: BoxDecoration(
                            color: AppTheme.cardBg(context),
                            shape: BoxShape.circle,
                            border: Border.all(color: AppTheme.borderColor(context)),
                          ),
                          child: IconButton(
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const NotificationsScreen(),
                                ),
                              ).then((_) => _loadData());
                            },
                            icon: Icon(
                              unreadCount > 0
                                  ? Icons.notifications_active_rounded
                                  : Icons.notifications_outlined,
                              color: AppTheme.titleColor(context),
                              size: 22,
                            ),
                            tooltip: 'مركز الإشعارات',
                            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                            padding: const EdgeInsets.all(8),
                          ),
                        ),
                        if (unreadCount > 0)
                          Positioned(
                            top: -2,
                            right: -2,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                              constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                              decoration: const BoxDecoration(
                                color: AppTheme.coral,
                                shape: BoxShape.circle,
                              ),
                              child: Center(
                                child: Text(
                                  unreadCount > 9 ? '9+' : '$unreadCount',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // Error message if any (BUG-089)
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
                        const Icon(Icons.error_outline, color: AppTheme.coral, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: const TextStyle(
                              color: AppTheme.coral,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _loadData,
                          icon: const Icon(Icons.refresh, size: 16, color: AppTheme.coral),
                          label: const Text(
                            'إعادة المحاولة',
                            style: TextStyle(color: AppTheme.coral, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                  ),

                // Level & XP Bar
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0F2D52), Color(0xFF1E3A8A)],
                    ),
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.navy.withValues(alpha: 0.2),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                const Text('⭐', style: TextStyle(fontSize: 18)),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    'المستوى $level · بطل التوفير',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '$xp / $nextCeiling XP',
                            style: const TextStyle(
                              color: AppTheme.gold,
                              fontWeight: FontWeight.w900,
                              fontSize: 12,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: xpProgress,
                          minHeight: 8,
                          backgroundColor: Colors.white24,
                          valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.emerald),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Quick Balance & Card Preview (loading shimmer on initial fetch)
                if (_isLoading && !_hasLoadedOnce)
                  _buildBalanceLoadingCard()
                else
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      gradient: const LinearGradient(
                        colors: [Color(0xFF00B894), Color(0xFF059669)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AppTheme.emerald.withValues(alpha: 0.35),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Flexible(
                              child: Text(
                                'رصيد كارت ميزة المتاح',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: Colors.white, fontSize: 13),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: AppTheme.gold,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Text(
                                'meeza',
                                style: TextStyle(
                                  color: AppTheme.navyDark,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Row(
                            children: [
                              Text(
                                _balance.toStringAsFixed(2),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 34,
                                  fontWeight: FontWeight.w900,
                                  fontFamily: 'monospace',
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Text(
                                'ج.م',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            _cardNumber.isNotEmpty ? _cardNumber : '•••• •••• •••• ••••',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 14,
                              letterSpacing: 2,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 24),

                // Quick Actions Grid
                Row(
                  children: [
                    _QuickAction(
                      emoji: '🧹',
                      title: 'المهام والفلوس',
                      subtitle: _activeMissionsCount > 0
                          ? '$_activeMissionsCount مهمات جاهزة'
                          : 'عرض مهامك المالية',
                      color: AppTheme.blue,
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const MissionsScreen()),
                        ).then((_) => _loadData());
                      },
                    ),
                    const SizedBox(width: 12),
                    _QuickAction(
                      emoji: '🎯',
                      title: 'حصالة الأحلام',
                      subtitle: _firstGoalName != null ? _firstGoalName! : 'أهداف الادخار 🚲',
                      color: AppTheme.purple,
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const GoalsScreen()),
                        ).then((_) => _loadData());
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _QuickAction(
                      emoji: '🤖',
                      title: 'صديقي المالي',
                      subtitle: 'اسأل الذكاء الاصطناعي',
                      color: AppTheme.emerald,
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const ChildCoachScreen()),
                        );
                      },
                    ),
                    const SizedBox(width: 12),
                    _QuickAction(
                      emoji: '🏆',
                      title: 'لوحة الأبطال',
                      subtitle: 'ترتيب العائلة 🥇',
                      color: AppTheme.gold,
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const LeaderboardScreen()),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 24),

                // Real Dynamic Actionable Challenge Card
                InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () {
                    if (hasReadyMissions) {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const MissionsScreen()),
                      ).then((_) => _loadData());
                    } else {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const LearnScreen()),
                      ).then((_) => _loadData());
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: AppTheme.cardBg(context),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: hasReadyMissions
                            ? AppTheme.emerald.withValues(alpha: 0.5)
                            : AppTheme.gold.withValues(alpha: 0.6),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: (hasReadyMissions ? AppTheme.emerald : AppTheme.gold)
                              .withValues(alpha: 0.08),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 50,
                          height: 50,
                          decoration: BoxDecoration(
                            color: (hasReadyMissions ? AppTheme.emerald : AppTheme.gold)
                                .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Center(
                            child: Text(
                              hasReadyMissions ? '🎯' : '🌟',
                              style: const TextStyle(fontSize: 26),
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                hasReadyMissions
                                    ? 'تحدي اليوم: أنجز مهمتك الآن!'
                                    : 'تحدي اليوم المثالي ⚡',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                  color: AppTheme.titleColor(context),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                hasReadyMissions
                                    ? 'عندك $_activeMissionsCount مهام جاهزة — أنجز مهمة واكسب فلوسك!'
                                    : 'العب تحديات اليوم في تعلم والعب واكسب بونص اليوم المثالي (100 XP + 50 ج.م)!',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.subtitleColor(context),
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: hasReadyMissions ? AppTheme.emerald : AppTheme.gold,
                          size: 26,
                        ),
                      ],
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
}

class _QuickAction extends StatelessWidget {
  final String emoji;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  const _QuickAction({
    required this.emoji,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppTheme.cardBg(context),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppTheme.borderColor(context)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.16 : 0.03),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: isDark ? 0.2 : 0.12),
                  shape: BoxShape.circle,
                ),
                child: Text(emoji, style: const TextStyle(fontSize: 22)),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                  color: AppTheme.titleColor(context),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: AppTheme.subtitleColor(context),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
