import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/api_config.dart';
import '../../config/theme.dart';
import '../../core/api_client.dart';
import '../../core/auth_state.dart';
import '../../core/error_handler.dart';
import '../../models/mission_model.dart';
import '../../widgets/custom_text_field.dart';

/// Parses a /missions/mine item. XP mirrors the backend award on approval:
/// chores give int(reward) XP (review_mission → apply_xp(child, int(mission.reward))), redemptions give none.
@visibleForTesting
MissionModel parseChildMission(Map m) {
  final kind = (m['kind'] ?? 'chore').toString();
  final reward = ((m['reward_egp'] ?? m['reward'] ?? m['reward_amount'] ?? 0.0) as num).toDouble();
  return MissionModel(
    id: (m['id'] ?? '').toString(),
    title: (m['title'] ?? 'مهمة عائلية').toString(),
    description: (m['description'] ?? '').toString(),
    rewardAmount: reward,
    rewardXp: m['reward_xp'] != null
        ? (m['reward_xp'] as num).toInt()
        : (kind == 'chore' ? reward.toInt() : 0),
    status: (m['status'] ?? 'pending').toString(),
    kind: kind,
    proofText: (m['proof_text'] ?? m['proof'])?.toString(),
    proofUrl: m['proof_url']?.toString(),
  );
}

/// Joins several /missions/mine pages in order, keeping the first occurrence of each mission id.
@visibleForTesting
List<Map> mergeMissionPages(List<List<dynamic>> pages) {
  final seen = <String>{};
  final merged = <Map>[];
  for (final page in pages) {
    for (final m in page) {
      if (m is! Map) continue;
      final id = (m['id'] ?? '').toString();
      if (id.isNotEmpty && !seen.add(id)) continue;
      merged.add(m);
    }
  }
  return merged;
}

const List<Map<String, String>> _redemptionCategories = [
  {'id': 'Entertainment', 'label': 'ترفيه وسينما 🎬'},
  {'id': 'Shopping', 'label': 'تسوق ومشتريات 🛍️'},
  {'id': 'Education', 'label': 'تعليم وكتب 🎓'},
  {'id': 'Gaming', 'label': 'ألعاب فيديو 🎮'},
  {'id': 'Food', 'label': 'أكل ومطاعم 🍔'},
  {'id': 'Toys', 'label': 'ألعاب ودمى 🧸'},
  {'id': 'Sports', 'label': 'رياضة ⚽'},
  {'id': 'Other', 'label': 'أخرى 🎁'},
];

class MissionsScreen extends StatefulWidget {
  const MissionsScreen({super.key});

  @override
  State<MissionsScreen> createState() => _MissionsScreenState();
}

class _MissionsScreenState extends State<MissionsScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  List<MissionModel> _missions = [];
  // Parent's note on reviewed missions (review_note), keyed by mission id
  Map<String, String> _reviewNotes = {};

  @override
  void initState() {
    super.initState();
    _loadMissions();
  }

  Future<void> _loadMissions() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final api = ApiClient();
      // Actionable missions are fetched by status so they never drop off the newest-50 page;
      // the unfiltered page only supplies recent history (approved / rejected).
      final responses = await Future.wait([
        api.get(ApiConfig.missionsMine, queryParameters: {'status': 'pending', 'limit': 100}),
        api.get(ApiConfig.missionsMine, queryParameters: {'status': 'submitted', 'limit': 100}),
        api.get(ApiConfig.missionsMine, queryParameters: {'limit': 50}),
      ]);
      final rawList = mergeMissionPages(
        responses.map((r) => (r.data as List?) ?? <dynamic>[]).toList(),
      );

      final List<MissionModel> loaded = rawList.map(parseChildMission).toList();
      final Map<String, String> notes = {};
      for (final m in rawList) {
        final note = m['review_note']?.toString().trim() ?? '';
        if (note.isNotEmpty) notes[(m['id'] ?? '').toString()] = note;
      }

      if (!mounted) return;
      setState(() {
        _missions = loaded;
        _reviewNotes = notes;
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

  Future<void> _refreshAuthUserSafely() async {
    if (!mounted) return;
    try {
      await Provider.of<AuthState>(context, listen: false).refreshCurrentUser();
    } catch (_) {
      // Optional in standalone widget tests without AuthState
    }
  }

  Future<void> _submitMission(int index) async {
    final submitted = await showDialog<bool>(
      context: context,
      builder: (_) => _SubmitMissionDialog(
        mission: _missions[index],
        // Refresh the list and user streak whenever the submit succeeds
        onSubmitted: () {
          if (mounted) {
            _loadMissions();
            _refreshAuthUserSafely();
          }
        },
      ),
    );
    if (submitted != true || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('تم إرسال إشعار الإنجاز لولي الأمر للموافقة وصرف المكافأة! 🎉'),
        backgroundColor: AppTheme.emerald,
      ),
    );
  }

  Future<void> _showRedemptionDialog() async {
    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _RedemptionDialog(
        onRedeemed: () {
          if (mounted) {
            _loadMissions();
            _refreshAuthUserSafely();
          }
        },
      ),
    );
    if (created != true || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('تم إرسال طلب استبدال المكافأة لولي الأمر للموافقة عليها! 🎁'),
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
        title: const Text('المهام والفلوس (Missions) 🧹'),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadMissions,
          color: AppTheme.emerald,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Motivational Card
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
                        child: const Text('⭐', style: TextStyle(fontSize: 28)),
                      ),
                      const SizedBox(width: 14),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'أنجز مهامك واكسب فلوس حقيقية!',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'كل مهمة بتخلصها بيتحول ثمنها لكارت ميزة بتاعك أول ما بابا/ماما يوافقوا عليها 💳',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 11,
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
                        'قائمة المهام العائلية:',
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
                    TextButton.icon(
                      onPressed: _showRedemptionDialog,
                      icon: const Icon(Icons.redeem, size: 18, color: AppTheme.emerald),
                      label: const Text(
                        'طلب استبدال 🏆',
                        style: TextStyle(
                          color: AppTheme.emerald,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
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
                          onPressed: _loadMissions,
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
                else if (_missions.isEmpty)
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
                        const Text('🎉', style: TextStyle(fontSize: 40)),
                        const SizedBox(height: 12),
                        Text(
                          'لا توجد مهام حالية مخصصة لك',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.titleColor(context),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'اطلب من بابا أو ماما إضافة مهمة منزلية جديدة لتحصل على مكافأة في كارتك!',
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
                    itemCount: _missions.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final m = _missions[index];

                      Color badgeColor;
                      String statusText;
                      Color textColor;

                      switch (m.status) {
                        case 'approved':
                        case 'completed':
                          badgeColor = AppTheme.emerald.withValues(alpha: 0.15);
                          textColor = isDark ? AppTheme.emerald : AppTheme.emeraldDark;
                          statusText = m.isRedemption
                              ? 'تمت الموافقة على طلب الصرف ✅'
                              : 'تمت الموافقة وصرف المكافأة ✅';
                          break;
                        case 'submitted':
                          badgeColor = AppTheme.gold.withValues(alpha: 0.2);
                          textColor = isDark ? AppTheme.gold : Colors.amber.shade900;
                          statusText = m.isRedemption
                              ? 'طلب صرف قيد مراجعة الوالدين ⏳'
                              : 'قيد مراجعة الوالدين ⏳';
                          break;
                        case 'rejected':
                          badgeColor = AppTheme.coral.withValues(alpha: 0.12);
                          textColor = AppTheme.coral;
                          statusText = m.isRedemption ? 'تم رفض الطلب ❌' : 'رفضها ولي الأمر ❌';
                          break;
                        default:
                          badgeColor = AppTheme.blue.withValues(alpha: 0.12);
                          textColor = AppTheme.blue;
                          statusText = 'جاهزة للإنجاز 🚀';
                      }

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
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    m.title,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15,
                                      color: AppTheme.titleColor(context),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: badgeColor,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      statusText,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: textColor,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (m.description.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                m.description,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.subtitleColor(context),
                                ),
                              ),
                            ],
                            if (m.isRejected && (_reviewNotes[m.id] ?? '').isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                'ملاحظة ولي الأمر: ${_reviewNotes[m.id]}',
                                style: const TextStyle(fontSize: 12, color: AppTheme.coral),
                              ),
                            ],
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                Expanded(
                                  child: Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: (m.isRedemption ? AppTheme.coral : AppTheme.emerald)
                                              .withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          // Redemptions are deducted from the balance, chores pay a reward
                                          '${m.isRedemption ? '-' : '+'}${m.rewardAmount.toStringAsFixed(2)} ج.م',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 13,
                                            color: m.isRedemption
                                                ? AppTheme.coral
                                                : (isDark ? AppTheme.emerald : AppTheme.emeraldDark),
                                          ),
                                        ),
                                      ),
                                      if (m.rewardXp > 0)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: AppTheme.gold.withValues(alpha: 0.2),
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            '+${m.rewardXp} XP ⭐',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 12,
                                              color: isDark ? AppTheme.gold : Colors.amber.shade900,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                if (m.status == 'pending' && m.isChore) ...[
                                  const SizedBox(width: 8),
                                  ElevatedButton(
                                    onPressed: () => _submitMission(index),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppTheme.emerald,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                    ),
                                    child: const Text('أنجزت المهمة ✅', style: TextStyle(fontSize: 12)),
                                  ),
                                ],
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

/// Reward redemption dialog. Owns its controllers so they are safely disposed on every dismissal path.
class _RedemptionDialog extends StatefulWidget {
  final VoidCallback onRedeemed;

  const _RedemptionDialog({required this.onRedeemed});

  @override
  State<_RedemptionDialog> createState() => _RedemptionDialogState();
}

class _RedemptionDialogState extends State<_RedemptionDialog> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _amountController = TextEditingController(text: '50.00');
  String _selectedCategory = 'Entertainment';
  bool _isSubmitting = false;
  String? _dialogError;

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _dialogError = 'يرجى إدخال اسم المكافأة');
      return;
    }
    final normalizedAmt = normalizeArabicDigits(_amountController.text.trim());
    final amt = double.tryParse(normalizedAmt);
    if (amt == null || amt <= 0) {
      setState(() => _dialogError = 'يرجى إدخال مبلغ صحيح');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _dialogError = null;
    });

    try {
      await ApiClient().post(
        ApiConfig.missionsRedeem,
        data: {
          'title': title,
          'reward': amt,
          'category': _selectedCategory,
          'icon': '🏆',
        },
      );

      widget.onRedeemed();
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
        title: Row(
          children: [
            const Text('🏆 ', style: TextStyle(fontSize: 22)),
            Expanded(
              child: Text(
                'طلب استبدال مكافأة',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.titleColor(context),
                ),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'اطلب من ولي الأمر مكافأة أو هدية مقابل خصم قيمتها من رصيد محفظتك:',
                style: TextStyle(fontSize: 12, color: AppTheme.subtitleColor(context)),
              ),
              const SizedBox(height: 14),
              if (_dialogError != null)
                Container(
                  padding: const EdgeInsets.all(8),
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: AppTheme.coral.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _dialogError!,
                    style: const TextStyle(
                      color: AppTheme.coral,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              TextField(
                controller: _titleController,
                decoration: InputDecoration(
                  labelText: 'عنوان المكافأة (مثال: شراء قصة، لعبة)',
                  prefixIcon: Icon(Icons.card_giftcard, color: AppTheme.titleColor(context)),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _amountController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'القيمة (جنيه مصري)',
                  prefixIcon: Icon(Icons.monetization_on_outlined, color: AppTheme.emerald),
                  suffixText: 'ج.م',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: _selectedCategory,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'فئة الطلب',
                  prefixIcon: Icon(Icons.category, color: AppTheme.titleColor(context)),
                ),
                items: _redemptionCategories
                    .map(
                      (c) => DropdownMenuItem<String>(
                        value: c['id'],
                        child: Text(
                          c['label']!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: _isSubmitting
                    ? null
                    : (val) {
                        if (val != null) setState(() => _selectedCategory = val);
                      },
              ),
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
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emerald),
            child: _isSubmitting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Text('إرسال الطلب'),
          ),
        ],
      ),
    );
  }
}

/// Mission submit dialog. Owning the controllers in a State means they are disposed only after the
/// dialog route has finished its exit transition, on every dismissal path (cancel, success, barrier, back).
class _SubmitMissionDialog extends StatefulWidget {
  final MissionModel mission;
  final VoidCallback onSubmitted;

  const _SubmitMissionDialog({required this.mission, required this.onSubmitted});

  @override
  State<_SubmitMissionDialog> createState() => _SubmitMissionDialogState();
}

class _SubmitMissionDialogState extends State<_SubmitMissionDialog> {
  final TextEditingController _proofController = TextEditingController();
  final TextEditingController _proofUrlController = TextEditingController();
  bool _isSubmitting = false;
  String? _dialogError;

  @override
  void dispose() {
    _proofController.dispose();
    _proofUrlController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final proof = _proofController.text.trim();
    // Sent as typed: the backend adds https:// to bare links and keeps non-link text as proof text
    final proofUrl = _proofUrlController.text.trim();
    if (proof.isEmpty) {
      setState(() => _dialogError = 'اكتب كلمة توضح أنك أنجزت المهمة');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _dialogError = null;
    });

    try {
      await ApiClient().post(
        ApiConfig.missionSubmit(widget.mission.id),
        data: {
          'proof_text': proof,
          if (proofUrl.isNotEmpty) 'proof_url': proofUrl,
          'note': proof,
        },
      );

      widget.onSubmitted();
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
      // No back/barrier dismissal while the request is in flight
      canPop: !_isSubmitting,
      child: AlertDialog(
        title: Text('تأكيد إنجاز "${widget.mission.title}"'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'اكتب رسالة أو إثبات لبابا وماما بأنك أنجزت المهمة:',
                style: TextStyle(fontSize: 12, color: AppTheme.subtitleColor(context)),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _proofController,
                maxLines: 2,
                maxLength: 500, // backend proof_text / note limit
                decoration: const InputDecoration(
                  labelText: 'تفاصيل الإنجاز *',
                  hintText: 'مثلاً: رتبت سريري وغرفتي تمام يا ماما! 👍',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _proofUrlController,
                maxLength: 500, // backend proof_url limit
                decoration: const InputDecoration(
                  labelText: 'رابط صورة أو إثبات (اختياري)',
                  hintText: 'https://...',
                  prefixIcon: Icon(Icons.link, size: 18),
                  counterText: '',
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
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emerald),
            child: _isSubmitting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Text('إرسال للمراجعة 🚀'),
          ),
        ],
      ),
    );
  }
}
