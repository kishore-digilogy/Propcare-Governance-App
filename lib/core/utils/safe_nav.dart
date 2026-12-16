import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Navigation helpers that prevent popping the root route or non-current routes.
class SafeNav {
  SafeNav._();

  /// Returns true only when this widget belongs to a route stacked above the
  /// navigator's root route (so popping it won't empty GoRouter's stack).
  static bool canPopRoute(BuildContext context) {
    final route = ModalRoute.of(context);
    return route != null && !route.isFirst;
  }

  /// Pops the current route only if it is above the root route and still active.
  static void popIfCurrent(BuildContext context) {
    final route = ModalRoute.of(context);
    if (route == null || route.isFirst || !route.isCurrent) {
      return;
    }
    Navigator.of(context).maybePop();
  }
}

/// Allows a parent shell (e.g. AppShell) to delegate hardware/system back
/// presses to an active embedded tab before navigating back to Dashboard.
class NestedBackController {
  bool Function()? handleBack;
}

/// Provides [NestedBackController] instances from AppShell to embedded tabs.
///
/// [hideBottomNav] is set by nested detail screens (activity card, site
/// detail, MOM form) so the shell bottom bar is hidden on those pages.
class ShellBackScope extends InheritedWidget {
  final NestedBackController myGovBack;
  final NestedBackController teamGovBack;
  final NestedBackController overallGovBack;
  final ValueNotifier<bool> hideBottomNav;

  const ShellBackScope({
    super.key,
    required this.myGovBack,
    required this.teamGovBack,
    required this.overallGovBack,
    required this.hideBottomNav,
    required super.child,
  });

  static ShellBackScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ShellBackScope>();
  }

  /// Updates shell bottom-nav visibility without rebuilding the tree.
  static void setHideBottomNav(BuildContext context, bool hide) {
    final scope = context
        .getInheritedWidgetOfExactType<ShellBackScope>();
    if (scope == null) return;
    if (scope.hideBottomNav.value != hide) {
      scope.hideBottomNav.value = hide;
    }
  }

  NestedBackController controllerFor({
    required bool isTeam,
    bool isOverall = false,
  }) {
    if (isOverall) return overallGovBack;
    return isTeam ? teamGovBack : myGovBack;
  }

  @override
  bool updateShouldNotify(covariant ShellBackScope oldWidget) =>
      myGovBack != oldWidget.myGovBack ||
      teamGovBack != oldWidget.teamGovBack ||
      overallGovBack != oldWidget.overallGovBack ||
      hideBottomNav != oldWidget.hideBottomNav;
}
