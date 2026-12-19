import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:propcare_governance/features/tracking/data/models/live_tracking_item_model.dart';
import 'package:propcare_governance/features/tracking/presentation/pages/location_tracking_detail_page.dart';

void main() {
  LiveTrackingItemModel makeItem() => LiveTrackingItemModel(
        sessionId: 'sess-trail-1',
        activityId: '',
        title: 'Daily site check-in',
        status: 'CHECKED_OUT',
        role: 'CLUSTER_EXECUTIVE',
        siteId: 'site-1',
        siteName: 'Apple',
        siteCode: 'apple1126001',
        userId: 'u-1',
        userName: 'Ramajayam',
        userRole: 'CLUSTER_EXECUTIVE',
        checkInAt: DateTime.utc(2026, 12, 10, 9, 4, 47),
        checkOutAt: DateTime.utc(2026, 12, 10, 9, 20, 22),
        pingCount: 4,
      );

  testWidgets(
    'Shows Check In -> Travel (km & min) -> Check Out and NEVER labels PING as Halt when no API halt exists',
    (tester) async {
      final events = [
        {
          'id': 'e1',
          'latitude': 12.9760333,
          'longitude': 80.259215,
          'capturedAt': '2026-12-10T09:04:41.718Z',
          'source': 'CHECKIN',
          'insideGeofence': false,
          'batteryPercent': 100,
          'address': 'Start Point',
        },
        {
          'id': 'e2',
          'latitude': 12.9756986,
          'longitude': 80.2589385,
          'capturedAt': '2026-12-10T09:10:17.707Z',
          'source': 'PING',
          'insideGeofence': false,
          'batteryPercent': 100,
        },
        {
          'id': 'e3',
          'latitude': 12.9767437,
          'longitude': 80.2592778,
          'capturedAt': '2026-12-10T09:14:29.393Z',
          'source': 'PING',
          'insideGeofence': false,
          'batteryPercent': 100,
        },
        {
          'id': 'e4',
          'latitude': 12.9773033,
          'longitude': 80.2594116,
          'capturedAt': '2026-12-10T09:20:16.441Z',
          'source': 'CHECKOUT',
          'insideGeofence': false,
          'batteryPercent': 100,
          'address': 'End Point',
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: LocationTrackingDetailPage(
            item: makeItem(),
            initialTrail: {'sessionId': 'sess-trail-1', 'items': events},
            initialEvents: events,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('VISIT'), findsOneWidget);
      expect(find.text('Daily check-in'), findsOneWidget);
      expect(find.text('Daily site check-in'), findsNothing);
      expect(find.text('Completed'), findsOneWidget);
      expect(find.text('CHECK-IN'), findsOneWidget);
      expect(find.text('CHECK-OUT'), findsOneWidget);
      expect(find.text('PINGS'), findsNothing);
      expect(find.text('LAST PING'), findsNothing);
      expect(find.text('DISTANCE TO SITE'), findsNothing);
      expect(find.text('GEOFENCE'), findsNothing);

      // Scroll down to timeline card
      await tester.scrollUntilVisible(
        find.text('Check In'),
        300,
        scrollable: find.byType(Scrollable).first,
      );

      expect(find.text('Check In'), findsOneWidget);
      expect(find.text('Travel'), findsOneWidget);
      expect(find.text('Check Out'), findsOneWidget);
      expect(find.text('Halt'), findsNothing);
      expect(find.text('Outside fence'), findsNothing);
      expect(find.text('4 GPS points'), findsOneWidget);
      expect(find.textContaining('km'), findsWidgets);
      expect(find.textContaining('min'), findsWidgets);
    },
  );

  testWidgets(
    'Shows Halt in timeline ONLY when API explicitly provides HALT status',
    (tester) async {
      final events = [
        {
          'id': 'e1',
          'latitude': 12.9760,
          'longitude': 80.2592,
          'capturedAt': '2026-12-10T09:00:00.000Z',
          'source': 'CHECKIN',
          'insideGeofence': true,
          'address': 'Start Point',
        },
        {
          'id': 'e2',
          'latitude': 12.9780,
          'longitude': 80.2600,
          'capturedAt': '2026-12-10T09:05:00.000Z',
          'source': 'PING',
          'insideGeofence': false,
        },
        {
          'id': 'e3',
          'latitude': 12.9800,
          'longitude': 80.2610,
          'capturedAt': '2026-12-10T09:10:00.000Z',
          'source': 'HALT',
          'insideGeofence': false,
          'address': 'Halt Spot',
        },
        {
          'id': 'e4',
          'latitude': 12.9820,
          'longitude': 80.2620,
          'capturedAt': '2026-12-10T09:20:00.000Z',
          'source': 'CHECKOUT',
          'insideGeofence': true,
          'address': 'End Point',
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: LocationTrackingDetailPage(
            item: makeItem(),
            initialTrail: {'sessionId': 'sess-trail-1', 'items': events},
            initialEvents: events,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Check Out'),
        300,
        scrollable: find.byType(Scrollable).first,
      );

      expect(find.text('Check In'), findsOneWidget);
      expect(find.text('Halt'), findsOneWidget);
      expect(find.text('Check Out'), findsOneWidget);
      expect(find.text('Travel'), findsNWidgets(2));
    },
  );

  testWidgets(
    'Tapping Travel highlights the selected travel leg and shows blue start-to-end route state, tapping again clears it',
    (tester) async {
      final events = [
        {
          'id': 'e1',
          'latitude': 12.9760,
          'longitude': 80.2592,
          'capturedAt': '2026-12-10T09:00:00.000Z',
          'source': 'CHECKIN',
          'insideGeofence': true,
          'address': 'Start Point',
        },
        {
          'id': 'e2',
          'latitude': 12.9780,
          'longitude': 80.2600,
          'capturedAt': '2026-12-10T09:05:00.000Z',
          'source': 'PING',
          'insideGeofence': false,
        },
        {
          'id': 'e3',
          'latitude': 12.9800,
          'longitude': 80.2610,
          'capturedAt': '2026-12-10T09:10:00.000Z',
          'source': 'CHECKOUT',
          'insideGeofence': true,
          'address': 'End Point',
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: LocationTrackingDetailPage(
            item: makeItem(),
            initialTrail: {'sessionId': 'sess-trail-1', 'items': events},
            initialEvents: events,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Check Out'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Travel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Travel'));
      await tester.pump();

      expect(
        find.text('Blue route shown · tap again for full route'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Travel · ', skipOffstage: false),
        findsOneWidget,
      );

      await tester.ensureVisible(find.text('Travel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Travel'));
      await tester.pump();

      expect(
        find.text('Blue route shown · tap again for full route'),
        findsNothing,
      );
      expect(find.text('Route', skipOffstage: false), findsOneWidget);
      expect(find.textContaining('Route · ', skipOffstage: false), findsNothing);
    },
  );

  test(
    'buildDirectionArrows shows outgoing Northbound and returning Southbound bearings along two-way route',
    () {
      // ~550m Northbound along ECR, then ~550m Southbound back on the same road.
      final pts = <LatLng>[
        const LatLng(12.9700, 80.2600),
        const LatLng(12.9725, 80.2600),
        const LatLng(12.9750, 80.2600),
        const LatLng(12.9725, 80.2600),
        const LatLng(12.9700, 80.2600),
      ];

      final arrows = LocationTrackingDetailPage.buildDirectionArrows(
        pts,
        avoidPositions: [pts.first, pts.last],
      );

      expect(arrows.length, greaterThanOrEqualTo(4));
      final hasNorthbound = arrows.any(
        (a) => a.bearing < 15 || a.bearing > 345,
      );
      final hasSouthbound = arrows.any(
        (a) => a.bearing > 165 && a.bearing < 195,
      );
      expect(hasNorthbound, isTrue);
      expect(hasSouthbound, isTrue);
    },
  );

  test(
    'extractApiTimelineHalts extracts Halt markers from new trail timeline.events response',
    () {
      final trail = {
        'sessionId': 'sess-1',
        'timeline': {
          'events': [
            {
              'markerNo': 1,
              'type': 'checkin',
              'source': 'CHECKIN',
              'title': 'Punch In',
              'at': '2026-12-10T09:04:00.000Z',
              'latitude': 12.98488,
              'longitude': 80.26002,
              'batteryPercent': 100,
            },
            {
              'markerNo': 2,
              'type': 'halt',
              'source': 'HALT',
              'title': 'Halt',
              'at': '2026-12-10T09:10:00.000Z',
              'endAt': '2026-12-10T09:14:00.000Z',
              'durationMs': 240000,
              'durationLabel': '4m',
              'distanceMeters': 0,
              'latitude': 12.98488,
              'longitude': 80.26002,
              'batteryPercent': 100,
              'needsGeocode': true,
            },
            {
              'markerNo': 3,
              'type': 'travel',
              'source': 'TRAVEL',
              'title': 'Travel',
              'distanceMeters': 591,
              'latitude': 12.98599,
              'longitude': 80.25700,
            },
          ],
          'haltCount': 1,
          'travelCount': 1,
        },
      };

      final halts = LocationTrackingDetailPage.extractApiTimelineHalts(trail);
      expect(halts, hasLength(1));
      expect(halts.first.title, 'Halt');
      expect(halts.first.latitude, closeTo(12.98488, 1e-6));
      expect(halts.first.longitude, closeTo(80.26002, 1e-6));
      expect(halts.first.summaryText, contains('Halted 4m'));
      expect(halts.first.batteryPercent, 100);
    },
  );

  testWidgets(
    'Merges timeline.events Halt chronologically into Status timeline between Travel segments',
    (tester) async {
      final events = [
        {
          'id': 'e1',
          'latitude': 12.9760,
          'longitude': 80.2592,
          'capturedAt': '2026-12-10T09:04:00.000Z',
          'source': 'CHECKIN',
          'insideGeofence': false,
          'address': 'Start Point',
        },
        {
          'id': 'e2',
          'latitude': 12.9780,
          'longitude': 80.2600,
          'capturedAt': '2026-12-10T09:07:00.000Z',
          'source': 'PING',
          'insideGeofence': false,
        },
        {
          'id': 'e3',
          'latitude': 12.9800,
          'longitude': 80.2610,
          'capturedAt': '2026-12-10T09:17:00.000Z',
          'source': 'PING',
          'insideGeofence': false,
        },
        {
          'id': 'e4',
          'latitude': 12.9820,
          'longitude': 80.2620,
          'capturedAt': '2026-12-10T09:20:00.000Z',
          'source': 'CHECKOUT',
          'insideGeofence': false,
          'address': 'End Point',
        },
      ];

      final trail = {
        'sessionId': 'sess-trail-1',
        'items': events,
        'timeline': {
          'events': [
            {
              'markerNo': 2,
              'type': 'halt',
              'source': 'HALT',
              'title': 'Halt',
              'at': '2026-12-10T09:10:00.000Z',
              'endAt': '2026-12-10T09:14:00.000Z',
              'durationMs': 240000,
              'durationLabel': '4m',
              'latitude': 12.9790,
              'longitude': 80.2605,
              'batteryPercent': 95,
              'address': 'Halt Corner',
            },
          ],
        },
      };

      await tester.pumpWidget(
        MaterialApp(
          home: LocationTrackingDetailPage(
            item: makeItem(),
            initialTrail: trail,
            initialEvents: events,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Check Out'),
        300,
        scrollable: find.byType(Scrollable).first,
      );

      expect(find.text('Check In'), findsOneWidget);
      expect(find.text('Halt'), findsOneWidget);
      expect(find.textContaining('Halted 4m'), findsOneWidget);
      expect(find.text('Halt Corner'), findsOneWidget);
      expect(find.text('Check Out'), findsOneWidget);
      expect(find.text('Travel'), findsNWidgets(2));
    },
  );

  testWidgets(
    'Live session shows only the current point and does not render the full trail',
    (tester) async {
      final liveItem = LiveTrackingItemModel(
        sessionId: 'sess-live-now',
        activityId: '',
        title: 'Daily check-in',
        status: 'LIVE',
        role: 'CLUSTER_EXECUTIVE',
        siteId: 'site-1',
        siteName: 'Apple',
        siteCode: 'apple1126001',
        userId: 'u-live',
        userName: 'Live Officer',
        userRole: 'CLUSTER_EXECUTIVE',
        checkInAt: DateTime.utc(2026, 12, 19, 4, 0),
        trackingActive: true,
        lastLatitude: 12.9716,
        lastLongitude: 77.5946,
        pingCount: 8,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: LocationTrackingDetailPage(
            item: liveItem,
            loadLiveSessions: () async => {
              'items': [
                {
                  'sessionId': 'sess-live-now',
                  'userId': 'u-live',
                  'userName': 'Live Officer',
                  'status': 'LIVE',
                  'trackingActive': true,
                  'lastLatitude': 12.9720,
                  'lastLongitude': 77.5950,
                  'checkInAt': '2026-12-19T04:00:00.000Z',
                },
              ],
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Live'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Current location'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Current location'), findsOneWidget);
      expect(find.textContaining('latest point only'), findsOneWidget);
      expect(find.text('Punch In'), findsNothing);
      expect(find.text('Travel'), findsNothing);
      expect(find.text('Punch Out'), findsNothing);
    },
  );
}
