import 'dart:async';
import 'dart:developer' as developer;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:google_fonts/google_fonts.dart';
import 'core/config/app_config.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/bloc/auth_bloc.dart';
import 'features/property/presentation/bloc/property_bloc.dart';
import 'injection_container.dart' as di;

Future<void> main() async {
  // Catch uncaught async errors so a tracking/network failure cannot kill the process.
  await runZonedGuarded(() async {
    final widgetsBinding = WidgetsFlutterBinding.ensureInitialized();

    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      developer.log(
        'FlutterError: ${details.exceptionAsString()}',
        name: 'Main',
        stackTrace: details.stack,
      );
    };
    // Real devices: platform/async errors can terminate the isolate if unhandled.
    PlatformDispatcher.instance.onError = (error, stack) {
      developer.log(
        'PlatformDispatcher error: $error',
        name: 'Main',
        stackTrace: stack,
      );
      return true; // handled — do not kill the app
    };

    // Keep native splash visible until Flutter splash mounts
    FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding);

    LicenseRegistry.addLicense(() async* {
      final license = await rootBundle.loadString('google_fonts/OFL.txt');
      yield LicenseEntryWithLineBreaks(<String>['google_fonts'], license);
    });

    try {
      // Load Outfit before first paint so hints/labels use the app font.
      await GoogleFonts.pendingFonts([
        GoogleFonts.outfit(),
        GoogleFonts.outfit(fontWeight: FontWeight.w500),
        GoogleFonts.outfit(fontWeight: FontWeight.w600),
        GoogleFonts.outfit(fontWeight: FontWeight.w700),
        GoogleFonts.outfit(fontWeight: FontWeight.w800),
        GoogleFonts.outfit(fontWeight: FontWeight.w900),
      ]);
    } catch (_) {}

    try {
      // Load gitignored `.env` (Maps API key and other secrets)
      await AppConfig.loadEnv();

      // Initialise DI + Hive only (no network) so startup can't hang offline
      await di.initDependencies();
    } catch (e, st) {
      developer.log(
        'Startup init failed (will retry once): $e',
        name: 'Main',
        stackTrace: st,
      );
      try {
        await di.initDependencies(forceReset: true);
      } catch (e2, st2) {
        developer.log(
          'Startup init retry failed: $e2',
          name: 'Main',
          stackTrace: st2,
        );
      }
    }

    runApp(const PropCareApp());

    // Real devices: wait until Activity is resumed before duty/native FGS resume.
    // Early startForegroundService is a common process-kill on Android 12–14.
    widgetsBinding.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 900), () {
        unawaited(di.resumeTrackingInBackground());
      });
    });
  }, (error, stack) {
    developer.log(
      'Uncaught zone error: $error',
      name: 'Main',
      stackTrace: stack,
    );
  });
}

class PropCareApp extends StatelessWidget {
  const PropCareApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Avoid hard crash if DI failed on a flaky real-device storage init.
    if (!di.sl.isRegistered<AuthBloc>() ||
        !di.sl.isRegistered<PropertyBloc>()) {
      return const MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'PropCare failed to start cleanly. Please force-close and reopen the app.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      );
    }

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
        builder: (context, child) {
          return DefaultTextStyle.merge(
            style: GoogleFonts.outfit(),
            child: child ?? const SizedBox.shrink(),
          );
        },
      ),
    );
  }
}
