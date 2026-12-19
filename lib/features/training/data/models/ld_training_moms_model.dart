import 'ld_training_site_model.dart';

/// One site row from GET `/ld-training/moms`.
class LdTrainingMomSiteItem {
  final String siteId;
  final String siteName;
  final String siteCode;
  final String siteCity;
  final String clientName;
  final int pending;
  final int completed;
  final List<LdTrainingMomRecord> moms;

  const LdTrainingMomSiteItem({
    required this.siteId,
    this.siteName = '',
    this.siteCode = '',
    this.siteCity = '',
    this.clientName = '',
    this.pending = 0,
    this.completed = 0,
    this.moms = const [],
  });

  String get subtitle {
    final parts = [
      siteCode,
      siteCity,
      clientName,
    ].map((e) => e.trim()).where((e) => e.isNotEmpty);
    return parts.isEmpty ? '-' : parts.join(' · ');
  }

  factory LdTrainingMomSiteItem.fromJson(Map<String, dynamic> json) {
    final moms = <LdTrainingMomRecord>[];
    final rawMoms = json['moms'];
    if (rawMoms is List) {
      for (final item in rawMoms) {
        if (item is Map) {
          moms.add(
            LdTrainingMomRecord.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    return LdTrainingMomSiteItem(
      siteId: json['siteId']?.toString() ?? '',
      siteName: json['siteName']?.toString() ?? '',
      siteCode: json['siteCode']?.toString() ?? '',
      siteCity: json['siteCity']?.toString() ?? '',
      clientName: json['clientName']?.toString() ?? '',
      pending: _asInt(json['pending']),
      completed: _asInt(json['completed']),
      moms: moms,
    );
  }

  static int _asInt(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }
}

/// Flattened completed MOM row for the Completed tab.
class LdTrainingCompletedMomRow {
  final LdTrainingMomRecord mom;
  final String siteId;
  final String siteName;
  final String siteCode;
  final String clientName;

  const LdTrainingCompletedMomRow({
    required this.mom,
    required this.siteId,
    required this.siteName,
    this.siteCode = '',
    this.clientName = '',
  });

  String get subtitle {
    final parts = [siteCode, clientName]
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty);
    return parts.isEmpty ? '-' : parts.join(' · ');
  }
}

/// GET `/ld-training/moms` — L&D MOM & Email list.
class LdTrainingMomsResponse {
  final int pending;
  final int completed;
  final List<LdTrainingMomSiteItem> items;

  const LdTrainingMomsResponse({
    this.pending = 0,
    this.completed = 0,
    this.items = const [],
  });

  List<LdTrainingMomSiteItem> get pendingSites =>
      items.where((item) => item.pending > 0).toList();

  List<LdTrainingCompletedMomRow> get completedRows {
    final rows = <LdTrainingCompletedMomRow>[];
    for (final item in items.where((item) => item.completed > 0)) {
      for (final mom in item.moms) {
        rows.add(
          LdTrainingCompletedMomRow(
            mom: mom,
            siteId: item.siteId,
            siteName: item.siteName,
            siteCode: item.siteCode,
            clientName: item.clientName,
          ),
        );
      }
    }
    rows.sort((a, b) => b.mom.sentAt.compareTo(a.mom.sentAt));
    return rows;
  }

  factory LdTrainingMomsResponse.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] ?? json['data'];
    final items = <LdTrainingMomSiteItem>[];
    if (rawItems is List) {
      for (final item in rawItems) {
        if (item is Map) {
          items.add(
            LdTrainingMomSiteItem.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    return LdTrainingMomsResponse(
      pending: LdTrainingMomSiteItem._asInt(json['pending']),
      completed: LdTrainingMomSiteItem._asInt(json['completed']),
      items: items,
    );
  }
}
