import 'package:flutter/material.dart';
import '../../config/api_config.dart';
import '../../config/theme.dart';
import '../../core/api_client.dart';
import '../../core/error_handler.dart';
import '../../core/idempotency.dart';
import '../../models/mission_model.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/custom_text_field.dart';

class GoalsScreen extends StatefulWidget {
  const GoalsScreen({super.key});

  @override
  State<GoalsScreen> createState() => _GoalsScreenState();
}

class _GoalsScreenState extends State<GoalsScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  List<GoalModel> _goals = [];

  @override
  void initState() {
    super.initState();
    _loadGoals();
  }

  Future<void> _loadGoals() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final res = await ApiClient().get(ApiConfig.walletMe);
      final data = res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : <String, dynamic>{};
      final rawGoals = (data['savings_goals'] as List?) ?? [];

      final List<GoalModel> loaded = rawGoals.map((g) {
        final target = (g['target'] as num?)?.toDouble() ?? 100.0;
        final current = (g['current'] as num?)?.toDouble() ?? 0.0;
        final remaining = (target - current).clamp(0.0, double.infinity);
        final pct = target > 0 ? (current / target).clamp(0.0, 1.0) : 0.0;

        final String eta;
        final String aiNote;
        if (current >= target) {
          eta = 'مكتمل بنجاح! 🏆';
          aiNote = 'مبروك يا بطل! حققت هدفك بالكامل وتقدر تستمتع بيه دلوقتي! 🎉';
        } else if (pct >= 0.75) {
          eta = 'خلال أسبوع تقريباً ⚡';
          aiNote = 'قربت جداً! باقي لك ${remaining.toStringAsFixed(2)} ج.م فقط لتحقيق الهدف!';
        } else if (pct >= 0.4) {
          eta = 'خلال 2-3 أسابيع ⏳';
          aiNote = 'ماشي بخطوات ممتازة! واصل إنجاز المهام لزيادة رصيدك.';
        } else {
          eta = 'خلال شهر تقريباً 🎯';
          aiNote = 'بداية رائعة! حوش جزء من مصروفك ومهامك اليومية عشان توصله أسرع.';
        }

        return GoalModel(
          id: (g['id'] ?? '').toString(),
          name: (g['name'] ?? '').toString(),
          target: target,
          current: current,
          icon: (g['icon'] ?? '🎯').toString(),
          color: (g['color'] ?? '#00B894').toString(),
          eta: eta,
          aiNote: aiNote,
        );
      }).toList();

      if (!mounted) return;
      setState(() {
        _goals = loaded;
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

  Future<void> _depositToGoal(int index) async {
    final goal = _goals[index];
    final depositedAmount = await showDialog<double>(
      context: context,
      builder: (_) => _GoalDepositDialog(
        goal: goal,
        onDeposited: () {
          if (mounted) _loadGoals();
        },
      ),
    );
    if (depositedAmount == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('عاش يا بطل! تم تحويش ${depositedAmount.toStringAsFixed(2)} ج.م في هدفك 🚀'),
        backgroundColor: AppTheme.emerald,
      ),
    );
  }

  Future<void> _withdrawFromGoal(int index) async {
    final goal = _goals[index];
    final withdrawnAmount = await showDialog<double>(
      context: context,
      builder: (_) => _GoalWithdrawDialog(
        goal: goal,
        onCompletedOrRetry: () {
          if (mounted) _loadGoals();
        },
      ),
    );
    if (withdrawnAmount == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'تم سحب ${withdrawnAmount.toStringAsFixed(2)} ج.م من الهدف وإعادتها لكارت ميزة 💳',
        ),
        backgroundColor: AppTheme.navy,
      ),
    );
  }

  void _deleteGoal(int index) {
    final g = _goals[index];
    bool isDeleting = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => PopScope(
          // No back/barrier dismissal while the delete is in flight
          canPop: !isDeleting,
          child: AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Text(
              'حذف هدف الادخار 🗑️',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            content: Text(
              'هل أنت متأكد من حذف هدف "${g.name}"؟ سيتم استرداد أي رصيد محوش به تلقائياً إلى كارت ميزة الخاص بك.',
              style: TextStyle(fontSize: 13, color: AppTheme.subtitleColor(context)),
            ),
            actions: [
              TextButton(
                onPressed: isDeleting ? null : () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              ElevatedButton(
                onPressed: isDeleting
                    ? null
                    : () async {
                        setDialogState(() => isDeleting = true);
                        try {
                          await ApiClient().delete(ApiConfig.goalDelete(g.id));
                          if (ctx.mounted && (ModalRoute.of(ctx)?.isCurrent ?? false)) {
                            Navigator.pop(ctx);
                          }
                          if (!mounted) return;
                          _loadGoals();

                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('تم حذف هدف "${g.name}" بنجاح'),
                              backgroundColor: AppTheme.coral,
                            ),
                          );
                        } catch (e) {
                          if (ctx.mounted) setDialogState(() => isDeleting = false);
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(ApiErrorHandler.getErrorMessage(e)),
                              backgroundColor: AppTheme.coral,
                            ),
                          );
                        }
                      },
                style: ElevatedButton.styleFrom(backgroundColor: AppTheme.coral),
                child: isDeleting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('تأكيد الحذف'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showAddGoalDialog() async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.cardBg(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _AddGoalBottomSheet(
        onCreated: () {
          if (mounted) _loadGoals();
        },
      ),
    );
    if (created != true || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('تم إنشاء هدف الادخار بنجاح! بالتوفيق يا بطل 🌟'),
        backgroundColor: AppTheme.emerald,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = AppTheme.isDark(context);

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      appBar: AppBar(
        title: const Text('حصالة الأحلام والأهداف 🎯'),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadGoals,
          color: AppTheme.emerald,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Banner
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0F2D52), Color(0xFF1E3A8A)],
                    ),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppTheme.gold.withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                        ),
                        child: const Text('💡', style: TextStyle(fontSize: 28)),
                      ),
                      const SizedBox(width: 14),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'نصيحة الكوتش الذكي:',
                              style: TextStyle(
                                color: AppTheme.gold,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'تقسيم الحلم الكبير لأهداف أسبوعية صغيرة يخليك توصله أسرع!',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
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
                        'أهدافي الحالية:',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.titleColor(context),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      onPressed: _showAddGoalDialog,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.emerald,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      ),
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('هدف جديد', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                if (_isLoading)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: CircularProgressIndicator(color: AppTheme.emerald),
                    ),
                  )
                else if (_errorMessage != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: AppTheme.cardBg(context),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppTheme.coral.withValues(alpha: 0.3)),
                    ),
                    child: Column(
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
                          onPressed: _loadGoals,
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
                else if (_goals.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(28),
                    decoration: BoxDecoration(
                      color: AppTheme.cardBg(context),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppTheme.borderColor(context)),
                    ),
                    child: Column(
                      children: [
                        const Text('🎯', style: TextStyle(fontSize: 40)),
                        const SizedBox(height: 12),
                        Text(
                          'ليس لديك أهداف ادخار حالياً',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.titleColor(context),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'اضغط على "هدف جديد" وحدد ما ترغب بشرائه وابدأ التحويش!',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: AppTheme.subtitleColor(context)),
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton(
                          onPressed: _showAddGoalDialog,
                          style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emerald),
                          child: const Text('إضافة أول هدف 🚀'),
                        ),
                      ],
                    ),
                  )
                else
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _goals.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 16),
                    itemBuilder: (context, index) {
                      final g = _goals[index];
                      final progress = (g.current / g.target).clamp(0.0, 1.0);
                      final isComplete = g.current >= g.target;

                      return Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: AppTheme.cardBg(context),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: isComplete ? AppTheme.emerald : AppTheme.borderColor(context),
                            width: isComplete ? 2 : 1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: isDark ? 0.16 : 0.02),
                              blurRadius: 10,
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
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: AppTheme.emerald.withValues(alpha: 0.12),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Text(g.icon, style: const TextStyle(fontSize: 26)),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        g.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 15,
                                          color: AppTheme.titleColor(context),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'تم جمع ${g.current.toStringAsFixed(2)} من ${g.target.toStringAsFixed(2)} ج.م',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: AppTheme.subtitleColor(context),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                if (isComplete)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: AppTheme.emerald,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: const Text(
                                      'مكتمل 🎉',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  )
                                else
                                  ElevatedButton(
                                    onPressed: () => _depositToGoal(index),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppTheme.emerald,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    ),
                                    child: const Text('تحويش +', style: TextStyle(fontSize: 12)),
                                  ),
                                const SizedBox(width: 2),
                                PopupMenuButton<String>(
                                  icon: const Icon(Icons.more_vert, size: 20, color: AppTheme.textMuted),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                  onSelected: (val) {
                                    if (val == 'withdraw') {
                                      _withdrawFromGoal(index);
                                    } else if (val == 'delete') {
                                      _deleteGoal(index);
                                    }
                                  },
                                  itemBuilder: (ctx) => [
                                    PopupMenuItem(
                                      value: 'withdraw',
                                      enabled: g.current > 0,
                                      child: Row(
                                        children: [
                                          Icon(Icons.arrow_back, size: 18, color: AppTheme.titleColor(context)),
                                          const SizedBox(width: 8),
                                          const Text('سحب مبالغ للكارت ↩️', style: TextStyle(fontSize: 12)),
                                        ],
                                      ),
                                    ),
                                    const PopupMenuItem(
                                      value: 'delete',
                                      child: Row(
                                        children: [
                                          Icon(Icons.delete_outline, size: 18, color: AppTheme.coral),
                                          SizedBox(width: 8),
                                          Text('حذف الهدف 🗑️', style: TextStyle(fontSize: 12, color: AppTheme.coral)),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: LinearProgressIndicator(
                                value: progress,
                                minHeight: 8,
                                backgroundColor: AppTheme.borderColor(context),
                                valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.emerald),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Flexible(
                                  child: Text(
                                    'النسبة المكتملة: ${(progress * 100).toInt()}%',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: AppTheme.titleColor(context),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    'المتبقي: ${(g.target - g.current).clamp(0.0, double.infinity).toStringAsFixed(2)} ج.م',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                                  ),
                                ),
                              ],
                            ),
                            // Computed ETA & Saving Tip Box
                            if (g.eta.isNotEmpty || g.aiNote.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: isComplete
                                      ? AppTheme.emerald.withValues(alpha: isDark ? 0.16 : 0.08)
                                      : AppTheme.gold.withValues(alpha: isDark ? 0.12 : 0.1),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isComplete
                                        ? AppTheme.emerald.withValues(alpha: 0.3)
                                        : AppTheme.gold.withValues(alpha: 0.35),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (g.eta.isNotEmpty)
                                      Row(
                                        children: [
                                          Icon(
                                            isComplete ? Icons.emoji_events_rounded : Icons.schedule_rounded,
                                            size: 14,
                                            color: isComplete
                                                ? AppTheme.emerald
                                                : (isDark ? AppTheme.gold : Colors.amber.shade900),
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              'الوقت المتوقع: ${g.eta}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w800,
                                                color: isComplete
                                                    ? (isDark ? AppTheme.emerald : AppTheme.emeraldDark)
                                                    : (isDark ? AppTheme.gold : Colors.amber.shade900),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    if (g.aiNote.isNotEmpty) ...[
                                      if (g.eta.isNotEmpty) const SizedBox(height: 4),
                                      Text(
                                        '💡 ${g.aiNote}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: AppTheme.subtitleColor(context),
                                          height: 1.35,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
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

class _GoalDepositDialog extends StatefulWidget {
  final GoalModel goal;
  final VoidCallback onDeposited;

  const _GoalDepositDialog({required this.goal, required this.onDeposited});

  @override
  State<_GoalDepositDialog> createState() => _GoalDepositDialogState();
}

class _GoalDepositDialogState extends State<_GoalDepositDialog> {
  final TextEditingController _amountController = TextEditingController();
  bool _isDepositing = false;
  String? _dialogError;
  String? _pendingIdempotencyKey;

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final raw = normalizeArabicDigits(_amountController.text.trim());
    final val = double.tryParse(raw) ?? 0.0;
    if (val <= 0) {
      setState(() => _dialogError = 'يرجى إدخال مبلغ صحيح');
      return;
    }
    if (val > 100000) {
      setState(() => _dialogError = 'الحد الأقصى للإيداع هو 100,000 ج.م');
      return;
    }
    // Backend rejects deposits above the goal's remaining amount (compare in piastres)
    final remaining = (widget.goal.target - widget.goal.current).clamp(0.0, double.infinity);
    if ((val * 100).round() > (remaining * 100).round()) {
      setState(
        () => _dialogError = 'المبلغ يتجاوز المتبقي للهدف (${remaining.toStringAsFixed(2)} ج.م)',
      );
      return;
    }

    _pendingIdempotencyKey ??= generateIdempotencyKey('goal_dep');

    setState(() {
      _isDepositing = true;
      _dialogError = null;
    });

    try {
      await ApiClient().post(
        ApiConfig.goalDeposit(widget.goal.id),
        data: {
          'amount': val,
          'idempotency_key': _pendingIdempotencyKey,
        },
      );
      _pendingIdempotencyKey = null;
      widget.onDeposited();
      if (!mounted) return;
      Navigator.pop(context, val);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isDepositing = false;
        _dialogError = ApiErrorHandler.getErrorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isDepositing,
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'تحويش في "${widget.goal.name}" 🎯',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _amountController,
                onChanged: (_) => _pendingIdempotencyKey = null,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'المبلغ المراد إيداعه (ج.م)',
                  hintText: 'مثلاً: 20',
                  suffixText: 'ج.م',
                  filled: true,
                  fillColor: AppTheme.scaffoldBg(context),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              if (_dialogError != null) ...[
                const SizedBox(height: 8),
                Text(_dialogError!, style: const TextStyle(color: AppTheme.coral, fontSize: 12)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _isDepositing ? null : () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: _isDepositing ? null : _submit,
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emerald),
            child: _isDepositing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Text('إيداع'),
          ),
        ],
      ),
    );
  }
}

class _GoalWithdrawDialog extends StatefulWidget {
  final GoalModel goal;
  final VoidCallback onCompletedOrRetry;

  const _GoalWithdrawDialog({required this.goal, required this.onCompletedOrRetry});

  @override
  State<_GoalWithdrawDialog> createState() => _GoalWithdrawDialogState();
}

class _GoalWithdrawDialogState extends State<_GoalWithdrawDialog> {
  final TextEditingController _amountController = TextEditingController();
  bool _isSubmitting = false;
  String? _dialogError;
  String? _pendingIdempotencyKey;

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final raw = normalizeArabicDigits(_amountController.text.trim());
    final val = double.tryParse(raw) ?? 0.0;
    if (val <= 0 || (val * 100).round() > (widget.goal.current * 100).round()) {
      setState(
        () => _dialogError =
            'يرجى إدخال مبلغ صحيح لا يتجاوز ${widget.goal.current.toStringAsFixed(2)} ج.م',
      );
      return;
    }

    _pendingIdempotencyKey ??= generateIdempotencyKey('goal_wd');

    setState(() {
      _isSubmitting = true;
      _dialogError = null;
    });

    try {
      await ApiClient().post(
        ApiConfig.goalWithdraw(widget.goal.id),
        data: {
          'amount': val,
          'idempotency_key': _pendingIdempotencyKey,
        },
      );
      _pendingIdempotencyKey = null;
      widget.onCompletedOrRetry();
      if (!mounted) return;
      Navigator.pop(context, val);
    } catch (e) {
      // Reload parent goals in case a timed-out withdraw actually committed
      widget.onCompletedOrRetry();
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
          'سحب من "${widget.goal.name}" ↩️',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'الرصيد المتوفر في الهدف: ${widget.goal.current.toStringAsFixed(2)} ج.م',
                style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _amountController,
                onChanged: (_) => _pendingIdempotencyKey = null,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'المبلغ المراد سحبه (ج.م)',
                  hintText: 'مثلاً: 10',
                  suffixText: 'ج.م',
                  filled: true,
                  fillColor: AppTheme.scaffoldBg(context),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              if (_dialogError != null) ...[
                const SizedBox(height: 8),
                Text(_dialogError!, style: const TextStyle(color: AppTheme.coral, fontSize: 12)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _isSubmitting ? null : () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: _isSubmitting ? null : _submit,
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.navy),
            child: _isSubmitting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Text('سحب للكارت'),
          ),
        ],
      ),
    );
  }
}

class _AddGoalBottomSheet extends StatefulWidget {
  final VoidCallback onCreated;

  const _AddGoalBottomSheet({required this.onCreated});

  @override
  State<_AddGoalBottomSheet> createState() => _AddGoalBottomSheetState();
}

class _AddGoalBottomSheetState extends State<_AddGoalBottomSheet> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _targetController = TextEditingController();
  String _selectedIcon = '🎯';
  bool _isSubmitting = false;
  String? _modalError;

  static const List<String> _icons = ['🎯', '🎮', '🚲', '👟', '📱', '🎧', '🛹', '📚', '👕', '⭐'];

  @override
  void dispose() {
    _nameController.dispose();
    _targetController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameController.text.trim();
    final rawTarget = normalizeArabicDigits(_targetController.text.trim());
    final target = double.tryParse(rawTarget) ?? 0.0;

    if (name.isEmpty) {
      setState(() => _modalError = 'اكتب اسم الشيء الذي تريد تحويش ثمنه');
      return;
    }
    if (target <= 0) {
      setState(() => _modalError = 'أدخل المبلغ المستهدف بشكل صحيح');
      return;
    }
    // Backend SavingsGoalCreate requires target >= 10
    if (target < 10) {
      setState(() => _modalError = 'الحد الأدنى للهدف هو 10 ج.م');
      return;
    }
    if (target > 1000000) {
      setState(() => _modalError = 'الحد الأقصى للهدف هو 1,000,000 ج.م');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _modalError = null;
    });

    try {
      await ApiClient().post(
        ApiConfig.goalsMe,
        data: {
          'name': name,
          'target': target,
          'icon': _selectedIcon,
        },
      );
      widget.onCreated();
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _modalError = ApiErrorHandler.getErrorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isSubmitting,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsetsDirectional.only(
            start: 24,
            end: 24,
            top: 24,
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
                      'تحديد هدف ادخار جديد 🎯',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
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
              const SizedBox(height: 16),

              if (_modalError != null) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.coral.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _modalError!,
                    style: const TextStyle(color: AppTheme.coral, fontSize: 12),
                  ),
                ),
                const SizedBox(height: 12),
              ],

              TextField(
                controller: _nameController,
                decoration: InputDecoration(
                  labelText: 'اسم الهدف / ما ترغب بشرائه',
                  hintText: 'مثلاً: دراجة جديدة، سماعات رأس',
                  filled: true,
                  fillColor: AppTheme.scaffoldBg(context),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 14),

              TextField(
                controller: _targetController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'المبلغ المستهدف (ج.م)',
                  hintText: 'مثلاً: 350',
                  suffixText: 'ج.م',
                  filled: true,
                  fillColor: AppTheme.scaffoldBg(context),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 16),

              Text(
                'اختر أيقونة الهدف:',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: AppTheme.titleColor(context),
                ),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: _icons.map((ic) {
                    final isSel = _selectedIcon == ic;
                    return GestureDetector(
                      onTap: _isSubmitting ? null : () => setState(() => _selectedIcon = ic),
                      child: Container(
                        margin: const EdgeInsetsDirectional.only(end: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: isSel
                              ? AppTheme.emerald.withValues(alpha: 0.15)
                              : AppTheme.scaffoldBg(context),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSel ? AppTheme.emerald : AppTheme.borderColor(context),
                            width: isSel ? 2 : 1,
                          ),
                        ),
                        child: Text(ic, style: const TextStyle(fontSize: 22)),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 24),

              CustomButton(
                text: 'إنشاء الهدف والبدء في التحويش 🚀',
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
