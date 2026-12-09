import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/network/dio_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/connected_nodes_loader.dart';

/// Training module MOM — GET /api/ld-training/module-moms
class TrainingModuleMomPage extends StatefulWidget {
  const TrainingModuleMomPage({super.key});

  @override
  State<TrainingModuleMomPage> createState() => _TrainingModuleMomPageState();
}

class _TrainingModuleMomPageState extends State<TrainingModuleMomPage> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _observationMoms = const [];
  List<Map<String, dynamic>> _reportMoms = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await DioClient.instance.get('/ld-training/module-moms');
      final data = res.data;
      final obs = <Map<String, dynamic>>[];
      final reports = <Map<String, dynamic>>[];
      if (data is Map) {
        if (data['observationMoms'] is List) {
          for (final item in data['observationMoms'] as List) {
            if (item is Map) obs.add(Map<String, dynamic>.from(item));
          }
        }
        if (data['reportMoms'] is List) {
          for (final item in data['reportMoms'] as List) {
            if (item is Map) reports.add(Map<String, dynamic>.from(item));
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _observationMoms = obs;
        _reportMoms = reports;
        _loading = false;
      });
    } on DioException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message ?? 'Failed to load training MOM';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = _observationMoms.length + _reportMoms.length;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
            children: [
              Text(
                'Training MOM',
                style: GoogleFonts.outfit(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppColors.secondary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Observation and report minutes for L&D training.',
                style: GoogleFonts.outfit(
                  fontSize: 13,
                  color: const Color(0xFF64748B),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _CountTile(
                      label: 'Observation MOM',
                      count: _observationMoms.length,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _CountTile(
                      label: 'Report MOM',
                      count: _reportMoms.length,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.only(top: 80),
                  child: ConnectedNodesLoader(
                    message: 'Loading MOM...',
                    fullScreen: false,
                  ),
                )
              else if (_error != null)
                _Empty(
                  title: 'Unable to load',
                  subtitle: _error ?? 'Something went wrong',
                )
              else if (total == 0)
                const _Empty(
                  title: 'No Training MOM Yet',
                  subtitle:
                      'Observation and report MOM items will show here when available.',
                )
              else ...[
                if (_observationMoms.isNotEmpty) ...[
                  Text(
                    'Observation MOMs',
                    style: GoogleFonts.outfit(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: AppColors.secondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ..._observationMoms.map(_itemCard),
                  const SizedBox(height: 16),
                ],
                if (_reportMoms.isNotEmpty) ...[
                  Text(
                    'Report MOMs',
                    style: GoogleFonts.outfit(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: AppColors.secondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ..._reportMoms.map(_itemCard),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _itemCard(Map<String, dynamic> item) {
    final title = item['title']?.toString() ??
        item['subject']?.toString() ??
        item['siteName']?.toString() ??
        'MOM';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Text(
        title,
        style: GoogleFonts.outfit(
          fontWeight: FontWeight.w600,
          fontSize: 13.5,
          color: AppColors.secondary,
        ),
      ),
    );
  }
}

class _CountTile extends StatelessWidget {
  final String label;
  final int count;

  const _CountTile({required this.label, required this.count});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$count',
            style: GoogleFonts.outfit(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppColors.secondary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: GoogleFonts.outfit(
              fontSize: 12,
              color: const Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final String title;
  final String subtitle;

  const _Empty({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 40),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          const Icon(Icons.mail_outline_rounded, size: 42, color: Color(0xFF94A3B8)),
          const SizedBox(height: 12),
          Text(
            title,
            style: GoogleFonts.outfit(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.secondary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: GoogleFonts.outfit(
              fontSize: 13,
              color: const Color(0xFF64748B),
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}
