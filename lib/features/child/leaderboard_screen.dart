import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/api_config.dart';
import '../../config/theme.dart';
import '../../core/api_client.dart';
import '../../core/auth_state.dart';
import '../../core/error_handler.dart';
import '../auth/auth_input_utils.dart';

class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({super.key});

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  List<Map<String, dynamic>> _rankings = [];

  @override
  void initState() {
    super.initState();
    _loadLeaderboard();
  }

  Future<void> _loadLeaderboard() async {
    if (mounted) {
      setState(() {
        _errorMessage = null;
        if (_rankings.isEmpty) _isLoading = true;
      });
    }
    try {
      AuthState? auth;
      try {
        auth = Provider.of<AuthState>(context, listen: false);
      } catch (_) {
        auth = null;
      }
      final currentUserId = auth?.user?['id'];

      final res = await ApiClient().get(ApiConfig.familyChildren);
      final kids = (res.data is Map ? res.data['children'] : null) as List? ?? [];

      // Sort by XP descending
      final sortedKids = List<Map<String, dynamic>>.from(
        kids.whereType<Map>().map((m) => Map<String, dynamic>.from(m)),
      );
      sortedKids.sort((a, b) {
        final xpA = (a['xp'] as num?)?.toInt() ?? 0;
        final xpB = (b['xp'] as num?)?.toInt() ?? 0;
        return xpB.compareTo(xpA);
      });

      final List<Map<String, dynamic>> loaded = [];
      for (int i = 0; i < sortedKids.length; i++) {
        final k = sortedKids[i];
        final isCurrent = currentUserId != null && k['id'] == currentUserId;
        final rawName = (k['full_name'] ?? 'بطل مالي').toString();
        loaded.add({
          'rank': i + 1,
          'name': isCurrent ? '$rawName (أنت)' : rawName,
          'avatar': i == 0
              ? '👑'
              : (i == 1 ? '🥈' : (i == 2 ? '🥉' : childAvatarOf(k))),
          'xp': (k['xp'] as num?)?.toInt() ?? 0,
          'level': (k['level'] as num?)?.toInt() ?? 1,
          'streak': (k['streak'] as num?)?.toInt() ?? 0,
          'isCurrent': isCurrent,
        });
      }

      if (!mounted) return;
      setState(() {
        _rankings = loaded;
        _isLoading = false;
        _errorMessage = null;
      });
    } catch (e) {
      if (!mounted) return;
      // Keep the last good list; the empty "first hero" state is only for a real empty family
      setState(() {
        _isLoading = false;
        _errorMessage = ApiErrorHandler.getErrorMessage(e);
      });
    }
  }

  /// Non-list states still need a scrollable so pull-to-refresh works.
  Widget _scrollableCenter(Widget child) {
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
    final bool isDark = AppTheme.isDark(context);

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      appBar: AppBar(
        title: const Text('لوحة شرف الأبطال 🏆'),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadLeaderboard,
          color: AppTheme.emerald,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Column(
              children: [
                // Top Trophy Banner
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0F2D52), Color(0xFF1E3A8A)],
                    ),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: const Column(
                    children: [
                      Text('🏆', style: TextStyle(fontSize: 42)),
                      SizedBox(height: 8),
                      Text(
                        'ترتيب أبطال العائلة',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'كل ما تنجز مهام وتحوش أكتر، هتجمع نقاط XP وتتصدر المركز الأول!',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Non-blocking error banner when refresh fails but cached rankings exist
                if (_errorMessage != null && _rankings.isNotEmpty)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppTheme.coral.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.coral.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.warning_amber_rounded, color: AppTheme.coral, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppTheme.coral,
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: _loadLeaderboard,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text(
                            'تحديث',
                            style: TextStyle(
                              color: AppTheme.coral,
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                if (_isLoading)
                  Expanded(
                    child: _scrollableCenter(
                      const CircularProgressIndicator(color: AppTheme.emerald),
                    ),
                  )
                else if (_errorMessage != null && _rankings.isEmpty)
                  Expanded(
                    child: _scrollableCenter(
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: AppTheme.cardBg(context),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: AppTheme.coral.withValues(alpha: 0.3)),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.error_outline, size: 44, color: AppTheme.coral),
                            const SizedBox(height: 12),
                            Text(
                              _errorMessage!,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                color: AppTheme.titleColor(context),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 16),
                            ElevatedButton.icon(
                              onPressed: _loadLeaderboard,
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
                    ),
                  )
                else if (_rankings.isEmpty)
                  Expanded(
                    child: _scrollableCenter(
                      Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: AppTheme.cardBg(context),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: AppTheme.borderColor(context)),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('🌟', style: TextStyle(fontSize: 36)),
                            const SizedBox(height: 8),
                            Text(
                              'أنت أول بطل مسجل في عائلتك!',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.titleColor(context),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'أنجز المهام وجمّع النقاط لتتصدر القمة.',
                              style: TextStyle(fontSize: 12, color: AppTheme.subtitleColor(context)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  Expanded(
                    child: ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: _rankings.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final r = _rankings[index];
                        final bool isCurrent = r['isCurrent'] == true;

                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                          decoration: BoxDecoration(
                            color: AppTheme.cardBg(context),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: isCurrent ? AppTheme.emerald : AppTheme.borderColor(context),
                              width: isCurrent ? 2 : 1,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: isCurrent
                                    ? AppTheme.emerald.withValues(alpha: 0.08)
                                    : Colors.black.withValues(alpha: isDark ? 0.14 : 0.02),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: r['rank'] == 1
                                      ? AppTheme.gold
                                      : (r['rank'] == 2
                                          ? const Color(0xFFE2E8F0)
                                          : (r['rank'] == 3
                                              ? const Color(0xFFFED7AA)
                                              : (isDark
                                                  ? Colors.white.withValues(alpha: 0.1)
                                                  : Colors.grey.shade100))),
                                  shape: BoxShape.circle,
                                ),
                                child: Center(
                                  child: Text(
                                    '${r['rank']}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      color: r['rank'] == 1
                                          ? AppTheme.navyDark
                                          : (r['rank'] <= 3
                                              ? AppTheme.navy
                                              : AppTheme.titleColor(context)),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text((r['avatar'] ?? '👦').toString(), style: const TextStyle(fontSize: 24)),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      (r['name'] ?? '').toString(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: isCurrent
                                            ? (isDark ? AppTheme.emerald : AppTheme.emeraldDark)
                                            : AppTheme.titleColor(context),
                                      ),
                                    ),
                                    Text(
                                      'المستوى ${r['level']} · ${r['streak']} أيام متتالية 🔥',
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
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: AppTheme.emerald.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '${r['xp']} XP',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    color: isDark ? AppTheme.emerald : AppTheme.emeraldDark,
                                    fontSize: 12,
                                  ),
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
        ),
      ),
    );
  }
}
