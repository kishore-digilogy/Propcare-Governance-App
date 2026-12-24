import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:propcare_governance/core/theme/app_theme.dart';
import 'package:propcare_governance/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:propcare_governance/features/auth/presentation/bloc/auth_event.dart';
import 'package:propcare_governance/features/auth/presentation/bloc/auth_state.dart';
import 'package:propcare_governance/features/auth/presentation/pages/login_page.dart';

class _MockAuthBloc extends Bloc<AuthEvent, AuthState> implements AuthBloc {
  _MockAuthBloc() : super(const AuthInitial());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('login screen text and hints use the Outfit app font', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await GoogleFonts.pendingFonts([
        GoogleFonts.outfit(),
        GoogleFonts.outfit(fontWeight: FontWeight.w500),
        GoogleFonts.outfit(fontWeight: FontWeight.w600),
        GoogleFonts.outfit(fontWeight: FontWeight.w700),
      ]);
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: BlocProvider<AuthBloc>(
          create: (_) => _MockAuthBloc(),
          child: const LoginPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    void expectOutfit(String text) {
      final widget = tester.widget<Text>(find.text(text).first);
      expect(
        widget.style?.fontFamily?.toLowerCase(),
        contains('outfit'),
        reason: '"$text" should use Outfit',
      );
    }

    expectOutfit('Welcome back');
    expectOutfit('Sign in to continue');
    expectOutfit('Email Address');
    expectOutfit('you@company.com');
    expectOutfit('Password');
    expectOutfit('••••••••');
    expectOutfit('Remember me');
    expectOutfit('Forgot Password?');
    expectOutfit('Sign In');
  });
}
