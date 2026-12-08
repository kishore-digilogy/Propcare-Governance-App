import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/constants/app_assets.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/storage/hive_storage.dart';
import '../../../../core/theme/app_theme.dart';

enum _StoryMotion {
  /// Illustration jumps from top into the middle.
  jumpFromTop,

  /// Illustration rides in from the right (bike-style).
  bikeFromRight,
}

class _StatItem {
  final String value;
  final String label;

  const _StatItem({required this.value, required this.label});
}

/// Data model for each onboarding story page.
class _StoryData {
  final String imagePath;
  final String title;
  final String subtitle;
  final Color accentColor;
  final _StoryMotion motion;
  final bool isLogo;
  final List<_StatItem> stats;

  const _StoryData({
    required this.imagePath,
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.motion,
    this.isLogo = false,
    this.stats = const [],
  });
}

final List<_StoryData> _stories = [
  const _StoryData(
    imagePath: AppAssets.onboarding1,
    title: 'About PropCare',
    subtitle:
        'Casa Grande PropCare is one of the fastest growing integrated facility management (IFM) companies, offering comprehensive facility management services across industries. Our commitment to excellence is reflected in our extensive and satisfied clientele.',
    accentColor: Color(0xFFFDB700), // PropCare logo yellow
    motion: _StoryMotion.jumpFromTop,
    isLogo: true,
  ),
  const _StoryData(
    imagePath: AppAssets.onboarding2,
    title: 'Our Vision',
    subtitle:
        'We will provide our customers with the best facility management experience end to end — consistent quality service through a highly trained workforce & leading processes that enable customers to "DO WHAT THEY DO BEST".',
    accentColor: Color(0xFFE67E51),
    motion: _StoryMotion.bikeFromRight,
    stats: [
      _StatItem(value: '390', label: 'Happy Clients'),
      _StatItem(value: '466', label: 'Sites Pan India'),
      _StatItem(value: '19K', label: 'Employees'),
      _StatItem(value: '130M', label: 'Spaces'),
    ],
  ),
  const _StoryData(
    imagePath: AppAssets.onboarding3,
    title: 'Our Mission',
    subtitle:
        'To be a 1000 Cr turnover company by 2029. Creating a committed workforce through a culture that helps people evolve & grow. Benchmarking and evolving best processes for higher customer satisfaction.',
    accentColor: Color(0xFF1A73E8),
    motion: _StoryMotion.bikeFromRight,
  ),
];

/// Shared layout for the circular illustration.
({double diameter, double top}) _illustrationGeometry(
  MediaQueryData mediaQuery, {
  required bool hasStats,
}) {
  final topPadding = mediaQuery.padding.top;
  final bottomPadding = mediaQuery.padding.bottom;
  final isTablet =
      mediaQuery.size.shortestSide >= 600 || mediaQuery.size.width >= 768;

  final topClearance = topPadding + (isTablet ? 90.0 : 68.0);
  final bottomClearance =
      (isTablet ? 360.0 : (hasStats ? 340.0 : 300.0)) + bottomPadding;

  final availableMiddle = math.max(
    180.0,
    mediaQuery.size.height - topClearance - bottomClearance,
  );

  final double maxDiameter = isTablet ? 400.0 : mediaQuery.size.width * 0.72;
  final double capDiameter = isTablet ? 360.0 : 290.0;
  final double diameter = isTablet
      ? math.min(availableMiddle * 0.65, 360.0).clamp(240.0, 360.0)
      : (availableMiddle * 0.85)
          .clamp(160.0, math.min(maxDiameter, capDiameter));

  final double top = topClearance + (availableMiddle - diameter) / 2;
  return (diameter: diameter, top: top);
}

/// Animated 3-page onboarding / story screen with white background.
class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key});

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage>
    with TickerProviderStateMixin {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  late final AnimationController _progressController;

  @override
  void initState() {
    super.initState();
    _progressController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    )..forward();
  }

  @override
  void dispose() {
    _pageController.dispose();
    _progressController.dispose();
    super.dispose();
  }

  void _onPageChanged(int index) {
    setState(() => _currentPage = index);
    _progressController.forward(from: 0);
  }

  Future<void> _finish() async {
    await HiveStorage.markOnboardingSeen();
    if (mounted) context.go(AppRoutes.login);
  }

  void _next() {
    if (_currentPage < _stories.length - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeInOutCubic,
      );
    } else {
      _finish();
    }
  }

  @override
  Widget build(BuildContext context) {
    final story = _stories[_currentPage];
    final size = MediaQuery.of(context).size;
    final isLast = _currentPage == _stories.length - 1;

    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          PageView.builder(
            controller: _pageController,
            onPageChanged: _onPageChanged,
            itemCount: _stories.length,
            itemBuilder: (context, index) => _StoryPageContent(
              story: _stories[index],
              size: size,
              pageIndex: index,
            ),
          ),

          // ── Top bar: skip + progress ──────────────────────────────────
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: List.generate(
                              _stories.length,
                              (i) => Expanded(
                                child: Container(
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 3,
                                  ),
                                  height: 3.5,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(2),
                                    color: i < _currentPage
                                        ? story.accentColor
                                        : const Color(0xFFE2E8F0),
                                  ),
                                  child: i == _currentPage
                                      ? AnimatedBuilder(
                                          animation: _progressController,
                                          builder: (_, __) =>
                                              FractionallySizedBox(
                                            alignment: Alignment.centerLeft,
                                            widthFactor:
                                                _progressController.value,
                                            child: Container(
                                              decoration: BoxDecoration(
                                                borderRadius:
                                                    BorderRadius.circular(2),
                                                color: story.accentColor,
                                              ),
                                            ),
                                          ),
                                        )
                                      : null,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        GestureDetector(
                          onTap: _finish,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Text(
                              'Skip',
                              style: GoogleFonts.outfit(
                                color: AppColors.secondary,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),

          // ── Bottom content card ───────────────────────────────────────
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: _BottomCard(
              story: story,
              currentPage: _currentPage,
              totalPages: _stories.length,
              isLast: isLast,
              onNext: _next,
              onDotTap: (i) => _pageController.animateToPage(
                i,
                duration: const Duration(milliseconds: 400),
                curve: Curves.easeInOut,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Full-screen illustration page with white background
// ─────────────────────────────────────────────────────────────────────────────

class _StoryPageContent extends StatelessWidget {
  final _StoryData story;
  final Size size;
  final int pageIndex;

  const _StoryPageContent({
    required this.story,
    required this.size,
    required this.pageIndex,
  });

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final geo = _illustrationGeometry(
      mediaQuery,
      hasStats: story.stats.isNotEmpty,
    );
    final diameter = geo.diameter;
    final illustrationTop = geo.top;

    Widget illustration = Container(
      width: diameter,
      height: diameter,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: story.isLogo ? Colors.white : null,
        boxShadow: [
          BoxShadow(
            color: story.accentColor.withValues(alpha: 0.2),
            blurRadius: 36,
            spreadRadius: 4,
            offset: const Offset(0, 8),
          ),
        ],
        border: story.isLogo
            ? Border.all(color: const Color(0xFFE2E8F0), width: 1.5)
            : null,
      ),
      child: ClipOval(
        child: Padding(
          padding: EdgeInsets.all(story.isLogo ? diameter * 0.12 : 0),
          child: Image.asset(
            story.imagePath,
            fit: story.isLogo ? BoxFit.contain : BoxFit.cover,
          ),
        ),
      ),
    );

    // Motion: jump from top vs bike from right
    final animatedIllustration = switch (story.motion) {
      _StoryMotion.jumpFromTop => illustration
          .animate(key: ValueKey('illu_$pageIndex'))
          .fadeIn(duration: 420.ms)
          .slideY(
            begin: -0.85,
            end: 0,
            duration: 780.ms,
            curve: Curves.easeOutBack,
          )
          .scale(
            begin: const Offset(0.72, 0.72),
            end: const Offset(1, 1),
            duration: 780.ms,
            curve: Curves.easeOutBack,
          ),
      _StoryMotion.bikeFromRight => illustration
          .animate(key: ValueKey('illu_$pageIndex'))
          .fadeIn(duration: 280.ms)
          .slideX(
            begin: 1.15,
            end: 0,
            duration: 820.ms,
            curve: Curves.easeOutCubic,
          )
          .then(delay: 40.ms)
          .shake(
            hz: 2.2,
            offset: const Offset(6, 0),
            duration: 320.ms,
            curve: Curves.easeOut,
          ),
    };

    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Colors.white),

        Positioned(
          top: illustrationTop - 12,
          left: 0,
          right: 0,
          child: Center(
            child: Container(
              width: diameter + 24,
              height: diameter + 24,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFFF8FAFC),
              ),
            ),
          )
              .animate(key: ValueKey('halo_$pageIndex'))
              .fadeIn(duration: 500.ms)
              .scale(
                begin: const Offset(0.6, 0.6),
                duration: 700.ms,
                curve: Curves.easeOut,
              ),
        ),

        Positioned(
          top: illustrationTop,
          left: 0,
          right: 0,
          child: Center(child: animatedIllustration),
        ),

        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          height: size.height * 0.45,
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.white.withValues(alpha: 0.0),
                  Colors.white.withValues(alpha: 0.85),
                  Colors.white,
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Bottom content card with title, subtitle, stats, dots, CTA
// ─────────────────────────────────────────────────────────────────────────────

class _BottomCard extends StatelessWidget {
  final _StoryData story;
  final int currentPage;
  final int totalPages;
  final bool isLast;
  final VoidCallback onNext;
  final void Function(int) onDotTap;

  const _BottomCard({
    required this.story,
    required this.currentPage,
    required this.totalPages,
    required this.isLast,
    required this.onNext,
    required this.onDotTap,
  });

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final isTablet =
        mediaQuery.size.shortestSide >= 600 || mediaQuery.size.width >= 768;
    final fromRight = story.motion == _StoryMotion.bikeFromRight;

    return SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: isTablet ? 620 : 580),
          child: Container(
            padding: EdgeInsets.fromLTRB(
              isTablet ? 40 : 28,
              isTablet ? 20 : 14,
              isTablet ? 40 : 28,
              isTablet ? 40 : 24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: List.generate(
                    totalPages,
                    (i) => GestureDetector(
                      onTap: () => onDotTap(i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        margin: const EdgeInsets.only(right: 6),
                        width: i == currentPage ? 24 : 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: i == currentPage
                              ? story.accentColor
                              : const Color(0xFFCBD5E1),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 16),

                Text(
                  story.title,
                  style: GoogleFonts.outfit(
                    color: AppColors.secondary,
                    fontSize: isTablet ? 32 : 28,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                  ),
                )
                    .animate(key: ValueKey('title_$currentPage'))
                    .fadeIn(duration: 400.ms)
                    .then()
                    .custom(
                      duration: 480.ms,
                      curve: Curves.easeOutBack,
                      builder: (context, value, child) {
                        final dx = fromRight ? (1 - value) * 48 : 0.0;
                        final dy = fromRight ? 0.0 : (1 - value) * -28;
                        return Transform.translate(
                          offset: Offset(dx, dy),
                          child: child,
                        );
                      },
                    ),

                const SizedBox(height: 10),

                Text(
                  story.subtitle,
                  style: GoogleFonts.outfit(
                    color: const Color(0xFF64748B),
                    fontSize: isTablet ? 16 : 14.5,
                    fontWeight: FontWeight.w400,
                    height: 1.55,
                  ),
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                )
                    .animate(key: ValueKey('sub_$currentPage'))
                    .fadeIn(delay: 80.ms, duration: 400.ms)
                    .slideX(
                      begin: fromRight ? 0.18 : -0.12,
                      end: 0,
                      duration: 420.ms,
                      curve: Curves.easeOut,
                    ),

                if (story.stats.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _StatsRow(
                    stats: story.stats,
                    accent: story.accentColor,
                    pageKey: currentPage,
                  ),
                ],

                const SizedBox(height: 24),

                GestureDetector(
                  onTap: onNext,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    height: 56,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          story.accentColor,
                          story.accentColor.withValues(alpha: 0.85),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: story.accentColor.withValues(alpha: 0.35),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            isLast ? 'Get Started' : 'Next',
                            style: GoogleFonts.outfit(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Icon(
                            Icons.arrow_forward_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ],
                      ),
                    ),
                  ),
                )
                    .animate(key: ValueKey('btn_$currentPage'))
                    .fadeIn(delay: 160.ms, duration: 400.ms)
                    .slideY(begin: 0.3, end: 0, duration: 400.ms),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatsRow extends StatelessWidget {
  final List<_StatItem> stats;
  final Color accent;
  final int pageKey;

  const _StatsRow({
    required this.stats,
    required this.accent,
    required this.pageKey,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < stats.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: accent.withValues(alpha: 0.18)),
              ),
              child: Column(
                children: [
                  Text(
                    stats[i].value,
                    style: GoogleFonts.outfit(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: accent,
                      height: 1.1,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    stats[i].label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.outfit(
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF64748B),
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            )
                .animate(key: ValueKey('stat_${pageKey}_$i'))
                .fadeIn(delay: (100 + i * 70).ms, duration: 380.ms)
                .slideY(
                  begin: -0.35,
                  end: 0,
                  delay: (100 + i * 70).ms,
                  duration: 480.ms,
                  curve: Curves.easeOutBack,
                ),
          ),
        ],
      ],
    );
  }
}
