import 'package:flutter/foundation.dart';

import '../models/auth_models.dart';
import '../models/farm_record.dart';
import '../models/production_models.dart';
import '../models/row_list_item.dart';
import '../models/row_status.dart';
import 'cloud_api_client.dart';

class RowSummaryStats {
  const RowSummaryStats({
    required this.total,
    required this.active,
    required this.suspended,
    required this.closed,
    required this.totalBoxes,
  });

  final int total;
  final int active;
  final int suspended;
  final int closed;
  final int totalBoxes;
}

class RowManagementService extends ChangeNotifier {
  RowManagementService({
    required AuthSession session,
    CloudApiClient? api,
  })  : _session = session,
        _api = api ?? CloudApiClient(),
        areaFilterId = _defaultAreaId(session);

  int _generation = 0;
  bool _disposed = false;
  AuthSession _session;
  final CloudApiClient _api;

  List<AreaRecord> areas = [];
  List<RowListItem> items = [];
  RowSummaryStats summary = const RowSummaryStats(
    total: 0,
    active: 0,
    suspended: 0,
    closed: 0,
    totalBoxes: 0,
  );

  bool loading = false;
  String? error;
  String search = '';
  String? areaFilterId;
  RowStatusFilter statusFilter = RowStatusFilter.all;
  int page = 0;

  /// 9 = 3 cột × 3 hàng ở grid desktop.
  static const int pageSize = 9;

  AuthSession get session => _session;
  String get token => _session.token;

  static String? _defaultAreaId(AuthSession session) {
    if (session.allAreasSelected || session.selectedFarm.id.isEmpty)
      return null;
    return session.selectedFarm.id;
  }

  void updateSession(AuthSession session) {
    ++_generation;
    _session = session;
    loading = false;
    error = null;
    search = '';
    statusFilter = RowStatusFilter.all;
    areas = [];
    items = [];
    summary = const RowSummaryStats(
      total: 0,
      active: 0,
      suspended: 0,
      closed: 0,
      totalBoxes: 0,
    );
    areaFilterId = _defaultAreaId(session);
    page = 0;
    notifyListeners();
  }

  void setSearch(String value) {
    search = value;
    page = 0;
    notifyListeners();
  }

  void setAreaFilter(String? areaId) {
    if (!_session.allAreasSelected && areaId != _defaultAreaId(_session))
      return;
    if (areaId != null && !_session.farms.any((f) => f.id == areaId)) return;
    if (areaFilterId == areaId) return;
    areaFilterId = areaId;
    page = 0;
    load();
  }

  void setStatusFilter(RowStatusFilter filter) {
    statusFilter = filter;
    page = 0;
    notifyListeners();
  }

  void setPage(int value) {
    page = value;
    notifyListeners();
  }

  List<RowListItem> get filteredItems {
    var list = items;
    final q = search.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list
          .where((r) =>
              r.rowCode.toLowerCase().contains(q) ||
              r.rowName.toLowerCase().contains(q) ||
              (r.row.location?.toLowerCase().contains(q) ?? false))
          .toList();
    }
    if (areaFilterId != null) {
      list = list.where((r) => r.areaId == areaFilterId).toList();
    }
    final status = statusFilter.farmStatus;
    if (status != null) {
      list = list.where((r) => r.status == status).toList();
    }
    return list;
  }

  int get totalPages {
    final n = filteredItems.length;
    if (n == 0) return 1;
    return (n + pageSize - 1) ~/ pageSize;
  }

  List<RowListItem> get pagedItems {
    final list = filteredItems;
    if (list.isEmpty) return [];
    final safePage = page.clamp(0, totalPages - 1);
    final start = safePage * pageSize;
    final end = (start + pageSize).clamp(0, list.length);
    return list.sublist(start, end);
  }

  Future<String> fetchNextCode() => _api.fetchNextDayCode(token);

  Future<({RowRecord row, List<BoxRecord> boxes})> fetchDetail(
      String rowId) async {
    final row = await _api.fetchRowById(token, rowId);
    final boxes = await _api.fetchBoxes(token, rowId);
    return (row: row, boxes: boxes);
  }

  Future<void> load() async {
    if (_disposed) return;
    final generation = ++_generation;
    final bearer = token;
    final requestedArea = areaFilterId;
    bool current() => !_disposed && generation == _generation;
    loading = true;
    error = null;
    areas = [];
    items = [];
    summary = const RowSummaryStats(
        total: 0, active: 0, suspended: 0, closed: 0, totalBoxes: 0);
    notifyListeners();
    try {
      final assigned =
          _session.farms.map((f) => f.id).where((id) => id.isNotEmpty).toSet();
      final visibleIds = _session.allAreasSelected
          ? assigned
          : {_session.selectedFarm.id}.intersection(assigned);
      if (requestedArea != null && !visibleIds.contains(requestedArea)) {
        throw CloudApiException('Bạn không có quyền xem khu này.');
      }
      final fetchedAreas = await _api.fetchAreas(bearer, '');
      if (!current()) return;
      final visibleAreas =
          fetchedAreas.where((a) => visibleIds.contains(a.id)).toList();
      final areaById = {for (final a in visibleAreas) a.id: a};
      final rows = await _api.fetchAllRows(bearer, areaId: requestedArea);
      if (!current()) return;
      final seen = <String>{};
      final mapped = rows
          .where((r) =>
              areaById.containsKey(r.areaId) &&
              (requestedArea == null || r.areaId == requestedArea) &&
              r.id.isNotEmpty &&
              seen.add(r.id))
          .map((r) =>
              RowListItem(row: r, areaCode: areaById[r.areaId]!.areaCode))
          .toList()
        ..sort((a, b) => a.rowCode.compareTo(b.rowCode));
      areas = visibleAreas;
      items = mapped;
      summary = RowSummaryStats(
        total: mapped.length,
        active: mapped.where((r) => r.status == FarmStatus.active).length,
        suspended: mapped.where((r) => r.status == FarmStatus.suspended).length,
        closed: mapped.where((r) => r.status == FarmStatus.closed).length,
        totalBoxes: mapped.fold(0, (s, r) => s + r.boxCount),
      );
    } catch (e) {
      if (!current()) return;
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

  Future<RowRecord> create({
    required String areaId,
    required String name,
    String? location,
    int capacity = 0,
    String? description,
    FarmStatus status = FarmStatus.active,
    int sortOrder = 1,
  }) async {
    if (!_session.isFarmOwner) {
      throw CloudApiException(
          'Cấu trúc khu nuôi do Farm Admin quản lý trên Web.');
    }
    final row = await _api.createRow(
      token,
      areaId,
      rowName: name,
      location: location,
      capacity: capacity,
      description: description,
      status: status,
      sortOrder: sortOrder,
    );
    await load();
    return row;
  }

  bool isNameTakenInArea(String areaId, String name, {String? excludeRowId}) {
    final n = name.trim().toLowerCase();
    if (n.isEmpty) return false;
    return items.any(
      (r) =>
          r.areaId == areaId &&
          r.rowName.trim().toLowerCase() == n &&
          r.rowId != excludeRowId,
    );
  }

  Future<List<BoxRecord>> createBoxesForRow({
    required String rowId,
    required int count,
    required String prefix,
  }) async {
    if (!_session.isFarmOwner) {
      throw CloudApiException(
          'Cấu trúc khu nuôi do Farm Admin quản lý trên Web.');
    }
    final cleaned = prefix.trim().replaceAll(RegExp(r'-+$'), '');
    final used = <String>{};
    try {
      final existing = await _api.fetchAllBoxes(token);
      used.addAll(existing.map((b) => b.boxCode.trim().toUpperCase()));
    } catch (_) {}

    final created = <BoxRecord>[];
    var seq = 1;
    while (created.length < count && seq < count + 500) {
      final code = '$cleaned-${seq.toString().padLeft(3, '0')}';
      seq++;
      if (used.contains(code.toUpperCase())) continue;
      try {
        final box = await _api.createBox(token, rowId, boxCode: code);
        created.add(box);
        used.add(code.toUpperCase());
      } on CloudApiException catch (e) {
        final msg = e.message.toLowerCase();
        if (msg.contains('already exists') || msg.contains('conflict')) {
          used.add(code.toUpperCase());
          continue;
        }
        rethrow;
      }
    }
    await load();
    return created;
  }

  Future<RowRecord> update(
    RowRecord existing, {
    required String name,
    String? location,
    int? capacity,
    String? description,
    FarmStatus status = FarmStatus.active,
    int? sortOrder,
  }) async {
    if (!_session.isFarmOwner) {
      throw CloudApiException(
          'Cấu trúc khu nuôi do Farm Admin quản lý trên Web.');
    }
    final row = await _api.updateRow(
      token,
      existing.id,
      rowName: name,
      location: location,
      capacity: capacity,
      description: description,
      status: status,
      sortOrder: sortOrder,
    );
    await load();
    return row;
  }

  Future<void> deleteRow(RowListItem item) async {
    if (!_session.isFarmOwner) {
      throw CloudApiException(
          'Cấu trúc khu nuôi do Farm Admin quản lý trên Web.');
    }
    await _api.deleteRow(token, item.rowId);
    await load();
  }
}
