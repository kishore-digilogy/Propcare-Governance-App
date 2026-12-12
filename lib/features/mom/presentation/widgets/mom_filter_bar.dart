import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/models/meta_model.dart';
import '../../../../core/services/meta_service.dart';
import '../../../../core/widgets/custom_dropdown_button2.dart';
import '../../data/models/mom_activity_model.dart';
import '../../data/models/mom_by_site_model.dart';
import '../bloc/mom_state.dart';

const Color _kOrange = Color(0xFFEA580C);
const Color _kOrangeLight = Color(0xFFFFF7ED);
const Color _kDarkText = Color(0xFF0F172A);
const Color _kSlate = Color(0xFF64748B);
const Color _kBorder = Color(0xFFCBD5E1);

class MomFilterSelection {
  final String? zoneId;
  final String? clusterId;
  final String? siteId;
  final String? datePreset;
  final String? fromDate;
  final String? toDate;

  const MomFilterSelection({
    this.zoneId,
    this.clusterId,
    this.siteId,
    this.datePreset,
    this.fromDate,
    this.toDate,
  });
}

class _MomSiteEntry {
  final String id;
  final String name;
  final String? zoneId;
  final String? zoneName;
  final String? clusterId;
  final String? clusterName;

  const _MomSiteEntry({
    required this.id,
    required this.name,
    this.zoneId,
    this.zoneName,
    this.clusterId,
    this.clusterName,
  });
}

class _MomFilterCatalog {
  final List<_MomSiteEntry> sites;
  final Map<String, String> zoneNamesById;
  final Map<String, ({String name, String? zoneId})> clustersById;

  const _MomFilterCatalog({
    required this.sites,
    required this.zoneNamesById,
    required this.clustersById,
  });

  factory _MomFilterCatalog.fromSources({
    required List<MomActivityModel> activities,
    required List<MomSiteItemModel> fallbackSites,
    required MetaDataModel meta,
  }) {
    final metaSitesById = <String, MetaSiteModel>{
      for (final s in meta.sites)
        if (s.id.isNotEmpty) s.id: s,
    };
    final zoneIdByName = <String, String>{
      for (final z in meta.zones)
        if (z.id.isNotEmpty && z.name.trim().isNotEmpty)
          z.name.trim().toLowerCase(): z.id,
    };
    final zoneNameById = <String, String>{
      for (final z in meta.zones)
        if (z.id.isNotEmpty && z.name.trim().isNotEmpty) z.id: z.name.trim(),
    };
    final clusterByName = <String, MetaUnitModel>{
      for (final c in meta.clusters)
        if (c.id.isNotEmpty && c.name.trim().isNotEmpty)
          c.name.trim().toLowerCase(): c,
    };
    final clusterById = <String, MetaUnitModel>{
      for (final c in meta.clusters)
        if (c.id.isNotEmpty) c.id: c,
    };

    final siteMap = <String, _MomSiteEntry>{};
    final relevantZones = <String, String>{};
    final relevantClusters = <String, ({String name, String? zoneId})>{};

    void recordSite({
      required String id,
      required String name,
      String? rawZoneId,
      String? rawZoneName,
      String? rawClusterId,
      String? rawClusterName,
    }) {
      if (id.isEmpty || name.trim().isEmpty) return;
      final metaSite = metaSitesById[id];

      final resolvedZoneName = (rawZoneName?.trim().isNotEmpty ?? false)
          ? rawZoneName!.trim()
          : (metaSite?.zoneName?.trim().isNotEmpty ?? false)
              ? metaSite!.zoneName!.trim()
              : (rawZoneId != null ? zoneNameById[rawZoneId] : null);

      String? resolvedZoneId =
          (rawZoneId?.trim().isNotEmpty ?? false) ? rawZoneId!.trim() : metaSite?.zoneId;
      if ((resolvedZoneId == null || resolvedZoneId.isEmpty) &&
          resolvedZoneName != null &&
          resolvedZoneName.isNotEmpty) {
        resolvedZoneId = zoneIdByName[resolvedZoneName.toLowerCase()];
      }

      final resolvedClusterName = (rawClusterName?.trim().isNotEmpty ?? false)
          ? rawClusterName!.trim()
          : (metaSite?.clusterName?.trim().isNotEmpty ?? false)
              ? metaSite!.clusterName!.trim()
              : null;

      String? resolvedClusterId = (rawClusterId?.trim().isNotEmpty ?? false)
          ? rawClusterId!.trim()
          : metaSite?.clusterId;
      if ((resolvedClusterId == null || resolvedClusterId.isEmpty) &&
          resolvedClusterName != null &&
          resolvedClusterName.isNotEmpty) {
        resolvedClusterId = clusterByName[resolvedClusterName.toLowerCase()]?.id;
      }

      final clusterUnit =
          resolvedClusterId != null ? clusterById[resolvedClusterId] : null;
      final effectiveZoneId = resolvedZoneId ??
          clusterUnit?.zoneId ??
          clusterUnit?.parentId;

      if (effectiveZoneId != null &&
          effectiveZoneId.isNotEmpty &&
          resolvedZoneName != null &&
          resolvedZoneName.isNotEmpty) {
        relevantZones[effectiveZoneId] = resolvedZoneName;
      }
      if (resolvedClusterId != null &&
          resolvedClusterId.isNotEmpty &&
          resolvedClusterName != null &&
          resolvedClusterName.isNotEmpty) {
        relevantClusters[resolvedClusterId] = (
          name: resolvedClusterName,
          zoneId: effectiveZoneId,
        );
      }

      siteMap.putIfAbsent(
        id,
        () => _MomSiteEntry(
          id: id,
          name: name.trim(),
          zoneId: effectiveZoneId,
          zoneName: resolvedZoneName,
          clusterId: resolvedClusterId,
          clusterName: resolvedClusterName,
        ),
      );
    }

    for (final act in activities) {
      recordSite(
        id: act.siteId,
        name: act.siteName,
        rawZoneId: act.zoneId,
        rawZoneName: act.zoneName,
        rawClusterId: act.clusterId,
        rawClusterName: act.clusterName,
      );
    }

    if (siteMap.isEmpty) {
      for (final s in fallbackSites) {
        recordSite(
          id: s.siteId,
          name: s.siteName,
          rawZoneName: s.zoneName,
          rawClusterName: s.clusterName,
        );
      }
    }

    final sortedSites = siteMap.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    return _MomFilterCatalog(
      sites: sortedSites,
      zoneNamesById: relevantZones,
      clustersById: relevantClusters,
    );
  }
}

/// Compact filter trigger button placed inline next to the search box.
class MomFilterButton extends StatelessWidget {
  final int activeCount;
  final VoidCallback onTap;

  const MomFilterButton({
    super.key,
    required this.activeCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isActive = activeCount > 0;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: isActive ? _kOrangeLight : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isActive ? _kOrange : const Color(0xFFCBD5E1),
              width: isActive ? 1.3 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.tune_rounded,
                size: 18,
                color: isActive ? _kOrange : const Color(0xFF334155),
              ),
              const SizedBox(width: 6),
              Text(
                'Filter',
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: isActive ? _kOrange : const Color(0xFF334155),
                ),
              ),
              if (isActive) ...[
                const SizedBox(width: 6),
                Container(
                  constraints: const BoxConstraints(minWidth: 20),
                  height: 20,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _kOrange,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$activeCount',
                    style: GoogleFonts.outfit(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      height: 1.0,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact summary chips displayed only when MOM filters are active.
class MomActiveFiltersStrip extends StatelessWidget {
  final MomLoaded state;
  final VoidCallback onClearAll;

  const MomActiveFiltersStrip({
    super.key,
    required this.state,
    required this.onClearAll,
  });

  String _formatShortDate(String apiDate) {
    final dt = DateTime.tryParse(apiDate);
    if (dt == null) return apiDate;
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${dt.day.toString().padLeft(2, '0')} ${months[dt.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    if (!state.hasActiveFilters) return const SizedBox.shrink();

    final catalog = _MomFilterCatalog.fromSources(
      activities: state.filterSourceActivities,
      fallbackSites: state.data.items,
      meta: MetaService.instance.meta,
    );

    final chips = <String>[];
    if (state.selectedZoneId != null && state.selectedZoneId!.isNotEmpty) {
      final name = catalog.zoneNamesById[state.selectedZoneId!] ??
          MetaService.instance.meta.getZoneName(state.selectedZoneId);
      chips.add(name != '—' ? 'Zone: $name' : 'Zone');
    }
    if (state.selectedClusterId != null && state.selectedClusterId!.isNotEmpty) {
      final name = catalog.clustersById[state.selectedClusterId!]?.name ??
          MetaService.instance.meta.getClusterName(state.selectedClusterId);
      chips.add(name != '—' ? 'Cluster: $name' : 'Cluster');
    }
    if (state.selectedSiteId != null && state.selectedSiteId!.isNotEmpty) {
      final match = catalog.sites
          .where((s) => s.id == state.selectedSiteId)
          .firstOrNull;
      final name = match?.name ?? MetaService.instance.meta.getSiteName(state.selectedSiteId!);
      chips.add('Site: $name');
    }
    if ((state.fromDate != null && state.fromDate!.isNotEmpty) ||
        (state.toDate != null && state.toDate!.isNotEmpty)) {
      final from = state.fromDate != null ? _formatShortDate(state.fromDate!) : '...';
      final to = state.toDate != null ? _formatShortDate(state.toDate!) : '...';
      chips.add('$from – $to');
    }

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final label in chips)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: _kOrangeLight,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFFDBA74)),
              ),
              child: Text(
                label,
                style: GoogleFonts.outfit(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFC2410C),
                ),
              ),
            ),
          InkWell(
            onTap: onClearAll,
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.close_rounded, size: 13, color: _kSlate),
                  const SizedBox(width: 4),
                  Text(
                    'Clear',
                    style: GoogleFonts.outfit(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: _kSlate,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens a clean bottom sheet for MOM filters (Zone, Cluster, Site from current list, Dates).
Future<void> showMomFilterBottomSheet({
  required BuildContext context,
  required MomLoaded state,
  required ValueChanged<MomFilterSelection> onApply,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _MomFilterSheetContent(
      initialZoneId: state.selectedZoneId,
      initialClusterId: state.selectedClusterId,
      initialSiteId: state.selectedSiteId,
      initialDatePreset: state.selectedDatePreset,
      initialFromDate: state.fromDate,
      initialToDate: state.toDate,
      sourceActivities: state.filterSourceActivities,
      fallbackSites: state.data.items,
      onApply: onApply,
    ),
  );
}

class _MomFilterSheetContent extends StatefulWidget {
  final String? initialZoneId;
  final String? initialClusterId;
  final String? initialSiteId;
  final String? initialDatePreset;
  final String? initialFromDate;
  final String? initialToDate;
  final List<MomActivityModel> sourceActivities;
  final List<MomSiteItemModel> fallbackSites;
  final ValueChanged<MomFilterSelection> onApply;

  const _MomFilterSheetContent({
    this.initialZoneId,
    this.initialClusterId,
    this.initialSiteId,
    this.initialDatePreset,
    this.initialFromDate,
    this.initialToDate,
    required this.sourceActivities,
    required this.fallbackSites,
    required this.onApply,
  });

  @override
  State<_MomFilterSheetContent> createState() => _MomFilterSheetContentState();
}

class _MomFilterSheetContentState extends State<_MomFilterSheetContent> {
  late String? _draftZoneId;
  late String? _draftClusterId;
  late String? _draftSiteId;
  late String? _draftDatePreset;
  late String? _draftFromDate;
  late String? _draftToDate;
  late MetaDataModel _meta;

  @override
  void initState() {
    super.initState();
    _draftZoneId = widget.initialZoneId;
    _draftClusterId = widget.initialClusterId;
    _draftSiteId = widget.initialSiteId;
    _draftDatePreset = widget.initialDatePreset;
    _draftFromDate = widget.initialFromDate;
    _draftToDate = widget.initialToDate;
    _meta = MetaService.instance.meta;
    if (_meta.zones.isEmpty || _meta.sites.isEmpty) {
      MetaService.instance.fetchMetadata().then((loaded) {
        if (!mounted) return;
        setState(() => _meta = loaded);
      });
    }
  }

  String _toApiDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String _formatDisplayDate(String apiDate) {
    final dt = DateTime.tryParse(apiDate);
    if (dt == null) return apiDate;
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final d = dt.day.toString().padLeft(2, '0');
    return '$d ${months[dt.month - 1]} ${dt.year}';
  }

  void _applyDatePreset(String? preset) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    setState(() {
      _draftDatePreset = preset;
      switch (preset) {
        case null:
        case 'all':
          _draftFromDate = null;
          _draftToDate = null;
          break;
        case 'today':
          final s = _toApiDate(today);
          _draftFromDate = s;
          _draftToDate = s;
          break;
        case 'this_week':
          final monday = today.subtract(Duration(days: today.weekday - 1));
          final sunday = monday.add(const Duration(days: 6));
          _draftFromDate = _toApiDate(monday);
          _draftToDate = _toApiDate(sunday);
          break;
        case 'last_7':
          _draftFromDate = _toApiDate(today.subtract(const Duration(days: 6)));
          _draftToDate = _toApiDate(today);
          break;
        case 'this_month':
          final firstDay = DateTime(today.year, today.month, 1);
          final lastDay = DateTime(today.year, today.month + 1, 0);
          _draftFromDate = _toApiDate(firstDay);
          _draftToDate = _toApiDate(lastDay);
          break;
        case 'last_30':
          _draftFromDate = _toApiDate(today.subtract(const Duration(days: 29)));
          _draftToDate = _toApiDate(today);
          break;
        case 'custom':
          break;
      }
    });
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final fromParsed = DateTime.tryParse(_draftFromDate ?? '');
    final toParsed = DateTime.tryParse(_draftToDate ?? '');
    final absoluteFirst = DateTime(2020, 1, 1);
    final absoluteLast = DateTime(2035, 12, 31);

    final firstDate =
        (!isFrom && fromParsed != null) ? fromParsed : absoluteFirst;
    final rawInitial = isFrom
        ? (fromParsed ?? DateTime.now())
        : (toParsed ?? fromParsed ?? DateTime.now());
    final initialDate = rawInitial.isBefore(firstDate)
        ? firstDate
        : (rawInitial.isAfter(absoluteLast) ? absoluteLast : rawInitial);

    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: absoluteLast,
      builder: (ctx, child) {
        return Theme(
          data: Theme.of(ctx).copyWith(
            colorScheme: const ColorScheme.light(
              primary: _kOrange,
              onPrimary: Colors.white,
              surface: Colors.white,
              onSurface: _kDarkText,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked == null || !mounted) return;
    final apiDate = _toApiDate(picked);
    setState(() {
      if (isFrom) {
        _draftFromDate = apiDate;
        if (toParsed != null && picked.isAfter(toParsed)) {
          _draftToDate = apiDate;
        }
      } else {
        _draftToDate = apiDate;
      }
      _draftDatePreset = 'custom';
    });
  }

  Widget _fieldLabel(String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        label,
        style: GoogleFonts.outfit(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF475569),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final catalog = _MomFilterCatalog.fromSources(
      activities: widget.sourceActivities,
      fallbackSites: widget.fallbackSites,
      meta: _meta,
    );

    // Zone options: only zones relevant to the current MOM list (fallback to meta if list has no zone mappings yet).
    final zoneEntries = catalog.zoneNamesById.isNotEmpty
        ? catalog.zoneNamesById.entries.toList()
        : _meta.zones
            .map((z) => MapEntry(z.id, z.name))
            .toList();
    zoneEntries.sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));
    final zoneOptions = <DropdownItemOption<String?>>[
      const DropdownItemOption(value: null, label: 'All Zones'),
      ...zoneEntries.map((e) => DropdownItemOption(value: e.key, label: e.value)),
    ];

    // Cluster options: only clusters relevant to the current MOM list & selected zone.
    final clusterEntries = (catalog.clustersById.isNotEmpty
            ? catalog.clustersById.entries
                .where((e) =>
                    _draftZoneId == null ||
                    _draftZoneId!.isEmpty ||
                    e.value.zoneId == _draftZoneId)
                .map((e) => MapEntry(e.key, e.value.name))
            : _meta
                .clustersForZone(_draftZoneId)
                .map((c) => MapEntry(c.id, c.name)))
        .toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));
    final clusterOptions = <DropdownItemOption<String?>>[
      const DropdownItemOption(value: null, label: 'All Clusters'),
      ...clusterEntries
          .map((e) => DropdownItemOption(value: e.key, label: e.value)),
    ];

    // Site options: strictly scoped to sites present in the current MOM list (narrowed by Zone/Cluster).
    final selectedZoneName = _draftZoneId != null
        ? (catalog.zoneNamesById[_draftZoneId!] ?? _meta.getZoneName(_draftZoneId))
        : null;
    final selectedClusterName = _draftClusterId != null
        ? (catalog.clustersById[_draftClusterId!]?.name ??
            _meta.getClusterName(_draftClusterId))
        : null;

    final filteredSites = catalog.sites.where((s) {
      if (_draftClusterId != null && _draftClusterId!.isNotEmpty) {
        if (s.clusterId != null && s.clusterId!.isNotEmpty) {
          return s.clusterId == _draftClusterId;
        }
        if (selectedClusterName != null && s.clusterName != null) {
          return s.clusterName!.toLowerCase() ==
              selectedClusterName.toLowerCase();
        }
        return false;
      }
      if (_draftZoneId != null && _draftZoneId!.isNotEmpty) {
        if (s.zoneId != null && s.zoneId!.isNotEmpty) {
          return s.zoneId == _draftZoneId;
        }
        if (selectedZoneName != null && s.zoneName != null) {
          return s.zoneName!.toLowerCase() == selectedZoneName.toLowerCase();
        }
        return false;
      }
      return true;
    }).toList();

    final siteOptions = <DropdownItemOption<String?>>[
      const DropdownItemOption(value: null, label: 'All Sites'),
      ...filteredSites.map((s) => DropdownItemOption(value: s.id, label: s.name)),
    ];

    const datePresetOptions = <DropdownItemOption<String?>>[
      DropdownItemOption(value: null, label: 'All Dates'),
      DropdownItemOption(value: 'today', label: 'Today'),
      DropdownItemOption(value: 'this_week', label: 'This Week'),
      DropdownItemOption(value: 'last_7', label: 'Last 7 Days'),
      DropdownItemOption(value: 'this_month', label: 'This Month'),
      DropdownItemOption(value: 'last_30', label: 'Last 30 Days'),
      DropdownItemOption(value: 'custom', label: 'Custom Range'),
    ];

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFCBD5E1),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    const Icon(Icons.tune_rounded, size: 20, color: _kOrange),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Filter MOM Visits',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.outfit(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: _kDarkText,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded, size: 20),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _fieldLabel('Zone'),
                  CustomDropdownButton2<String?>(
                    selectedValue: _draftZoneId,
                    options: zoneOptions,
                    placeholder: 'All Zones',
                    buttonHeight: 42,
                    maxHeight: 260,
                    enableSearch: zoneOptions.length > 6,
                    searchHint: 'Search zone...',
                    onSelect: (val) {
                      setState(() {
                        _draftZoneId = val;
                        _draftClusterId = null;
                        _draftSiteId = null;
                      });
                    },
                  ),
                  const SizedBox(height: 14),
                  _fieldLabel('Cluster'),
                  CustomDropdownButton2<String?>(
                    selectedValue: _draftClusterId,
                    options: clusterOptions,
                    placeholder: 'All Clusters',
                    buttonHeight: 42,
                    maxHeight: 260,
                    enableSearch: clusterOptions.length > 6,
                    searchHint: 'Search cluster...',
                    onSelect: (val) {
                      setState(() {
                        _draftClusterId = val;
                        _draftSiteId = null;
                      });
                    },
                  ),
                  const SizedBox(height: 14),
                  _fieldLabel('Site'),
                  CustomDropdownButton2<String?>(
                    selectedValue: _draftSiteId,
                    options: siteOptions,
                    placeholder: 'All Sites',
                    buttonHeight: 42,
                    maxHeight: 260,
                    enableSearch: siteOptions.length > 6,
                    searchHint: 'Search site...',
                    onSelect: (val) {
                      setState(() => _draftSiteId = val);
                    },
                  ),
                  const SizedBox(height: 14),
                  _fieldLabel('Date Range'),
                  CustomDropdownButton2<String?>(
                    selectedValue: _draftDatePreset,
                    options: datePresetOptions,
                    placeholder: 'All Dates',
                    buttonHeight: 42,
                    maxHeight: 260,
                    enableSearch: false,
                    onSelect: _applyDatePreset,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _DatePickerBox(
                          placeholder: 'From Date',
                          value: _draftFromDate != null
                              ? _formatDisplayDate(_draftFromDate!)
                              : null,
                          onTap: () => _pickDate(isFrom: true),
                          onClear: _draftFromDate != null
                              ? () => setState(() {
                                    _draftFromDate = null;
                                    if (_draftToDate == null) {
                                      _draftDatePreset = null;
                                    }
                                  })
                              : null,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _DatePickerBox(
                          placeholder: 'To Date',
                          value: _draftToDate != null
                              ? _formatDisplayDate(_draftToDate!)
                              : null,
                          onTap: () => _pickDate(isFrom: false),
                          onClear: _draftToDate != null
                              ? () => setState(() {
                                    _draftToDate = null;
                                    if (_draftFromDate == null) {
                                      _draftDatePreset = null;
                                    }
                                  })
                              : null,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 46,
                  child: OutlinedButton(
                    onPressed: () {
                      Navigator.of(context).pop();
                      widget.onApply(const MomFilterSelection());
                    },
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFFE2E8F0)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      'Reset',
                      style: GoogleFonts.outfit(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: _kSlate,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: SizedBox(
                  height: 46,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.of(context).pop();
                      widget.onApply(
                        MomFilterSelection(
                          zoneId: _draftZoneId,
                          clusterId: _draftClusterId,
                          siteId: _draftSiteId,
                          datePreset: _draftDatePreset,
                          fromDate: _draftFromDate,
                          toDate: _draftToDate,
                        ),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _kOrange,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      'Apply',
                      style: GoogleFonts.outfit(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DatePickerBox extends StatelessWidget {
  final String placeholder;
  final String? value;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  const _DatePickerBox({
    required this.placeholder,
    required this.value,
    required this.onTap,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final hasValue = value != null && value!.isNotEmpty;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: hasValue ? _kOrangeLight : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: hasValue ? _kOrange : _kBorder,
            width: hasValue ? 1.2 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: _kOrangeLight,
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Icon(
                Icons.calendar_today_outlined,
                size: 13.5,
                color: _kOrange,
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                hasValue ? value! : placeholder,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.outfit(
                  fontSize: 12,
                  fontWeight: hasValue ? FontWeight.w600 : FontWeight.w500,
                  color: hasValue ? _kOrange : _kSlate,
                ),
              ),
            ),
            if (hasValue && onClear != null)
              GestureDetector(
                onTap: onClear,
                child: const Padding(
                  padding: EdgeInsets.only(left: 2),
                  child: Icon(
                    Icons.close_rounded,
                    size: 15,
                    color: _kOrange,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
