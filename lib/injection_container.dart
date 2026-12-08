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
Future<void> initDependencies() async {
  // ── Storage ────────────────────────────────────────────────────────────────
  await HiveStorage.init();

  // ── Network ────────────────────────────────────────────────────────────────
  sl.registerLazySingleton(() => DioClient.instance);

  // ══ AUTH feature ══════════════════════════════════════════════════════════

  // BLoC
  sl.registerFactory(
    () => AuthBloc(loginUseCase: sl(), authRepository: sl()),
  );

  // Use Cases
  sl.registerLazySingleton(() => LoginUseCase(sl()));

  // Repository
  sl.registerLazySingleton<AuthRepository>(
    () => AuthRepositoryImpl(remoteDataSource: sl()),
  );

  // Data Sources
  sl.registerLazySingleton<AuthRemoteDataSource>(
    () => AuthRemoteDataSourceImpl(dio: sl()),
  );

  // ══ PROPERTY feature ══════════════════════════════════════════════════════

  // BLoC
  sl.registerFactory(
    () => PropertyBloc(getProperties: sl()),
  );

  // Use Cases
  sl.registerLazySingleton(() => GetProperties(sl()));

  // Repository
  sl.registerLazySingleton<PropertyRepository>(
    () => PropertyRepositoryImpl(
      remoteDataSource: sl(),
      localDataSource: sl(),
      networkInfo: sl(),
    ),
  );

  // Data Sources
  sl.registerLazySingleton<PropertyRemoteDataSource>(
    () => PropertyRemoteDataSourceImpl(),
  );
  sl.registerLazySingleton<PropertyLocalDataSource>(
    () => PropertyLocalDataSourceImpl(),
  );

  // ── Core ──────────────────────────────────────────────────────────────────
  sl.registerLazySingleton<NetworkInfo>(() => _NetworkInfoImpl());

  // ══ TRACKING feature ══════════════════════════════════════════════════════
  sl.registerLazySingleton<AppController>(() {
    final controller = AppController();
    // Start warm-up as soon as the controller is first resolved (often splash).
    unawaited(controller.bootstrap());
    return controller;
  });
}

/// Resume duty tracking after first frame — must not block [runApp].
Future<void> resumeTrackingInBackground() async {
  try {
    await LocationTrackingService.instance.init();
  } catch (_) {
    // Non-fatal: app should still open; tracking resumes later if needed.
  }
  try {
    // Kick tracking engine bootstrap early so dashboard is not waiting.
    unawaited(sl<AppController>().bootstrap());
  } catch (_) {}
}

/// Minimal NetworkInfo implementation.
/// Replace with connectivity_plus when needed.
class _NetworkInfoImpl implements NetworkInfo {
  @override
  Future<bool> get isConnected async => true;
}
