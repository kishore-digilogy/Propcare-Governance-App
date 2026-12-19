import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../features/activities/presentation/pages/activity_execution_page.dart';
import '../../features/auth/presentation/pages/forgot_password_page.dart';
import '../../features/auth/presentation/pages/login_page.dart';
import '../../features/dashboard/presentation/pages/app_shell.dart';
import '../../features/governance_matrix/presentation/pages/governance_matrix_page.dart';
import '../../features/issues/presentation/pages/issues_page.dart';
import '../../features/onboarding/presentation/pages/onboarding_page.dart';
import '../../features/reports/presentation/pages/reports_page.dart';
import '../../features/splash/presentation/pages/splash_page.dart';
import '../storage/hive_storage.dart';

/// Named route paths.
class AppRoutes {
  AppRoutes._();

  static const String splash = '/';
  static const String onboarding = '/onboarding';
  static const String login = '/login';
  static const String forgotPassword = '/forgot-password';
  static const String dashboard = '/dashboard';
  static const String issues = '/issues';
  static const String governanceMatrix = '/governance-matrix';
  static const String reports = '/reports';
  static const String activityExecution = '/activity-execution/:id';
}

/// Root navigator — used for global snackbars (e.g. tickets 401).
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

/// GoRouter instance with redirect logic:
///   - First launch  → onboarding → login
///   - Token exists  → dashboard
///   - No token      → login (only after onboarding has been seen)
final GoRouter appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: AppRoutes.splash,
  debugLogDiagnostics: true,
  redirect: (BuildContext context, GoRouterState state) {
    final location = state.matchedLocation;

    // Let splash handle its own navigation
    if (location == AppRoutes.splash) return null;

    final hasSession = HiveStorage.isLoggedIn;
    final seenOnboarding = HiveStorage.isOnboardingSeen;

    // Logged-in users skip auth/onboarding surfaces
    if (hasSession) {
      if (location == AppRoutes.login ||
          location == AppRoutes.onboarding ||
          location == AppRoutes.forgotPassword) {
        return AppRoutes.dashboard;
      }
      return null;
    }

    // First-time (or new story version): always show onboarding before login
    if (!seenOnboarding &&
        location != AppRoutes.onboarding &&
        location != AppRoutes.forgotPassword) {
      return AppRoutes.onboarding;
    }

    // No session — protect app shell
    if (location == AppRoutes.dashboard) {
      return seenOnboarding ? AppRoutes.login : AppRoutes.onboarding;
    }

    return null;
  },
  routes: [
    GoRoute(
      path: AppRoutes.splash,
      name: 'splash',
      builder: (_, __) => const SplashPage(),
    ),
    GoRoute(
      path: AppRoutes.onboarding,
      name: 'onboarding',
      builder: (_, __) => const OnboardingPage(),
    ),
    GoRoute(
      path: AppRoutes.login,
      name: 'login',
      builder: (_, __) => const LoginPage(),
    ),
    GoRoute(
      path: AppRoutes.forgotPassword,
      name: 'forgotPassword',
      builder: (context, state) {
        final email = state.uri.queryParameters['email'];
        return ForgotPasswordPage(initialEmail: email);
      },
    ),
    GoRoute(
      path: AppRoutes.dashboard,
      name: 'dashboard',
      builder: (_, __) => const AppShell(),
    ),
    GoRoute(
      path: AppRoutes.issues,
      name: 'issues',
      builder: (_, __) => const IssuesPage(),
    ),
    GoRoute(
      path: AppRoutes.governanceMatrix,
      name: 'governanceMatrix',
      builder: (_, __) => const GovernanceMatrixPage(),
    ),
    GoRoute(
      path: AppRoutes.reports,
      name: 'reports',
      builder: (_, __) => const ReportsPage(),
    ),
    GoRoute(
      path: AppRoutes.activityExecution,
      name: 'activityExecution',
      builder: (_, state) => ActivityExecutionPage(
        activityId: state.pathParameters['id'] ?? '',
      ),
    ),
  ],
);
