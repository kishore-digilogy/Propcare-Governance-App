import 'package:flutter_test/flutter_test.dart';
import 'package:propcare_governance/features/activities/data/models/activity_detail_model.dart';
import 'package:propcare_governance/features/activities/data/models/machinery_ppm_catalog.dart';
import 'package:propcare_governance/features/sites/data/models/site_model.dart';

void main() {
  const rideOnScrubberChecklist = [
    'Squeeze rubber condition',
    'End cap condition',
    'Squeeze actuator condition',
    'Brush motor actuator condition',
    'Pedal condition',
    'Drive wheel condition',
    'Rear wheel condition',
    'Steering condition',
    'Seat condition',
    'Battery voltage',
    'Battery condition',
    'Vacuum motor condition',
    'Brush motor condition',
    'Drive motor cable condition',
    'Brake condition',
    'A1 board condition',
    'A2 board condition',
    'Battery leg condition',
    'Drive board condition',
    'Suction hose condition',
    'Fresh water tank condition',
    'Drain water tank condition',
    'Battery charger condition',
    'Drain hose condition',
    'Machine cleaning',
  ];

  test('activity detail machinery checklist comes from API array', () {
    final detail = ActivityDetailModel.fromJson({
      'activity': {
        'id': '7e369b2e-c5b8-4dc1-86f1-0c858d8fe9e9',
        'siteId': '6f0eb9e9-5642-4a6b-b44a-54b7ae9ba493',
        'role': 'MACHINE_TECHNICIAN',
        'kind': 'GOVERNANCE',
        'title': 'Machine Technician Visit',
        'status': 'OPEN',
        'template': [],
        'answers': [],
      },
      'site': {
        'id': '6f0eb9e9-5642-4a6b-b44a-54b7ae9ba493',
        'name': 'casagrand V',
        'code': 'casagr1226001',
        'clientName': 'casagrand V',
        'city': 'NA',
        'state': 'NA',
        'status': 'LIVE',
        'machinery': [
          {
            'code': 'MCH-01',
            'name': 'Ride on Scrubber',
            'masterId': '7cc2acc8-16b3-4a39-aaac-7ff5a03f8fb9',
            'quantity': 1,
            'frequency': 'Monthly',
            'ppmApplicable': true,
            'checklist': rideOnScrubberChecklist,
          },
        ],
      },
    });

    final machine = detail.site.ppmMachinery.single;
    expect(machine.checklist, rideOnScrubberChecklist);

    final parts = MachineryPpmCatalog.partsFor(machine);
    expect(parts.map((p) => p.label).toList(), rideOnScrubberChecklist);
    expect(MachineryPpmCatalog.totalChecklistItems(detail.site.ppmMachinery), 25);
    expect(
      MachineryPpmCatalog.expandAll(detail.site.ppmMachinery).first.title,
      'Ride on Scrubber · Unit 1 · Squeeze rubber condition',
    );
  });

  test('catalog fallback still works when API checklist is missing', () {
    const machine = MachineryItemModel(
      code: 'MCH-02',
      name: 'Single Disc',
      masterId: 'm2',
      quantity: 1,
      frequency: 'Monthly',
      ppmApplicable: true,
    );

    expect(MachineryPpmCatalog.partsFor(machine).first.label, 'Scrubbing brush');
  });
}
