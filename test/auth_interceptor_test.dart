import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:propcare_governance/core/models/meta_model.dart';
import 'package:propcare_governance/core/network/interceptors/auth_interceptor.dart';
import 'package:propcare_governance/core/services/meta_service.dart';
import 'package:propcare_governance/core/storage/hive_storage.dart';
import 'package:propcare_governance/core/storage/storage_keys.dart';
import 'package:propcare_governance/features/dashboard/presentation/pages/app_shell.dart';

class _RecordingResponseHandler extends ResponseInterceptorHandler {
  @override
  void next(Response response) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final tempDir = Directory.systemTemp.createTempSync('auth_interceptor_test_');

  setUpAll(() async {
    Hive.init(tempDir.path);
    final box = await Hive.openBox(StorageKeys.appBox);
    HiveStorage.box = box;
  });

  tearDownAll(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  setUp(() async {
    await HiveStorage.clearAuth();
    await HiveStorage.saveUserProfile({
      'id': 'u-exec',
      'name': 'Ramajayam',
      'email': 'ramajayam@test.com',
      'role': 'CLUSTER_EXECUTIVE',
    });
  });

  test('does NOT overwrite userRole when trail or activity responses include another user role', () {
    final interceptor = AuthInterceptor();

    // 1. Attendance trail for an LD_HEAD user (contains top-level role: LD_HEAD)
    interceptor.onResponse(
      Response(
        requestOptions: RequestOptions(path: '/attendance/sess-ld/trail'),
        statusCode: 200,
        data: {
          'sessionId': 'sess-ld',
          'userName': 'Ganga Ganesh',
          'role': 'LD_HEAD',
          'userRole': 'LD_HEAD',
        },
      ),
      _RecordingResponseHandler(),
    );
    expect(HiveStorage.userRole, 'CLUSTER_EXECUTIVE');
    expect(HiveStorage.isLdRole, isFalse);

    // 2. Activity / resource payload containing nested `user` with `role: LD_HEAD`
    interceptor.onResponse(
      Response(
        requestOptions: RequestOptions(path: '/activities/act-1'),
        statusCode: 200,
        data: {
          'id': 'act-1',
          'user': {
            'id': 'u-ld',
            'name': 'Ganga Ganesh',
            'role': 'LD_HEAD',
          },
        },
      ),
      _RecordingResponseHandler(),
    );
    expect(HiveStorage.userRole, 'CLUSTER_EXECUTIVE');
    expect(HiveStorage.isLdRole, isFalse);
  });

  test('updates userProfile and userRole on /auth/login responses', () async {
    final interceptor = AuthInterceptor();

    interceptor.onResponse(
      Response(
        requestOptions: RequestOptions(path: '/auth/login'),
        statusCode: 200,
        data: {
          'user': {
            'id': 'u-ld',
            'name': 'Ganga Ganesh',
            'email': 'ganesh@test.com',
            'role': 'LD_HEAD',
          },
        },
      ),
      _RecordingResponseHandler(),
    );

    // Allow async Hive puts inside saveUserProfile to flush.
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(HiveStorage.userRole, 'LD_HEAD');
    expect(HiveStorage.isLdRole, isTrue);
  });

  testWidgets('auto-heals stale LD_HEAD role to CRRM via MetaService and updates AppShell bottom nav immediately', (tester) async {
    await tester.runAsync(() async {
      await HiveStorage.clearAuth();
      await HiveStorage.put(StorageKeys.userId, 'u-admin');
      await HiveStorage.put(StorageKeys.userEmail, 'admin@casagrandepropcare.com');
      await HiveStorage.put(StorageKeys.userRole, 'LD_HEAD');
    });
    HiveStorage.roleNotifier.value = 'LD_HEAD';

    final testPages = List.generate(29, (i) => Scaffold(body: Text('Page $i')));
    await tester.pumpWidget(MaterialApp(home: AppShell(pages: testPages)));
    await tester.pumpAndSettle();

    expect(find.text('Training'), findsOneWidget);

    await tester.runAsync(() async {
      await MetaService.syncLoggedInUserRoleFromMeta(
        const MetaDataModel(
          users: [
            MetaUserModel(
              id: 'u-admin',
              name: 'PropCare Administrator',
              role: 'CRRM',
              email: 'admin@casagrandepropcare.com',
            ),
          ],
          sites: [],
          units: [],
        ),
      );
    });
    await tester.pumpAndSettle();

    expect(HiveStorage.userRole, 'CRRM');
    expect(find.text('Training'), findsNothing);
    expect(find.text('Governance'), findsOneWidget);
    expect(find.text('Attendance'), findsOneWidget);
  });
}
