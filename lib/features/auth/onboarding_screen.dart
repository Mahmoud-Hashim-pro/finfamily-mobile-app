import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../config/theme.dart';
import '../../widgets/custom_button.dart';
import 'role_select_screen.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  final List<Map<String, String>> _slides = [
    {
      'emoji': '💳',
      'title': 'كارت ميزة ذكي لأولادك',
      'desc':
          'أول تجربة محاكاة كارت بنكي آمن ومفتوح للأطفال من سن 6 لـ 15 سنة لتعلم إدارة الأموال في الواقع.',
    },
    {
      'emoji': '🛡️',
      'title': 'تحكم أبوي ذكي ولحظي',
      'desc':
          'حدد مصاريف أولادك اليومية والشهرية، احظر فئات معينة، ووافق على المعاملات بضغطة زر واحدة.',
    },
    {
      'emoji': '🎮',
      'title': 'تعلم مالي تفاعلي وألعاب',
      'desc':
          'مهام منزلية يومية بمكافآت، وأهداف ادخار واضحة، و11 لعبة وتحدي مالي تفاعلي لبناء عادات مالية ذكية.',
    },
  ];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _completeOnboarding() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('onboarding_completed', true);
    } catch (_) {}

    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => const RoleSelectScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final accent = isDark ? AppTheme.emerald : AppTheme.navy;

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 24, vertical: 20),
          child: Column(
            children: [
              // Top indicator / Skip
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: List.generate(
                      _slides.length,
                      (index) => AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        margin: const EdgeInsetsDirectional.only(end: 6),
                        width: _currentPage == index ? 24 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: _currentPage == index
                              ? accent
                              : AppTheme.borderColor(context),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _completeOnboarding,
                    child: Text(
                      'تخطي',
                      style: TextStyle(
                        color: accent,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),

              // PageView
              Expanded(
                child: PageView.builder(
                  controller: _pageController,
                  onPageChanged: (index) => setState(() => _currentPage = index),
                  itemCount: _slides.length,
                  itemBuilder: (context, index) {
                    final slide = _slides[index];
                    return LayoutBuilder(
                      builder: (ctx, constraints) => SingleChildScrollView(
                        padding: const EdgeInsetsDirectional.symmetric(vertical: 16),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: constraints.maxHeight - 32 > 0
                                ? constraints.maxHeight - 32
                                : 0,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 148,
                                height: 148,
                                padding: const EdgeInsetsDirectional.all(18),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: isDark
                                        ? [
                                            AppTheme.surfaceDark,
                                            AppTheme.navyLight.withValues(alpha: 0.45),
                                          ]
                                        : [
                                            AppTheme.navy.withValues(alpha: 0.06),
                                            AppTheme.emerald.withValues(alpha: 0.12),
                                          ],
                                  ),
                                  border: Border.all(
                                    color: accent.withValues(alpha: 0.18),
                                    width: 1.5,
                                  ),
                                ),
                                child: index == 0
                                    ? ClipOval(
                                        child: Image.asset(
                                          'assets/icons/finfamily_emblem.png',
                                          fit: BoxFit.contain,
                                          errorBuilder: (_, __, ___) => Center(
                                            child: Text(
                                              slide['emoji']!,
                                              style: const TextStyle(fontSize: 64),
                                            ),
                                          ),
                                        ),
                                      )
                                    : Stack(
                                        alignment: Alignment.center,
                                        children: [
                                          Center(
                                            child: Text(
                                              slide['emoji']!,
                                              style: const TextStyle(fontSize: 62),
                                            ),
                                          ),
                                          PositionedDirectional(
                                            bottom: 0,
                                            end: 0,
                                            child: Container(
                                              width: 34,
                                              height: 34,
                                              padding: const EdgeInsetsDirectional.all(4),
                                              decoration: BoxDecoration(
                                                color: AppTheme.cardBg(context),
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: AppTheme.borderColor(context),
                                                ),
                                              ),
                                              child: Image.asset(
                                                'assets/icons/finfamily_emblem.png',
                                                fit: BoxFit.contain,
                                                errorBuilder: (_, __, ___) => const Icon(
                                                  Icons.verified_user,
                                                  size: 16,
                                                  color: AppTheme.emerald,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                              const SizedBox(height: 34),
                              Text(
                                slide['title']!,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.titleColor(context),
                                ),
                              ),
                              const SizedBox(height: 14),
                              Padding(
                                padding: const EdgeInsetsDirectional.symmetric(horizontal: 8),
                                child: Text(
                                  slide['desc']!,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: AppTheme.subtitleColor(context),
                                    height: 1.55,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),

              // Bottom Button
              CustomButton(
                text: _currentPage == _slides.length - 1 ? 'ابدأ الآن' : 'التالي',
                backgroundColor: accent,
                onPressed: () {
                  if (_currentPage < _slides.length - 1) {
                    _pageController.nextPage(
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeInOut,
                    );
                  } else {
                    _completeOnboarding();
                  }
                },
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }
}
