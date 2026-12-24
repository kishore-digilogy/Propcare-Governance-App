import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:propcare_governance/features/sites/data/datasources/sites_remote_datasource.dart';
import 'package:propcare_governance/features/sites/data/models/site_detail_model.dart';
import 'package:propcare_governance/features/sites/data/models/site_model.dart';
import 'package:propcare_governance/features/sites/data/models/transition_detail_model.dart';
import 'package:propcare_governance/features/sites/presentation/bloc/site_detail_bloc.dart';
import 'package:propcare_governance/features/sites/presentation/bloc/site_detail_state.dart';
import 'package:propcare_governance/features/sites/presentation/bloc/sites_bloc.dart';
import 'package:propcare_governance/features/sites/presentation/bloc/sites_state.dart';
import 'package:propcare_governance/features/sites/presentation/pages/all_sites_page.dart';
import 'package:propcare_governance/features/sites/presentation/pages/site_detail_page.dart';

class _SitesDs implements SitesRemoteDataSource {
  _SitesDs(this.response);
  final SitesResponseModel response;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #getSites) {
      return Future.value(response);
    }
    return super.noSuchMethod(invocation);
  }
}

class _DetailDs implements SitesRemoteDataSource {
  _DetailDs(this.detail);
  final SiteDetailResponseModel detail;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #getSiteDetail) {
      return Future.value(detail);
    }
    return super.noSuchMethod(invocation);
  }
}

const _site = SiteItemModel(
  id: 'site_1',
  name: 'casagrand V',
  code: 'casagr1226001',
  clientName: 'casagrand V',
  clientType: 'A',
  mode: 'NEW',
  status: 'LIVE',
  primaryServiceId: 'srv_1',
  manpowerRequired: 90,
  manpowerDeployed: 25,
  shortage: 65,
  specialAttention: false,
  specialAttentionActive: false,
  special: false,
  zone: 'TamilNadu',
  zoneName: 'TamilNadu Zone',
  cluster: 'Housekeeping',
  clusterName: 'Housekeeping',
  group: 'Housekeeping',
  groupName: 'Housekeeping',
  service: 'HK',
  serviceName: 'Housekeeping',
  lead: 'qaclusterlead',
  leadName: 'qaclusterlead',
  head: 'Head',
  headName: 'Head',
  contractEndDate: '2026-12-31',
);

void main() {
  Future<void> loadFonts(WidgetTester tester) async {
    await tester.runAsync(() async {
      await GoogleFonts.pendingFonts([
        GoogleFonts.outfit(),
        GoogleFonts.outfit(fontWeight: FontWeight.w500),
        GoogleFonts.outfit(fontWeight: FontWeight.w600),
        GoogleFonts.outfit(fontWeight: FontWeight.w700),
      ]);
    });
  }

  testWidgets('sites card shows contract end date', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await loadFonts(tester);

    const response = SitesResponseModel(
      items: [_site],
      total: 1,
      tabCounts: SiteTabCountsModel(
        all: 1,
        live: 1,
        transition: 0,
        special: 0,
        draft: 0,
        delayed: 0,
      ),
    );
    final bloc = SitesBloc(dataSource: _SitesDs(response));
    bloc.emit(const SitesLoaded(response: response));
    addTearDown(bloc.close);

    await tester.pumpWidget(MaterialApp(home: AllSitesPage(bloc: bloc)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Contract ends'), findsOneWidget);
    expect(find.text('31 Dec 2026'), findsOneWidget);

    await tester.runAsync(() => GoogleFonts.pendingFonts());
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('sites table shows Contract Ends column', (tester) async {
    tester.view.physicalSize = const Size(1100, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await loadFonts(tester);

    const response = SitesResponseModel(
      items: [_site],
      total: 1,
      tabCounts: SiteTabCountsModel(
        all: 1,
        live: 1,
        transition: 0,
        special: 0,
        draft: 0,
        delayed: 0,
      ),
    );
    final bloc = SitesBloc(dataSource: _SitesDs(response));
    bloc.emit(const SitesLoaded(response: response));
    addTearDown(bloc.close);

    await tester.pumpWidget(MaterialApp(home: AllSitesPage(bloc: bloc)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Contract Ends'), findsOneWidget);
    expect(find.text('31 Dec 2026'), findsOneWidget);

    await tester.runAsync(() => GoogleFonts.pendingFonts());
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('site detail shows contract end date', (tester) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await loadFonts(tester);

    const detail = SiteDetailResponseModel(
      site: SiteDetailModel(
        id: 'site_1',
        name: 'casagrand V',
        code: 'casagr1226001',
        clientName: 'casagrand V',
        clientType: 'A',
        status: 'LIVE',
        zone: 'TamilNadu',
        zoneName: 'TamilNadu Zone',
        cluster: 'Housekeeping',
        clusterName: 'Housekeeping',
        group: 'Housekeeping',
        groupName: 'Housekeeping',
        service: 'HK',
        serviceName: 'Housekeeping',
        zonalHead: 'ZH',
        groupClusterHead: 'GCH',
        clusterHead: 'CH',
        clusterLead: 'qaclusterlead',
        fieldExecutive: 'FE',
        lead: 'qaclusterlead',
        head: 'Head',
        manpowerRequired: 90,
        manpowerDeployed: 25,
        shortage: 65,
        openIssuesCount: 0,
        machineryCount: 0,
        specialAttention: false,
        specialAttentionActive: false,
        contractAwardDate: '2026-12-23',
        actualStartDate: '2026-04-15',
        contractEndDate: '2026-12-31',
      ),
      activities: [],
    );

    final bloc = SiteDetailBloc(dataSource: _DetailDs(detail));
    bloc.emit(const SiteDetailLoaded(detail: detail));
    addTearDown(bloc.close);

    await tester.pumpWidget(
      MaterialApp(
        home: SiteDetailPage(siteId: 'site_1', bloc: bloc),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Ends 31 Dec 2026'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Contract ends'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    expect(find.text('Contract ends'), findsOneWidget);
    expect(find.textContaining('31 Dec 2026'), findsWidgets);

    await tester.runAsync(() => GoogleFonts.pendingFonts());
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
