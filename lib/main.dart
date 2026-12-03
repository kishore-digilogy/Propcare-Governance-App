import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'core/config/app_config.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/bloc/auth_bloc.dart';
import 'features/property/presentation/bloc/property_bloc.dart';
import 'injection_container.dart' as di;

Future<void> main() async {
  final widgetsBinding = WidgetsFlutterBinding.ensureInitialized();

  // Keep native splash visible until Flutter splash mounts
  FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding);

  try {
    // Load gitignored `.env` (Maps API key and other secrets)
    await AppConfig.loadEnv();

    // Initialise DI + Hive only (no network) so startup can't hang offline
    await di.initDependencies();
  } catch (_) {
    // Still launch UI; splash / login will surface a usable state.
  }

  runApp(const PropCareApp());

  // Resume GPS / duty session after UI is up (timeout inside service).
  unawaited(di.resumeTrackingInBackground());
}

class PropCareApp extends StatelessWidget {
  const PropCareApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<AuthBloc>(create: (_) => di.sl<AuthBloc>()),
        BlocProvider<PropertyBloc>(create: (_) => di.sl<PropertyBloc>()),
      ],
      child: MaterialApp.router(
        title: 'PropCare Governance',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeMode.light,
        routerConfig: appRouter,
      ),
    );
  }
}
