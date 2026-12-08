import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/constants/app_assets.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/storage/hive_storage.dart';

/// Animated splash screen.
/// Navigates to: dashboard (if token) → onboarding (first time) → login.
class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      FlutterNativeSplash.remove();
    });
    _navigate();
  }

  Future<void> _navigate() async {
    // Allow animations to complete
    await Future.delayed(const Duration(milliseconds: 2200));
    if (!mounted) return;

    final isLoggedIn = HiveStorage.isLoggedIn;
    final seenOnboarding = HiveStorage.isOnboardingSeen;

    final next = isLoggedIn
        ? AppRoutes.dashboard
        : (!seenOnboarding ? AppRoutes.onboarding : AppRoutes.login);

    try {
      context.go(next);
    } catch (_) {
      // Router edge case — still prefer story for first-time users.
      if (!mounted) return;
      context.go(
        isLoggedIn
            ? AppRoutes.dashboard
            : (!seenOnboarding ? AppRoutes.onboarding : AppRoutes.login),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Soft gold glow accents (brand color)
          Positioned(
            top: -120,
            right: -80,
            child: Container(
              width: 280,
              height: 280,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFFC9A227).withValues(alpha: 0.07),
              ),
            ),
          ),
          Positioned(
            bottom: -100,
            left: -60,
            child: Container(
              width: 260,
              height: 260,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFFC9A227).withValues(alpha: 0.05),
              ),
            ),
          ),

          // Center full logo (white-bg asset)
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 36),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: math.min(size.width * 0.62, 280.0),
                      maxHeight: size.height * 0.18,
                    ),
                    child: Image.asset(
                      AppAssets.appIconLight,
                      fit: BoxFit.contain,
                    ),
                  )
                      .animate()
                      .fadeIn(duration: 700.ms)
                      .scale(
                        begin: const Offset(0.88, 0.88),
                        duration: 800.ms,
                        curve: Curves.easeOutBack,
                      ),
                  const SizedBox(height: 40),

                  SizedBox(
                    width: 140,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: const LinearProgressIndicator(
                        backgroundColor: Color(0xFFF1F5F9),
                        valueColor:
                            AlwaysStoppedAnimation<Color>(Color(0xFFC9A227)),
                        minHeight: 3.5,
                      ),
                    ),
                  )
                      .animate()
                      .fadeIn(delay: 500.ms, duration: 400.ms),
                ],
              ),
            ),
          ),

          Positioned(
            bottom: 40,
            left: 0,
            right: 0,
            child: Text(
              'v1.0.0',
              textAlign: TextAlign.center,
              style: GoogleFonts.outfit(
                color: const Color(0xFF94A3B8),
                fontSize: 12,
                letterSpacing: 1,
              ),
            ).animate().fadeIn(delay: 800.ms),
          ),
        ],
      ),
    );
  }
}
