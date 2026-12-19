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

/// Aggregates hide-bottom-nav requests from IndexedStack tabs.
///
/// Each owner (activities, mom, rr, …) sets its own flag. The shell hides the
/// bar when **any** owner requests hide — so one tab clearing its request
/// cannot wipe another tab's in-detail state.
class ShellHideBottomNav {
  final Map<String, bool> _owners = <String, bool>{};
  final ValueNotifier<bool> notifier = ValueNotifier<bool>(false);

  void set(String owner, bool hide) {
    if (hide) {
      _owners[owner] = true;
    } else {
      _owners.remove(owner);
    }
    final next = _owners.isNotEmpty;
    if (notifier.value != next) notifier.value = next;
  }

  void clear(String owner) => set(owner, false);

  void dispose() => notifier.dispose();
}

/// Provides [NestedBackController] instances from AppShell to embedded tabs.
///
/// [hideBottomNav] is set by nested detail screens (activity card, site
/// detail, MOM form) so the shell bottom bar is hidden on those pages.
class ShellBackScope extends InheritedWidget {
  final NestedBackController myGovBack;
  final NestedBackController teamGovBack;
  final NestedBackController overallGovBack;
  final ShellHideBottomNav hideBottomNav;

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

  /// Updates shell bottom-nav visibility for [owner] without rebuilding the tree.
  static void setHideBottomNav(
    BuildContext context,
    bool hide, {
    String owner = 'default',
  }) {
    final scope = context.getInheritedWidgetOfExactType<ShellBackScope>();
    if (scope == null) return;
    scope.hideBottomNav.set(owner, hide);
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
