import '../../../sites/data/models/site_model.dart';

/// One PPM checklist line for a machinery type (web master parts list).
class MachineryPpmPart {
  final String label;

  const MachineryPpmPart(this.label);
}

/// Builds web-shaped Machine Technician PPM rows from site.machinery.
class MachineryPpmCatalog {
  MachineryPpmCatalog._();

  /// Parts keyed by machine code and by name slug.
  static const Map<String, List<MachineryPpmPart>> _byCode = {
    'MCH-02': _singleDiscParts,
    'MCH-04': _vacuumCleanerParts,
  };

  static const Map<String, List<MachineryPpmPart>> _bySlug = {
    'single-disc': _singleDiscParts,
    'vacuum-cleaner': _vacuumCleanerParts,
  };

  static const List<MachineryPpmPart> _singleDiscParts = [
    MachineryPpmPart('Scrubbing brush'),
    MachineryPpmPart('Pad holder'),
    MachineryPpmPart('Power cable'),
    MachineryPpmPart('Plug top'),
    MachineryPpmPart('Motor noise level'),
    MachineryPpmPart('Belt condition'),
    MachineryPpmPart('DPDST switch condition'),
    MachineryPpmPart('Up down rod condition'),
    MachineryPpmPart('Wheel condition'),
    MachineryPpmPart('Water release lock set condition'),
  ];

  static const List<MachineryPpmPart> _vacuumCleanerParts = [
    MachineryPpmPart('Filter bag'),
    MachineryPpmPart('Power cable'),
    MachineryPpmPart('Plug top'),
    MachineryPpmPart('Wheel'),
    MachineryPpmPart('Suction hose'),
    MachineryPpmPart('Long connector'),
    MachineryPpmPart('Short connector'),
    MachineryPpmPart('Motor noise'),
    MachineryPpmPart('Square connector'),
    MachineryPpmPart('SS pipe set'),
    MachineryPpmPart('Wet tool'),
    MachineryPpmPart('Dry tool'),
    MachineryPpmPart('Round brush'),
    MachineryPpmPart('Creve tool'),
  ];

  static String slugFor(MachineryItemModel machine) {
    final fromName = machine.name
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (fromName.isNotEmpty) return fromName;
    final fromCode = machine.code.trim().toLowerCase();
    return fromCode.isNotEmpty ? fromCode : 'machine';
  }

  static List<MachineryPpmPart> partsFor(MachineryItemModel machine) {
    if (machine.checklist.isNotEmpty) {
      return machine.checklist.map(MachineryPpmPart.new).toList();
    }
    final code = machine.code.trim().toUpperCase();
    if (code.isNotEmpty && _byCode.containsKey(code)) {
      return _byCode[code]!;
    }
    final slug = slugFor(machine);
    if (_bySlug.containsKey(slug)) return _bySlug[slug]!;
    // Unknown machine without API checklist — keep visit completable.
    return [MachineryPpmPart(machine.name.isNotEmpty ? machine.name : 'Condition')];
  }

  /// Web key: `single-disc#1:0`
  static String answerKey({
    required MachineryItemModel machine,
    required int unitNumber,
    required int partIndex,
  }) {
    return '${slugFor(machine)}#$unitNumber:$partIndex';
  }

  /// Web title: `Single Disc · Unit 1 · Scrubbing brush`
  static String answerTitle({
    required MachineryItemModel machine,
    required int unitNumber,
    required MachineryPpmPart part,
  }) {
    final name = machine.name.trim().isNotEmpty ? machine.name.trim() : 'Machine';
    return '$name · Unit $unitNumber · ${part.label}';
  }

  static int unitCount(MachineryItemModel machine) {
    final q = machine.quantity;
    return q > 0 ? q : 1;
  }

  static int totalChecklistItems(List<MachineryItemModel> machines) {
    var total = 0;
    for (final m in machines) {
      total += unitCount(m) * partsFor(m).length;
    }
    return total;
  }

  static List<({
    String key,
    String title,
    MachineryItemModel machine,
    int unitNumber,
    int partIndex,
    MachineryPpmPart part,
  })> expandAll(List<MachineryItemModel> machines) {
    final rows = <({
      String key,
      String title,
      MachineryItemModel machine,
      int unitNumber,
      int partIndex,
      MachineryPpmPart part,
    })>[];
    for (final m in machines) {
      final parts = partsFor(m);
      final units = unitCount(m);
      for (var u = 1; u <= units; u++) {
        for (var i = 0; i < parts.length; i++) {
          rows.add((
            key: answerKey(machine: m, unitNumber: u, partIndex: i),
            title: answerTitle(machine: m, unitNumber: u, part: parts[i]),
            machine: m,
            unitNumber: u,
            partIndex: i,
            part: parts[i],
          ));
        }
      }
    }
    return rows;
  }
}
