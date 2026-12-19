import 'package:flutter/foundation.dart';

import '../models/area_status.dart';
import '../models/auth_models.dart';
import '../models/production_models.dart';
import 'cloud_api_client.dart';

class AreaManagementService extends ChangeNotifier {
  AreaManagementService({
    required AuthSession session,
    CloudApiClient? api,
  })  : _session = session,
        _api = api ?? CloudApiClient();

  AuthSession _session;
  final CloudApiClient _api;

  List<AreaRecord> areas = [];
  AreaSummaryStats summary = const AreaSummaryStats(
    total: 0,
    active: 0,
    maintenance: 0,
    disabled: 0,
    totalBoxes: 0,
  );

  bool loading = false;
  String? error;
  String search = '';
  AreaStatusFilter statusFilter = AreaStatusFilter.all;
  int page = 0;
  static const int pageSize = 8;

  int _generation = 0;
  bool _disposed = false;

  bool _canView(AreaRecord area) {
    if (!_session.allAreasSelected) return area.id == farmId;
    // The API returns the owner's authorized areas, including newly created ones.
    return _session.isFarmOwner || _session.farms.any((f) => f.id == area.id);
  }

  bool get allAreasMode => _session.allAreasSelected;
  AuthSession get session => _session;
  String get farmId => _session.selectedFarm.id;
  String get token => _session.token;

  void updateSession(AuthSession session) {
    ++_generation;
    _session = session;
    loading = false;
    error = null;
    search = '';
    statusFilter = AreaStatusFilter.all;
    areas = [];
    summary = const AreaSummaryStats(
      total: 0,
      active: 0,
      maintenance: 0,
      disabled: 0,
      totalBoxes: 0,
    );
    page = 0;
    notifyListeners();
  }

  void setSearch(String value) {
    search = value;
    page = 0;
    notifyListeners();
  }

  void setStatusFilter(AreaStatusFilter filter) {
    statusFilter = filter;
    page = 0;
    notifyListeners();
  }

  void setPage(int value) {
    page = value;
    notifyListeners();
  }

  List<AreaRecord> get filteredAreas {
    var list = areas;
    final q = search.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list
          .where((a) =>
              a.areaCode.toLowerCase().contains(q) ||
              a.areaName.toLowerCase().contains(q) ||
              (a.description?.toLowerCase().contains(q) ?? false))
          .toList();
    }
    final status = statusFilter.apiValue;
    if (status.isNotEmpty) {
      list = list.where((a) => a.status == status).toList();
    }
    return list;
  }

  int get totalPages {
    final n = filteredAreas.length;
    if (n == 0) return 1;
    return (n + pageSize - 1) ~/ pageSize;
  }

  List<AreaRecord> get pagedAreas {
    final list = filteredAreas;
    if (list.isEmpty) return [];
    final safePage = page.clamp(0, totalPages - 1);
    final start = safePage * pageSize;
    final end = (start + pageSize).clamp(0, list.length);
    return list.sublist(start, end);
  }

  Future<void> load() async {
    if (_disposed) return;
    final generation = ++_generation;
    bool current() => !_disposed && generation == _generation;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final result = await _api.fetchAreasWithSummary(token, '');
      if (!current()) return;
      areas = result.areas.where(_canView).toList();
      summary = AreaSummaryStats(
        total: areas.length,
        active: areas.where((a) => a.status == 'active').length,
        maintenance: areas
            .where((a) => a.status == 'maintenance' || a.status == 'suspended')
            .length,
        disabled: areas
            .where((a) => a.status == 'disabled' || a.status == 'closed')
            .length,
        totalBoxes: areas.fold<int>(0, (sum, a) => sum + a.boxCount),
      );
      page = page.clamp(0, totalPages - 1);
    } catch (e) {
      if (!current()) return;
      areas = [];
      summary = const AreaSummaryStats(
          total: 0, active: 0, maintenance: 0, disabled: 0, totalBoxes: 0);
      error = e is CloudApiException ? e.message : '$e';
    } finally {
      if (current()) {
        loading = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    super.dispose();
  }

  Future<String> fetchNextAreaCode() => _api.fetchNextAreaCode(token, farmId);

  Future<AreaRecord> createArea({
    required String areaName,
    String? description,
    String status = 'active',
    String? location,
    String? address,
    DateTime? establishedAt,
    double? latitude,
    double? longitude,
  }) async {
    if (!_session.isFarmOwner) {
      throw CloudApiException(
          'Cấu trúc khu nuôi do Farm Admin quản lý trên Web.');
    }
    final a = await _api.createArea(
      token,
      farmId,
      areaName: areaName,
      description: description,
      status: status,
      location: location,
      address: address,
      establishedAt: establishedAt,
      latitude: latitude,
      longitude: longitude,
    );
    await load();
    return a;
  }

  Future<AreaRecord> updateArea(
    AreaRecord item, {
    required String areaName,
    String? description,
    required String status,
    String? location,
    String? address,
    DateTime? establishedAt,
    double? latitude,
    double? longitude,
  }) async {
    if (!_session.isFarmOwner || !_canView(item)) {
      throw CloudApiException(
          'Cấu trúc khu nuôi do Farm Admin quản lý trên Web.');
    }
    final a = await _api.updateArea(
      token,
      item.id,
      areaCode: item.areaCode,
      areaName: areaName,
      description: description,
      status: status,
      location: location,
      address: address,
      establishedAt: establishedAt,
      latitude: latitude,
      longitude: longitude,
    );
    await load();
    return a;
  }

  Future<void> deleteArea(AreaRecord item, {bool cascade = false}) async {
    if (!_session.isFarmOwner || !_canView(item)) {
      throw CloudApiException(
          'Cấu trúc khu nuôi do Farm Admin quản lý trên Web.');
    }
    await _api.deleteArea(token, item.id, cascade: cascade);
    await load();
  }

  Future<({AreaRecord detail, List<RowRecord> rows, List<BoxRecord> boxes})>
      loadAreaDetail(String areaId) {
    if (!areas.any((a) => a.id == areaId && _canView(a))) {
      throw CloudApiException('Bạn không có quyền xem khu này.');
    }
    return _api.fetchAreaDetail(token, areaId);
  }
}
