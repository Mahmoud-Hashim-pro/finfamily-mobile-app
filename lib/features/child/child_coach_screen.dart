import 'package:flutter/material.dart';
import '../../config/api_config.dart';
import '../../config/theme.dart';
import '../../core/api_client.dart';
import '../../core/error_handler.dart';

/// Backend ChatMessage limits (services/ai_coach.py): message ≤ 1000 chars, each history item ≤ 1000 chars,
/// total history text ≤ 4000 chars, and the model only reads the last 10 history messages.
const int kCoachMaxMessageChars = 1000;
const int kCoachMaxHistoryItems = 10;
const int kCoachMaxHistoryTotalChars = 4000;

/// Builds the `history` payload for the AI coach from the chat bubbles (oldest → newest).
/// Client-only bubbles (the static greeting, notices, fallbacks, and error bubbles, marked with 'local': 'true')
/// are never sent. Lengths are counted in code points (runes), the same way the backend's Python validator counts them.
@visibleForTesting
List<Map<String, String>> buildCoachHistory(List<Map<String, String>> messages) {
  final turns = <Map<String, String>>[];
  for (final m in messages) {
    if (m['local'] == 'true') continue;
    var text = (m['text'] ?? '').trim();
    if (text.isEmpty) continue;
    if (text.runes.length > kCoachMaxMessageChars) {
      text = String.fromCharCodes(text.runes.take(kCoachMaxMessageChars));
    }
    // 'bot' → 'assistant' so the backend maps the turn to the assistant role
    turns.add({'role': m['role'] == 'user' ? 'user' : 'assistant', 'content': text});
  }
  final recent = turns.length > kCoachMaxHistoryItems
      ? turns.sublist(turns.length - kCoachMaxHistoryItems)
      : turns;
  var total = recent.fold<int>(0, (s, m) => s + m['content']!.runes.length);
  while (total > kCoachMaxHistoryTotalChars && recent.isNotEmpty) {
    total -= recent.removeAt(0)['content']!.runes.length;
  }
  return recent;
}

class ChildCoachScreen extends StatefulWidget {
  const ChildCoachScreen({super.key});

  @override
  State<ChildCoachScreen> createState() => _ChildCoachScreenState();
}

class _ChildCoachScreenState extends State<ChildCoachScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scroll = ScrollController();
  bool _isTyping = false;

  static const Map<String, String> _welcomeMessage = {
    'role': 'bot',
    'text':
        'أهلاً يا بطل! أنا صديقك الذكي "فطين" 🤖💰.. اسألني أي حاجة عن الفلوس، إزاي تحوش أسرع، أو إزاي تكسب كوينز في الألعاب!',
    'local': 'true', // static greeting: not part of the conversation history sent to the coach
    'status': 'success',
  };

  final List<Map<String, String>> _messages = [
    Map<String, String>.from(_welcomeMessage),
  ];

  final List<String> _quickQuestions = [
    'إزاي أحوش لشراء عجلة أسرع؟ 🚲',
    'إيه الفرق بين الحاجة والرغبة؟ 🤔',
    'يعني إيه كارت ميزة؟ 💳',
  ];

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent + 80,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _confirmClearChat() async {
    if (_isTyping || _messages.length <= 1) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'بدء محادثة جديدة ✨',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: Text(
          'هل تريد مسح الرسائل الحالية والبدء من جديد مع فطين؟',
          style: TextStyle(fontSize: 13, color: AppTheme.subtitleColor(context)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.emerald),
            child: const Text('مسح المحادثة'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _messages
        ..clear()
        ..add(Map<String, String>.from(_welcomeMessage));
    });
  }

  void _retry(Map<String, String> errorMsg) {
    if (!mounted) return;
    if (_isTyping) return;
    final q = errorMsg['failed_question'] ?? '';
    if (q.isEmpty) return;
    setState(() {
      _messages.remove(errorMsg);
    });
    _ask(q, isRetry: true);
  }

  Future<void> _ask(String question, {bool fromInput = false, bool isRetry = false}) async {
    final q = question.trim();
    if (q.isEmpty) return;
    if (!mounted) return;
    // One request at a time: keeps replies in order and the typed draft untouched
    if (_isTyping) return;
    if (q.runes.length > kCoachMaxMessageChars) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('سؤالك طويل جداً يا بطل! الحد الأقصى 1000 حرف ✂️')),
      );
      return;
    }

    final int existingUserIndex = isRetry
        ? _messages.lastIndexWhere((m) => m['role'] == 'user' && m['text'] == q)
        : -1;
    final bool hasUserBubble = existingUserIndex != -1;

    // Previous turns only (the current question is sent as `message`)
    final historyMessages = hasUserBubble
        ? (List<Map<String, String>>.from(_messages)..removeAt(existingUserIndex))
        : _messages;
    final history = buildCoachHistory(historyMessages);

    setState(() {
      if (!hasUserBubble) {
        _messages.add({'role': 'user', 'text': q});
      }
      _isTyping = true;
    });
    if (fromInput) _controller.clear();
    _scrollToBottom();

    try {
      final res = await ApiClient().post(
        ApiConfig.aiCoach,
        data: {
          'message': q,
          if (history.isNotEmpty) 'history': history,
        },
      );
      if (!mounted) return;

      final data = res.data is Map ? res.data as Map : const {};
      final status = data['status']?.toString() ?? 'success';
      final defaultReply = status == 'spend_ceiling_exceeded'
          ? 'تم الوصول إلى الحد الأقصى لميزانية المساعد الذكي الشهرية. يرجى مراجعة ولي الأمر أو مسؤول العائلة.'
          : (status == 'provider_not_configured'
              ? 'خدمة المساعد الذكي غير مفعّلة حالياً على الخادم. يرجى المحاولة لاحقاً!'
              : (status == 'error'
                  ? 'حدث خطأ أثناء معالجة الطلب، يرجى المحاولة مرة أخرى.'
                  : 'أنا هنا لمساعدتك دائماً يا بطل! 🌟'));
      final reply = data['reply']?.toString() ??
          data['response']?.toString() ??
          defaultReply;
      final requestId = data['request_id']?.toString();

      setState(() {
        if (status == 'emergency_disabled' ||
            status == 'quota_exceeded' ||
            status == 'spend_ceiling_exceeded' ||
            status == 'provider_not_configured') {
          _messages.add({
            'role': 'bot',
            'text': reply,
            'status': status,
            'local': 'true', // informative notice: never sent back in history
            if (requestId != null) 'request_id': requestId,
          });
        } else if (status == 'rate_limited' || status == 'timeout' || status == 'error') {
          _messages.add({
            'role': 'bot',
            'text': reply,
            'status': status,
            'local': 'true', // error bubble: never sent back in history
            'failed_question': q,
            if (requestId != null) 'request_id': requestId,
          });
        } else if (status == 'refusal') {
          _messages.add({
            'role': 'bot',
            'text': reply,
            'status': 'refusal',
            if (requestId != null) 'request_id': requestId,
          });
        } else if (status == 'fallback') {
          _messages.add({
            'role': 'bot',
            'text': reply,
            'status': 'fallback',
            'local': 'true', // canned fallback: never pollute multi-turn history
            if (requestId != null) 'request_id': requestId,
          });
        } else {
          // 'success' or default
          _messages.add({
            'role': 'bot',
            'text': reply,
            'status': 'success',
            if (requestId != null) 'request_id': requestId,
          });
        }
        _isTyping = false;
      });
    } catch (e) {
      final errMsg = ApiErrorHandler.getErrorMessage(e);
      if (!mounted) return;
      setState(() {
        _messages.add({
          'role': 'bot',
          'text': 'عذراً يا بطل! تعذر الاتصال بـ فطين: $errMsg 🤖',
          'status': 'error',
          'local': 'true', // error bubble: never sent back to the model as history
          'failed_question': q,
        });
        _isTyping = false;
      });
    }

    _scrollToBottom();
  }

  Widget _buildBubble(Map<String, String> msg) {
    final isUser = msg['role'] == 'user';
    final status = msg['status'] ?? 'success';
    final text = msg['text'] ?? '';
    final isDark = AppTheme.isDark(context);
    final hasRetry = (status == 'rate_limited' || status == 'timeout' || status == 'error') &&
        msg['failed_question'] != null &&
        msg['failed_question']!.isNotEmpty;

    if (isUser) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.78,
          ),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppTheme.navy,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(20),
              topRight: Radius.circular(20),
              bottomLeft: Radius.zero,
              bottomRight: Radius.circular(20),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Text(
            text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              height: 1.45,
            ),
          ),
        ),
      );
    }

    // Bot messages: informative notice bubble for emergency_disabled, quota_exceeded,
    // spend_ceiling_exceeded, or provider_not_configured
    if (status == 'emergency_disabled' ||
        status == 'quota_exceeded' ||
        status == 'spend_ceiling_exceeded' ||
        status == 'provider_not_configured') {
      final IconData noticeIcon;
      final String noticeTitle;
      if (status == 'spend_ceiling_exceeded') {
        noticeIcon = Icons.savings_outlined;
        noticeTitle = 'تنبيه: سقف الميزانية الشهري 💰';
      } else if (status == 'quota_exceeded') {
        noticeIcon = Icons.hourglass_top_rounded;
        noticeTitle = 'تنبيه: استهلاك الرصيد ⏳';
      } else {
        noticeIcon = Icons.info_outline;
        noticeTitle = 'تنويه هام 📢';
      }

      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.82,
          ),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFFFFFBEB), // Soft warm amber
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(20),
              topRight: Radius.circular(20),
              bottomLeft: Radius.circular(20),
              bottomRight: Radius.zero,
            ),
            border: Border.all(color: const Color(0xFFFDE68A)),
            boxShadow: [
              BoxShadow(
                color: Colors.amber.withValues(alpha: 0.08),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    noticeIcon,
                    color: const Color(0xFFD97706),
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      noticeTitle,
                      style: const TextStyle(
                        color: Color(0xFFB45309),
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                text,
                style: const TextStyle(
                  color: Color(0xFF78350F),
                  fontSize: 14,
                  height: 1.45,
                ),
              ),
              if (msg['request_id'] != null) ...[
                const SizedBox(height: 6),
                Text(
                  'معرّف الطلب: ${msg['request_id']}',
                  style: const TextStyle(fontSize: 10, color: AppTheme.textMuted),
                ),
              ],
            ],
          ),
        ),
      );
    }

    // Bot messages: error bubble with retry action button for rate_limited, timeout, or network error
    if (status == 'rate_limited' || status == 'timeout' || status == 'error') {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.82,
          ),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFFFEF2F2), // Soft rose/red
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(20),
              topRight: Radius.circular(20),
              bottomLeft: Radius.circular(20),
              bottomRight: Radius.zero,
            ),
            border: Border.all(color: const Color(0xFFFECACA)),
            boxShadow: [
              BoxShadow(
                color: Colors.red.withValues(alpha: 0.06),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.error_outline,
                    color: Color(0xFFDC2626),
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      status == 'rate_limited'
                          ? 'مهلاً يا بطل! تم تجاوز حد الطلبات ⏳'
                          : (status == 'timeout' ? 'انتهت مهلة الانتظار ⏱️' : 'تعذر الاتصال ⚠️'),
                      style: const TextStyle(
                        color: Color(0xFFB91C1C),
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                text,
                style: const TextStyle(
                  color: Color(0xFF7F1D1D),
                  fontSize: 14,
                  height: 1.45,
                ),
              ),
              if (msg['request_id'] != null) ...[
                const SizedBox(height: 6),
                Text(
                  'معرّف الطلب: ${msg['request_id']}',
                  style: const TextStyle(fontSize: 10, color: AppTheme.textMuted),
                ),
              ],
              if (hasRetry) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: ElevatedButton.icon(
                    onPressed: _isTyping
                        ? null
                        : () {
                            if (!mounted) return;
                            _retry(msg);
                          },
                    icon: const Icon(Icons.refresh, size: 16),
                    label: const Text(
                      'إعادة المحاولة',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFFB91C1C),
                      elevation: 0,
                      side: const BorderSide(color: Color(0xFFFCA5A5)),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    // Bot messages: gentle safety redirect message for refusal
    if (status == 'refusal') {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.78,
          ),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFFF0FDF4), // Gentle soft emerald
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(20),
              topRight: Radius.circular(20),
              bottomLeft: Radius.circular(20),
              bottomRight: Radius.zero,
            ),
            border: Border.all(color: const Color(0xFFBBF7D0)),
            boxShadow: [
              BoxShadow(
                color: Colors.green.withValues(alpha: 0.04),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.shield_outlined,
                    color: AppTheme.emerald,
                    size: 18,
                  ),
                  SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'توجيه أمان ذكي 🛡️',
                      style: TextStyle(
                        color: AppTheme.emeraldDark,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                text,
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 14,
                  height: 1.45,
                ),
              ),
              if (msg['request_id'] != null) ...[
                const SizedBox(height: 6),
                Text(
                  'معرّف الطلب: ${msg['request_id']}',
                  style: const TextStyle(fontSize: 10, color: AppTheme.textMuted),
                ),
              ],
            ],
          ),
        ),
      );
    }

    // Standard bot message ('success' or calm local 'fallback' without error styling)
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.78,
        ),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppTheme.cardBg(context),
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(20),
            topRight: Radius.circular(20),
            bottomLeft: Radius.circular(20),
            bottomRight: Radius.zero,
          ),
          border: status == 'fallback'
              ? Border.all(color: AppTheme.borderColor(context))
              : null,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.14 : 0.04),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              text,
              style: TextStyle(
                color: isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimary,
                fontSize: 14,
                height: 1.45,
              ),
            ),
            if (msg['request_id'] != null) ...[
              const SizedBox(height: 6),
              Text(
                'معرّف الطلب: ${msg['request_id']}',
                style: const TextStyle(fontSize: 10, color: AppTheme.textMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      appBar: AppBar(
        title: const Text('صديقي المالي الذكي (فطين) 🤖'),
        actions: [
          IconButton(
            onPressed: (_isTyping || _messages.length <= 1) ? null : _confirmClearChat,
            icon: const Icon(Icons.delete_sweep_outlined),
            tooltip: 'بدء محادثة جديدة',
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Quick Questions
            Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _quickQuestions.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  return ActionChip(
                    label: Text(
                      _quickQuestions[index],
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.titleColor(context),
                      ),
                    ),
                    backgroundColor: AppTheme.cardBg(context),
                    side: const BorderSide(color: AppTheme.emerald),
                    onPressed: _isTyping
                        ? null
                        : () {
                            if (!mounted) return;
                            _ask(_quickQuestions[index]);
                          },
                  );
                },
              ),
            ),
            Divider(height: 1, color: AppTheme.borderColor(context)),

            // Messages
            Expanded(
              child: ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.all(16),
                itemCount: _messages.length,
                itemBuilder: (context, index) {
                  return _buildBubble(_messages[index]);
                },
              ),
            ),

            if (_isTyping)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                child: Row(
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.emerald),
                    ),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'فطين يفكر في الإجابة... 🤖',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                      ),
                    ),
                  ],
                ),
              ),

            // Input
            Container(
              padding: const EdgeInsets.all(12),
              color: AppTheme.cardBg(context),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      maxLength: kCoachMaxMessageChars,
                      decoration: InputDecoration(
                        counterText: '',
                        hintText: 'اسأل فطين أي سؤال...',
                        hintStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 13),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide(color: AppTheme.borderColor(context)),
                        ),
                      ),
                      onSubmitted: (v) {
                        if (!mounted) return;
                        _ask(v, fromInput: true);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: AppTheme.emerald,
                    child: IconButton(
                      icon: const Icon(Icons.send, color: Colors.white, size: 20),
                      onPressed: _isTyping
                          ? null
                          : () {
                              if (!mounted) return;
                              _ask(_controller.text, fromInput: true);
                            },
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
