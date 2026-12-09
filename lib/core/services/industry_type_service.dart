import 'dart:developer' as developer;

import 'package:dio/dio.dart';

import '../models/industry_type_model.dart';
import '../network/dio_client.dart';

/// Shared cache for GET /api/industry-types — reusable across Sites, forms, etc.
class IndustryTypeService {
  IndustryTypeService._();
  static final IndustryTypeService instance = IndustryTypeService._();

  final Dio _dio = DioClient.instance;

  List<IndustryTypeModel> _items = const [];
  bool _isLoaded = false;
  Future<List<IndustryTypeModel>>? _pending;

  List<IndustryTypeModel> get items => _items;
  List<IndustryTypeModel> get activeItems =>
      _items.where((e) => e.active).toList(growable: false);
  bool get isLoaded => _isLoaded;

  String? nameForId(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final item in _items) {
      if (item.id == id) return item.name;
    }
    return null;
  }

  /// Loads industry types once (unless [forceRefresh]).
  Future<List<IndustryTypeModel>> fetch({bool forceRefresh = false}) {
    if (_isLoaded && !forceRefresh) {
      return Future.value(_items);
    }
    if (_pending != null) return _pending!;
    _pending = _doFetch();
    return _pending!;
  }

  Future<List<IndustryTypeModel>> _doFetch() async {
    try {
      developer.log('🌐 Fetching /api/industry-types...', name: 'IndustryTypeService');
      final response = await _dio.get('/industry-types');
      final list = <IndustryTypeModel>[];

      final data = response.data;
      if (data is Map && data['items'] is List) {
        for (final raw in data['items'] as List) {
          if (raw is Map) {
            list.add(IndustryTypeModel.fromJson(Map<String, dynamic>.from(raw)));
          }
        }
      } else if (data is List) {
        for (final raw in data) {
          if (raw is Map) {
            list.add(IndustryTypeModel.fromJson(Map<String, dynamic>.from(raw)));
          }
        }
      }

      _items = list;
      _isLoaded = true;
      developer.log(
        '✅ Industry types loaded: ${list.length}',
        name: 'IndustryTypeService',
      );
      return _items;
    } catch (e, stack) {
      developer.log(
        '❌ Failed to load industry types: $e',
        error: e,
        stackTrace: stack,
        name: 'IndustryTypeService',
      );
      return _items;
    } finally {
      _pending = null;
    }
  }
}
