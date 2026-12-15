import 'dart:developer' as developer;

import '../../features/role_access/data/datasources/role_access_remote_datasource.dart';
import '../storage/hive_storage.dart';

/// Fetches GET /ld-transition/access for L&D users and persists tab gates.
class LdAccessService {
  LdAccessService._();

  static final RoleAccessRemoteDataSource _dataSource =
      RoleAccessRemoteDataSourceImpl();

  static bool _inFlight = false;

  /// Call after login and when the shell opens for an L&D session.
  static Future<void> refreshIfNeeded() async {
    if (!HiveStorage.isLoggedIn) return;
    if (!HiveStorage.isLdRole) {
      // Non-L&D: clear any stale gates so tabs stay role-driven.
      if (HiveStorage.ldTransitionAccess || HiveStorage.ldTrainingAccess) {
        await HiveStorage.clearLdAccess();
      }
      return;
    }
    if (_inFlight) return;
    _inFlight = true;
    try {
      // L&D Head gets Transition + Training by default.
      if (HiveStorage.isLdHead) {
        await HiveStorage.saveLdAccess(
          allowed: true,
          transition: true,
          training: true,
        );
        developer.log(
          'L&D Head → full Transition + Training access (default)',
          name: 'LdAccess',
        );
        return;
      }

      final access = await _dataSource.getMyAccess();
      await HiveStorage.saveLdAccess(
        allowed: access.allowed,
        transition: access.transition,
        training: access.training,
      );
      developer.log(
        'L&D access → allowed=${access.allowed} '
        'transition=${access.transition} training=${access.training}',
        name: 'LdAccess',
      );
    } catch (e) {
      developer.log('L&D access fetch failed: $e', name: 'LdAccess');
      // L&D Head fallback if API fails.
      if (HiveStorage.isLdHead) {
        await HiveStorage.saveLdAccess(
          allowed: true,
          transition: true,
          training: true,
        );
      }
      // Others: keep last cached values on failure.
    } finally {
      _inFlight = false;
    }
  }
}
