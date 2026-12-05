import 'dart:math';
import 'package:flutter/material.dart';
import '../config/theme.dart';
import '../models/card_model.dart';

class MeezaCardWidget extends StatefulWidget {
  final CardModel card;
  final VoidCallback? onFreezeToggle;
  final bool showControls;
  final String cardTheme;

  const MeezaCardWidget({
    super.key,
    required this.card,
    this.onFreezeToggle,
    this.showControls = false,
    this.cardTheme = 'blue',
  });

  /// Returns the gradient palette for each backend card theme (`blue`, `purple`, `green`, `gold`, `pink`, `dark`).
  static List<Color> gradientForTheme(String theme) {
    switch (theme.trim().toLowerCase()) {
      case 'purple':
        return const [Color(0xFF4C1D95), Color(0xFF7C3AED), Color(0xFFC026D3)];
      case 'green':
        return const [Color(0xFF064E3B), Color(0xFF059669), Color(0xFF10B981)];
      case 'gold':
        return const [Color(0xFF78350F), Color(0xFFD97706), Color(0xFFF59E0B)];
      case 'pink':
        return const [Color(0xFF831843), Color(0xFFDB2777), Color(0xFFF472B6)];
      case 'dark':
        return const [Color(0xFF0F172A), Color(0xFF1E293B), Color(0xFF334155)];
      case 'blue':
      default:
        return const [Color(0xFF0F2D52), Color(0xFF1E40AF), Color(0xFF0D9488)];
    }
  }

  @override
  State<MeezaCardWidget> createState() => _MeezaCardWidgetState();
}

class _MeezaCardWidgetState extends State<MeezaCardWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;
  bool _isBackVisible = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _animation = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  void _flipCard() {
    if (_controller.isAnimating) return;
    if (_isBackVisible) {
      _controller.reverse();
    } else {
      _controller.forward();
    }
    setState(() {
      _isBackVisible = !_isBackVisible;
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        GestureDetector(
          onTap: _flipCard,
          child: AnimatedBuilder(
            animation: _animation,
            builder: (context, child) {
              final angle = _animation.value * pi;
              final isUnder = angle > (pi / 2);

              return Transform(
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.001) // perspective
                  ..rotateY(angle),
                alignment: Alignment.center,
                child: isUnder
                    ? Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.identity()..rotateY(pi),
                        child: _buildCardBack(),
                      )
                    : _buildCardFront(),
              );
            },
          ),
        ),
        if (widget.showControls) ...[
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              TextButton.icon(
                onPressed: _flipCard,
                icon: const Icon(Icons.flip, size: 18),
                label: Text(
                  _isBackVisible ? 'عرض واجهة الكارت' : 'قلب الكارت (الخلف)',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              if (widget.card.isDeactivated)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.black26,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.block, size: 18, color: Colors.white70),
                      SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'الكارت ملغي نهائياً',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Colors.white70),
                        ),
                      ),
                    ],
                  ),
                )
              else
                ElevatedButton.icon(
                  onPressed: widget.onFreezeToggle,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: widget.card.isFrozen
                        ? AppTheme.emerald
                        : AppTheme.coral,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  ),
                  icon: Icon(
                    widget.card.isFrozen ? Icons.lock_open : Icons.lock,
                    size: 18,
                  ),
                  label: Text(
                    widget.card.isFrozen ? 'إلغاء التجميد' : 'تجميد الكارت',
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildCardFront() {
    // A deactivated card must never look usable, whatever the value of showControls
    final isDeactivated = widget.card.isDeactivated;
    final isInactive = widget.card.isFrozen || isDeactivated;
    final themeGradient = MeezaCardWidget.gradientForTheme(widget.cardTheme);

    return Container(
      width: double.infinity,
      height: 215,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isInactive
              ? const [Color(0xFF475569), Color(0xFF1E293B)]
              : themeGradient,
        ),
        boxShadow: [
          BoxShadow(
            color: (isInactive ? Colors.black : themeGradient.first)
                .withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Stack(
        children: [
          // Background subtle pattern
          Positioned(
            right: -30,
            bottom: -30,
            child: Icon(
              Icons.credit_card,
              size: 160,
              color: Colors.white.withValues(alpha: 0.05),
            ),
          ),

          // Content
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Top Row: Meeza logo & Status
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppTheme.gold,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'meeza',
                          style: TextStyle(
                            color: AppTheme.navyDark,
                            fontWeight: FontWeight.w900,
                            fontSize: 14,
                            letterSpacing: 1,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'ميزة',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  if (isDeactivated)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppTheme.coral,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.block, size: 12, color: Colors.white),
                          SizedBox(width: 4),
                          Text(
                            'ملغي',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (widget.card.isFrozen)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade700,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.lock, size: 12, color: Colors.white),
                          SizedBox(width: 4),
                          Text(
                            'مجمد',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    const Icon(Icons.contactless, color: Colors.white70, size: 26),
                ],
              ),

              // Chip
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 32,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2C974),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFC7A747)),
                    ),
                    child: Center(
                      child: Container(
                        width: 28,
                        height: 20,
                        decoration: BoxDecoration(
                          border: Border.all(
                              color: const Color(0xFF9E7E2C), width: 1),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
                ],
              ),

              // Card Number (LTR so digit groups never reverse in Arabic RTL)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      widget.card.cardNumber.isNotEmpty
                          ? widget.card.cardNumber
                          : '•••• •••• •••• ••••',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        letterSpacing: 2.2,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),

              // Cardholder & Expiry
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'حامل الكارت',
                          style: TextStyle(color: Colors.white54, fontSize: 10),
                        ),
                        Text(
                          widget.card.cardholderName.isNotEmpty
                              ? widget.card.cardholderName
                              : 'FinFamily Member',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text(
                        'صالح حتى',
                        style: TextStyle(color: Colors.white54, fontSize: 10),
                      ),
                      Text(
                        (widget.card.expiryDate != null &&
                                widget.card.expiryDate!.isNotEmpty)
                            ? widget.card.expiryDate!
                            : '--/--',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCardBack() {
    return Container(
      width: double.infinity,
      height: 215,
      padding: const EdgeInsets.symmetric(vertical: 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Magnetic Strip
          Container(
            width: double.infinity,
            height: 40,
            color: Colors.black87,
          ),
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Signature / CVV bar (LTR strip for realistic card layout)
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(
                    children: [
                      Expanded(
                        flex: 4,
                        child: Container(
                          height: 34,
                          color: Colors.white70,
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: const Text(
                            'AUTHORIZED SIGNATURE',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 8, color: Colors.black54),
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 1,
                        child: Container(
                          height: 34,
                          color: Colors.white,
                          alignment: Alignment.center,
                          child: const Text(
                            '•••',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: Colors.black,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.amber.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      'كارت محاكاة رقمي (Simulated Virtual Card)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.amber,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'كارت محاكاة تعليمي مخصص للتدريب المالي للأطفال ولا يُستخدم في المعاملات البنكية الحقيقية.',
                  textAlign: TextAlign.start,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white54,
                    fontSize: 9,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
