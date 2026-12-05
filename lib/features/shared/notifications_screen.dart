import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/theme.dart';
import '../../core/app_preferences.dart';
import '../../core/date_utils.dart';
import '../../core/notification_service.dart';

/// Shared In-App Notification Center for both Parents and Children.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        Provider.of<NotificationService>(context, listen: false)
            .refresh(emitLocalAlerts: false);
      }
    });
  }

  Color _severityColor(String severity) {
    switch (severity) {
      case 'alert':
        return AppTheme.coral;
      case 'warn':
        return Colors.amber.shade800;
      case 'good':
        return AppTheme.emerald;
      default:
        return AppTheme.blue;
    }
  }

  IconData _typeIcon(String type, String severity) {
    switch (type) {
      case 'approval':
        return Icons.pending_actions_rounded;
      case 'allowance':
        return Icons.account_balance_wallet_rounded;
      case 'chore':
        return Icons.task_alt_rounded;
      case 'goal':
        return Icons.savings_rounded;
      case 'badge':
        return Icons.emoji_events_rounded;
      case 'security':
      case 'alert':
        return Icons.shield_outlined;
      default:
        return severity == 'good'
            ? Icons.check_circle_outline_rounded
            : Icons.notifications_active_outlined;
    }
  }

  String _formatDate(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    final dt = parseServerDateTime(raw);
    if (dt == null) return '';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final service = Provider.of<NotificationService>(context);
    final prefs = Provider.of<AppPreferencesProvider>(context);
    final isDark = AppTheme.isDark(context);

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      appBar: AppBar(
        title: const Text('مركز الإشعارات 🔔'),
        actions: [
          if (service.unreadCount > 0)
            TextButton(
              onPressed: () => service.markAllRead(),
              child: const Text(
                'قراءة الكل',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => service.refresh(emitLocalAlerts: false),
          color: AppTheme.emerald,
          child: Column(
            children: [
              // Quick OS Notifications Toggle Bar
              Container(
                margin: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: AppTheme.cardBg(context),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppTheme.borderColor(context)),
                ),
                child: Row(
                  children: [
                    Icon(
                      prefs.notificationsEnabled
                          ? Icons.notifications_active
                          : Icons.notifications_off_outlined,
                      color: prefs.notificationsEnabled
                          ? AppTheme.emerald
                          : AppTheme.textMuted,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'إشعارات الجهاز الفورية',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: AppTheme.titleColor(context),
                            ),
                          ),
                          Text(
                            'تنبيهات الموافقات والمهام والمصروف والأمان',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppTheme.subtitleColor(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: prefs.notificationsEnabled,
                      activeColor: AppTheme.emerald,
                      onChanged: (val) => prefs.setNotificationsEnabled(val),
                    ),
                  ],
                ),
              ),

              if (service.errorMessage != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.coral.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline, color: AppTheme.coral, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            service.errorMessage!,
                            style: const TextStyle(color: AppTheme.coral, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              Expanded(
                child: service.isLoading && service.items.isEmpty
                    ? const Center(child: CircularProgressIndicator(color: AppTheme.emerald))
                    : service.items.isEmpty
                        ? LayoutBuilder(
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
                                        Icon(
                                          Icons.notifications_none_rounded,
                                          size: 56,
                                          color: AppTheme.textMuted.withValues(alpha: 0.6),
                                        ),
                                        const SizedBox(height: 12),
                                        Text(
                                          'لا توجد إشعارات جديدة حالياً',
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.bold,
                                            color: AppTheme.titleColor(context),
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          'ستظهر هنا تنبيهات المصروف والمهام والموافقات فور حدوثها.',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: AppTheme.subtitleColor(context),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          )
                        : ListView.separated(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                            itemCount: service.items.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 10),
                            itemBuilder: (context, index) {
                              final item = service.items[index];
                              final unread = !service.isRead(item.id);
                              final color = _severityColor(item.severity);
                              final timeStr = _formatDate(item.createdAt);

                              return InkWell(
                                borderRadius: BorderRadius.circular(18),
                                onTap: () => service.markRead(item.id),
                                child: Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: unread
                                        ? (isDark
                                            ? color.withValues(alpha: 0.14)
                                            : color.withValues(alpha: 0.05))
                                        : AppTheme.cardBg(context),
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: unread
                                          ? color.withValues(alpha: 0.45)
                                          : AppTheme.borderColor(context),
                                      width: unread ? 1.5 : 1,
                                    ),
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
                                          _typeIcon(item.type, item.severity),
                                          color: color,
                                          size: 22,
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
                                                    item.title,
                                                    style: TextStyle(
                                                      fontWeight: unread
                                                          ? FontWeight.w800
                                                          : FontWeight.w600,
                                                      fontSize: 13.5,
                                                      color: AppTheme.titleColor(context),
                                                    ),
                                                  ),
                                                ),
                                                if (unread)
                                                  Container(
                                                    width: 8,
                                                    height: 8,
                                                    decoration: BoxDecoration(
                                                      color: color,
                                                      shape: BoxShape.circle,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                            if (item.body.isNotEmpty) ...[
                                              const SizedBox(height: 4),
                                              Text(
                                                item.body,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: AppTheme.subtitleColor(context),
                                                  height: 1.4,
                                                ),
                                              ),
                                            ],
                                            if (timeStr.isNotEmpty) ...[
                                              const SizedBox(height: 6),
                                              Text(
                                                timeStr,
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
                              );
                            },
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
