import 'dart:async';

import 'package:get_it/get_it.dart';

import 'core/network/dio_client.dart';
import 'core/network/network_info.dart';
import 'core/services/location_tracking_service.dart';
import 'core/storage/hive_storage.dart';
import 'features/auth/data/datasources/auth_remote_datasource.dart';
import 'features/auth/data/repositories/auth_repository_impl.dart';
import 'features/auth/domain/repositories/auth_repository.dart';
import 'features/auth/domain/usecases/login_usecase.dart';
import 'features/auth/presentation/bloc/auth_bloc.dart';
import 'features/property/data/datasources/property_data_source.dart';
import 'features/property/data/repositories/property_repository_impl.dart';
import 'features/property/domain/repositories/property_repository.dart';
import 'features/property/domain/usecases/get_properties.dart';
import 'features/property/presentation/bloc/property_bloc.dart';
import 'features/tracking/services/tracking_controller.dart';

/// Global service locator instance.
final sl = GetIt.instance;

/// Initialise Hive storage first, then register all dependencies.
///
/// Heavy / network work (active attendance resume) is deferred so a slow
/// network cannot block the splash → login/onboarding transition.
///
/// Safe to call more than once (hot restart / recovery): registrations are
/// skipped when already present unless [forceReset] is true.
Future<void> initDependencies({bool forceReset = false}) async {
  if (forceReset) {
    try {
      await sl.reset();
    } catch (_) {}
  }

  // ── Storage ────────────────────────────────────────────────────────────────
  await HiveStorage.init();

  // ── Network ────────────────────────────────────────────────────────────────
  _registerLazySingletonIfAbsent(() => DioClient.instance);

  // ══ AUTH feature ══════════════════════════════════════════════════════════

  // BLoC
  if (!sl.isRegistered<AuthBloc>()) {
    sl.registerFactory(
      () => AuthBloc(loginUseCase: sl(), authRepository: sl()),
    );
  }

  // Use Cases
  _registerLazySingletonIfAbsent(() => LoginUseCase(sl()));

  // Repository
  _registerLazySingletonIfAbsent<AuthRepository>(
    () => AuthRepositoryImpl(remoteDataSource: sl()),
  );

  // Data Sources
  _registerLazySingletonIfAbsent<AuthRemoteDataSource>(
    () => AuthRemoteDataSourceImpl(dio: sl()),
  );

  // ══ PROPERTY feature ══════════════════════════════════════════════════════

  // BLoC
  if (!sl.isRegistered<PropertyBloc>()) {
    sl.registerFactory(
      () => PropertyBloc(getProperties: sl()),
    );
  }

  // Use Cases
  _registerLazySingletonIfAbsent(() => GetProperties(sl()));

  // Repository
  _registerLazySingletonIfAbsent<PropertyRepository>(
    () => PropertyRepositoryImpl(
      remoteDataSource: sl(),
      localDataSource: sl(),
      networkInfo: sl(),
    ),
  );

  // Data Sources
  _registerLazySingletonIfAbsent<PropertyRemoteDataSource>(
    () => PropertyRemoteDataSourceImpl(),
  );
  _registerLazySingletonIfAbsent<PropertyLocalDataSource>(
    () => PropertyLocalDataSourceImpl(),
  );

  // ── Core ──────────────────────────────────────────────────────────────────
  _registerLazySingletonIfAbsent<NetworkInfo>(() => _NetworkInfoImpl());

  // ══ TRACKING feature ══════════════════════════════════════════════════════
  _registerLazySingletonIfAbsent<AppController>(() {
    final controller = AppController();
    // Start warm-up as soon as the controller is first resolved (often splash).
    unawaited(controller.bootstrap());
    return controller;
  });
}

void _registerLazySingletonIfAbsent<T extends Object>(
  T Function() factory,
) {
  if (!sl.isRegistered<T>()) {
    sl.registerLazySingleton<T>(factory);
  }
}

/// Resume duty tracking after first frame — must not block [runApp].
Future<void> resumeTrackingInBackground() async {
  try {
    await LocationTrackingService.instance.init();
  } catch (_) {
    // Non-fatal: app should still open; tracking resumes later if needed.
  }
  try {
    if (sl.isRegistered<AppController>()) {
      // Kick tracking engine bootstrap early so dashboard is not waiting.
      unawaited(sl<AppController>().bootstrap());
    }
  } catch (_) {}
}

/// Minimal NetworkInfo implementation.
/// Replace with connectivity_plus when needed.
class _NetworkInfoImpl implements NetworkInfo {
  @override
  Future<bool> get isConnected async => true;
}
