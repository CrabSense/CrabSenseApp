import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/auth_models.dart';
import '../utils/app_formatters.dart';
import '../models/crab_individual.dart';
import '../models/crab_profile.dart';
import '../models/crab_status.dart';
import '../models/production_models.dart';
import '../utils/crab_management_mapper.dart';
import 'cloud_api_client.dart';
import 'pending_crab_lot_store.dart';

class CrabBatchChoice {
  const CrabBatchChoice({
    required this.batchId,
    required this.batchCode,
    required this.boxCode,
    required this.label,
  });

  final String batchId;
  final String batchCode;
  final String boxCode;
  final String label;
}

enum CrabListSort {
  updatedDesc,
  code,
  weight,
  status,
  health,
  enteredAt;

  String get label => switch (this) {
        CrabListSort.updatedDesc => 'Mới nhất',
        CrabListSort.code => 'Mã cua',
        CrabListSort.weight => 'Cân nặng',
        CrabListSort.status => 'Trạng thái',
        CrabListSort.health => 'Sức khỏe',
        CrabListSort.enteredAt => 'Ngày nhập trại',
      };
}

class CrabService extends ChangeNotifier {
  CrabService({
    required AuthSession session,
    CloudApiClient? api,
  })  : _session = session,
        _api = api ?? CloudApiClient();

  AuthSession _session;
  final CloudApiClient _api;
  int _scopeGeneration = 0;
  int get scopeGeneration => _scopeGeneration;
  int _listVersion = 0;
  bool _disposed = false;
  bool _current(int generation) => !_disposed && generation == _scopeGeneration;
  bool get canManageCurrentArea =>
      !_disposed &&
      !_session.allAreasSelected &&
      _session.user.role == UserRoles.farmManager &&
      farmId.isNotEmpty &&
      _session.farms.any((f) => f.id == farmId);
  bool canCorrectCrab(String id) =>
      canManageCurrentArea && getById(id)?.areaId == farmId;
  bool canReleaseTerminalCrab(CrabIndividual crab) =>
      canCorrectCrab(crab.id) &&
      crab.areaId == farmId &&
      const {
        CrabLifeStatus.dead,
        CrabLifeStatus.missing,
        CrabLifeStatus.sold,
        CrabLifeStatus.readyForSale
      }.contains(crab.lifeStatus);

  bool canRecoverMissing(String id) =>
      canCorrectCrab(id) &&
      getById(id)?.lifecycleStatus == CrabLifecycleStatus.missing;

  List<BoxRecord> get recoveryBoxes => !canManageCurrentArea
      ? const []
      : _boxes
          .where((box) =>
              (box.areaId == farmId ||
                  (box.areaId == null &&
                      _rowsInArea.any((row) => row.id == box.rowId))) &&
              !box.isOccupied &&
              !box.hasCrab &&
              box.status.trim().toLowerCase() == 'empty')
          .toList();

  List<CrabIndividual> _crabs = [];
  List<AreaRecord> _areas = [];
  List<RowRecord> _rowsInArea = [];
  List<BoxRecord> _boxes = [];
  List<FarmingBatchRecord> _lots = [];
  CrabManagementSummary _summary = const CrabManagementSummary(
    total: 0,
    alive: 0,
    dead: 0,
    molting: 0,
    readyHarvest: 0,
    aliveRate: 0,
  );

  bool _loading = false;
  String? _error;

  // WF-01: warnings after a successful lot creation must not
  // be interpreted as Create API failures.
  String? _lotImportWarning;
  int? _lotImportWarningGeneration;

  String? get lotImportWarning =>
      _current(_lotImportWarningGeneration ?? -1) ? _lotImportWarning : null;

  String _searchQuery = '';
  String _areaFilter = kAllFilter;
  String _rowFilter = kAllFilter;
  String _boxFilter = kAllFilter;
  String _batchFilter = kAllFilter;
  CrabGender? _genderFilter;
  CrabLifecycleStatus? _lifecycleFilter;
  CrabDisplayHealth? _healthFilter;
  CrabManagementStatusFilter _statusFilter = CrabManagementStatusFilter.all;
  CrabListSort _sort = CrabListSort.updatedDesc;

  int _pageSize = 10;
  int _currentPage = 1;

  bool get loading => _loading;
  String? get error => _error;
  List<CrabIndividual> get crabs => List.unmodifiable(_crabs);
  List<AreaRecord> get areas => List.unmodifiable(_areas);

  String get areaFilter => _areaFilter;
  String get rowFilter => _rowFilter;
  String get boxFilter => _boxFilter;
  String get batchFilter => _batchFilter;
  CrabGender? get genderFilter => _genderFilter;
  CrabLifecycleStatus? get lifecycleFilter => _lifecycleFilter;
  CrabDisplayHealth? get healthFilter => _healthFilter;
  CrabManagementStatusFilter get statusFilter => _statusFilter;
  CrabListSort get sort => _sort;
  String get searchQuery => _searchQuery;

  int get currentPage => _currentPage;
  int get pageSize => _pageSize;
  int get displayTotal => _summary.total;

  CrabManagementSummary get summary => _summary;

  String get token => _session.token;
  String get farmId => _session.selectedFarm.id;
  bool get allAreasSelected => _session.allAreasSelected;
  AuthSession get session => _session;
  // 2026-12-01 13:52 (+07): khu được phân công, để chọn khu nhập lô.
  List<FarmSummary> get assignedFarms => List.unmodifiable(_session.farms);
  List<FarmingBatchRecord> get lots => List.unmodifiable(_lots);
  List<FarmingBatchRecord> get availableLots =>
      _lots.where((l) => l.remainingCount > 0).toList();
  CloudApiClient get api => _api;
  String get operatorName => _session.user.displayName;

  bool get hasActiveFilters =>
      _searchQuery.isNotEmpty ||
      _areaFilter != kAllFilter ||
      _rowFilter != kAllFilter ||
      _boxFilter != kAllFilter ||
      _batchFilter != kAllFilter ||
      _genderFilter != null ||
      _lifecycleFilter != null ||
      _healthFilter != null ||
      _statusFilter != CrabManagementStatusFilter.all;

  void updateSession(AuthSession session) {
    ++_scopeGeneration;
    _loading = false;
    _error = null;
    _lastListItems = [];
    _session = session;
    _crabs = [];
    _areas = [];
    _rowsInArea = [];
    _boxes = [];
    _lots = [];
    _profiles.clear();
    _summary = const CrabManagementSummary(
      total: 0,
      alive: 0,
      dead: 0,
      molting: 0,
      readyHarvest: 0,
      aliveRate: 0,
    );
    _currentPage = 1;
    _areaFilter = kAllFilter;
    _rowFilter = kAllFilter;
    _boxFilter = kAllFilter;
    _batchFilter = kAllFilter;
    _genderFilter = null;
    _lifecycleFilter = null;
    _healthFilter = null;
    _statusFilter = CrabManagementStatusFilter.all;
    notifyListeners();
  }

  List<(String, String)> get areaFilterItems {
    final items = <(String, String)>[];
    final seen = <String>{};
    for (final a in _areas) {
      if (seen.add(a.id)) {
        items.add((a.id, '${a.areaCode} — ${a.areaName}'));
      }
    }
    for (final c in _crabs) {
      if (c.areaId.isEmpty || !seen.add(c.areaId)) continue;
      items.add((
        c.areaId,
        c.areaCode.isNotEmpty ? '${c.areaCode} — ${c.areaName}' : c.areaLabel,
      ));
    }
    return items;
  }

  List<(String, String)> get rowFilterItems {
    final areaId = _areaFilter == kAllFilter ? null : _areaFilter;
    final items = <(String, String)>[];
    final seen = <String>{};
    for (final r in _rowsInArea) {
      if (areaId != null && r.areaId != areaId) continue;
      if (!seen.add(r.id)) continue;
      final name = r.rowName.trim().isNotEmpty ? r.rowName : r.rowCode;
      items.add((r.id, name));
    }
    if (items.isEmpty) {
      for (final c in _crabs) {
        if (areaId != null && c.areaId != areaId) continue;
        if (c.rowId.isEmpty || !seen.add(c.rowId)) continue;
        items.add((c.rowId, c.rowLabel));
      }
    }
    return items;
  }

  List<(String, String)> get boxFilterItems {
    final areaId = _areaFilter == kAllFilter ? null : _areaFilter;
    final rowId = _rowFilter == kAllFilter ? null : _rowFilter;
    final items = <(String, String)>[];
    final seen = <String>{};
    for (final b in _boxes) {
      if (areaId != null && b.areaId != null && b.areaId != areaId) continue;
      if (rowId != null && b.rowId != rowId) continue;
      if (!seen.add(b.id)) continue;
      items.add((b.id, b.boxCode));
    }
    if (items.isEmpty) {
      for (final c in _crabs) {
        if (areaId != null && c.areaId != areaId) continue;
        if (rowId != null && c.rowId != rowId) continue;
        if (c.boxId.isEmpty || !seen.add(c.boxId)) continue;
        items.add((c.boxId, c.boxLabel));
      }
    }
    return items;
  }

  List<String> get areaOptions => [
        kAllFilter,
        ...areaFilterItems.map((e) => e.$2),
      ];

  List<String> get rowOptions => [
        kAllFilter,
        ...rowFilterItems.map((e) => e.$2),
      ];

  List<String> get boxOptions => [
        kAllFilter,
        ...boxFilterItems.map((e) => e.$2),
      ];

  List<String> get batchOptions => [
        kAllFilter,
        ...{
          ..._lots.map((l) => l.batchCode),
          ..._crabs.map((c) => c.batchId),
        },
      ];

  List<CrabBatchChoice> get batchChoices {
    if (_lots.isNotEmpty) {
      final seen = <String>{};
      return [
        for (final l in _lots)
          if (seen.add(l.id))
            CrabBatchChoice(
              batchId: l.id,
              batchCode: l.batchCode,
              boxCode: l.boxCode ?? '',
              label: l.displayLabel,
            ),
      ];
    }
    final seen = <String>{};
    final out = <CrabBatchChoice>[];
    for (final c in _crabs) {
      final batchId = _batchIdForCrab(c);
      if (batchId == null || seen.contains(batchId)) continue;
      seen.add(batchId);
      out.add(
        CrabBatchChoice(
          batchId: batchId,
          batchCode: c.batchId,
          boxCode: c.boxName ?? c.boxId,
          label: c.batchId,
        ),
      );
    }
    return out;
  }

  String? _batchIdForCrab(CrabIndividual c) {
    for (final item in _lastListItems) {
      if (item.id == c.id) return item.batchId;
    }
    return null;
  }

  List<CrabManagementListItem> _lastListItems = [];
  final Map<String, CrabProfile> _profiles = {};

  CrabProfile? profileOf(String crabId) => _profiles[crabId];

  List<CrabIndividual> get filteredCrabs {
    var list = _crabs;
    if (_areaFilter != kAllFilter) {
      list = list.where((c) => c.areaId == _areaFilter).toList();
    }
    if (_rowFilter != kAllFilter) {
      list = list.where((c) => c.rowId == _rowFilter).toList();
    }
    if (_boxFilter != kAllFilter) {
      list = list.where((c) => c.boxId == _boxFilter).toList();
    }
    if (_batchFilter != kAllFilter) {
      list = list.where((c) => c.batchId == _batchFilter).toList();
    }
    if (_genderFilter != null) {
      list = list.where((c) => c.gender == _genderFilter).toList();
    }
    if (_lifecycleFilter != null) {
      list = list.where((c) => c.lifecycleStatus == _lifecycleFilter).toList();
    }
    if (_healthFilter != null) {
      list = list.where((c) => c.displayHealth == _healthFilter).toList();
    }
    if (_statusFilter != CrabManagementStatusFilter.all) {
      list = list.where((c) => c.matchesStatusFilter(_statusFilter)).toList();
    }
    if (_searchQuery.isNotEmpty) {
      final q = _searchQuery.toLowerCase();
      list = list
          .where(
            (c) =>
                c.code.toLowerCase().contains(q) ||
                c.id.toLowerCase().contains(q) ||
                c.boxId.toLowerCase().contains(q) ||
                c.boxLabel.toLowerCase().contains(q) ||
                c.batchId.toLowerCase().contains(q),
          )
          .toList();
    }
    list = [...list]..sort(_compare);
    return list;
  }

  int _compare(CrabIndividual a, CrabIndividual b) {
    return switch (_sort) {
      CrabListSort.updatedDesc => b.lastUpdated.compareTo(a.lastUpdated),
      CrabListSort.code => a.code.compareTo(b.code),
      CrabListSort.weight => b.weightGram.compareTo(a.weightGram),
      CrabListSort.status =>
        a.lifecycleStatus.index.compareTo(b.lifecycleStatus.index),
      CrabListSort.health =>
        a.displayHealth.index.compareTo(b.displayHealth.index),
      CrabListSort.enteredAt => b.releaseDate.compareTo(a.releaseDate),
    };
  }

  List<CrabIndividual> get paginatedCrabs {
    final list = filteredCrabs;
    final start = (_currentPage - 1) * _pageSize;
    if (start >= list.length) return [];
    final end = (start + _pageSize).clamp(0, list.length);
    return list.sublist(start, end);
  }

  int get filteredCount => filteredCrabs.length;

  int get totalPages => (filteredCount / _pageSize).ceil().clamp(1, 999);

  Future<void> load() async {
    if (_disposed) return;
    final generation = _scopeGeneration;
    final version = ++_listVersion;
    bool active() => _current(generation) && version == _listVersion;
    final assigned =
        _session.farms.map((f) => f.id).where((id) => id.isNotEmpty).toSet();
    final scope = allAreasSelected ? assigned : {farmId};
    final auth = token;
    if (scope.isEmpty || scope.any((id) => !assigned.contains(id))) {
      _error = 'Chưa được phân công khu nuôi.';
      _loading = false;
      notifyListeners();
      return;
    }
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final list = await _api
          .fetchCrabManagementList(
            auth,
            areaId: allAreasSelected ? null : farmId,
          )
          .timeout(const Duration(seconds: 30));
      if (!active()) return;
      final items = <String, CrabManagementListItem>{
        for (final crab in list)
          if (scope.contains(crab.areaId)) crab.id: crab,
      };
      _lastListItems = items.values.toList();
      _crabs = _lastListItems.map(crabFromListItem).toList();
      _summary = summarizeCrabs(_crabs);
      _loading = false;
      notifyListeners();

      // Auxiliary filters must not block the primary list.
      Future<T?> optional<T>(Future<T> request) async {
        try {
          return await request.timeout(const Duration(seconds: 15));
        } catch (_) {
          return null;
        }
      }

      final areaId = allAreasSelected ? null : farmId;
      final results = await Future.wait<dynamic>([
        optional(_api.fetchCrabLots(auth)),
        optional(_api.fetchAllRows(auth, areaId: areaId)),
        optional(_api.fetchAreas(auth, '')),
        optional(_api.fetchAllBoxes(auth, areaId: areaId)),
      ]);
      if (!active()) return;
      final lots = results[0] as List<FarmingBatchRecord>? ?? [];
      final rows = results[1] as List<RowRecord>? ?? [];
      final areas = results[2] as List<AreaRecord>? ?? [];
      final boxes = results[3] as List<BoxRecord>? ?? [];
      _lots = lots.where((l) => l.farmingAreaIds.any(scope.contains)).toList();
      _rowsInArea = rows.where((r) => scope.contains(r.areaId)).toList();
      _areas = areas.where((a) => scope.contains(a.id)).toList();
      final rowIds = _rowsInArea.map((r) => r.id).toSet();
      _boxes = boxes
          .where((b) =>
              scope.contains(b.areaId) ||
              (b.areaId == null && rowIds.contains(b.rowId)))
          .toList();
      final lotCodes = {for (final lot in _lots) lot.id: lot.batchCode};
      final batchByCrab = {
        for (final item in _lastListItems)
          item.id: lotCodes[item.batchId] ?? item.batchCode
      };
      _crabs = [
        for (final crab in _crabs)
          crab.copyWith(batchId: batchByCrab[crab.id] ?? crab.batchId),
      ];
      _error = null;
    } catch (e) {
      if (active())
        _error = e is TimeoutException
            ? 'Tải danh sách cua quá thời gian chờ. Vui lòng thử lại.'
            : e is CloudApiException
                ? e.message
                : '$e';
    } finally {
      if (active()) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> loadDetail(String crabId) async {
    if (_disposed) return;
    final area = allAreasSelected ? getById(crabId)?.areaId ?? '' : farmId;
    if (area.isEmpty || !_session.farms.any((f) => f.id == area)) return;
    final generation = _scopeGeneration;
    final auth = token;
    try {
      CrabProfile? fetchedProfile;
      try {
        fetchedProfile = await _api.fetchCrabProfile(auth, crabId);
      } catch (_) {}
      if (!_current(generation)) return;
      final body = await _api.fetchCrabDetail(auth, crabId);
      if (!_current(generation)) return;
      final actualArea =
          (body['farmingAreaId'] ?? body['FarmingAreaId'] ?? '').toString();
      if (actualArea != area) {
        _profiles.remove(crabId);
        _crabs = _crabs.where((c) => c.id != crabId).toList();
        _error = 'Cua không thuộc khu nuôi hiện tại.';
        notifyListeners();
        return;
      }
      if (fetchedProfile != null) _profiles[crabId] = fetchedProfile;
      final urls = parseCrabImageUrls(body['imageUrls'] ?? body['ImageUrls']);
      final existingProfile = _profiles[crabId];
      if (existingProfile == null) {
        _profiles[crabId] = CrabProfile.fromJson({
          'crab': body,
          'imageUrls': urls,
        });
      } else if (urls.isNotEmpty) {
        _profiles[crabId] = existingProfile.withImageUrls(urls);
      }
      var base = getById(crabId);
      base ??= CrabIndividual(
        id: (body['id'] ?? body['Id'] ?? crabId).toString(),
        displayCode:
            (body['code'] ?? body['Code'] ?? body['tag'] ?? body['Tag'] ?? '')
                .toString(),
        boxId: (body['boxId'] ?? body['BoxId'] ?? '').toString(),
        batchId: (body['lotCode'] ??
                body['LotCode'] ??
                body['crabLotId'] ??
                body['CrabLotId'] ??
                '')
            .toString(),
        gender: mapGender((body['gender'] ?? body['Gender'] ?? '').toString()),
        weightGram: _asDouble(body['weightGram'] ?? body['WeightGram']),
        shellSizeCm:
            _asDouble(body['carapaceWidthMm'] ?? body['CarapaceWidthMm']),
        carapaceLengthMm:
            _asDouble(body['carapaceLengthMm'] ?? body['CarapaceLengthMm']),
        releaseDate: DateTime.tryParse(
                '${body['stockedAt'] ?? body['StockedAt'] ?? ''}') ??
            DateTime.now(),
        moltCount: 0,
        healthStatus: mapHealthStatus(
            (body['condition'] ?? body['Condition'] ?? body['initialCondition'])
                ?.toString()),
        lifeStatus: mapLifeStatus(
            (body['status'] ?? body['Status'] ?? 'alive').toString()),
        healthScore: 90,
        areaId:
            (body['farmingAreaId'] ?? body['FarmingAreaId'] ?? '').toString(),
        areaCode: (body['areaCode'] ?? body['AreaCode'] ?? '').toString(),
        areaName: (body['areaName'] ?? body['AreaName'] ?? '').toString(),
        rowId: (body['farmingRowId'] ?? body['FarmingRowId'] ?? '').toString(),
        rowName: (body['rowName'] ?? body['RowName'] ?? body['rowCode'] ?? '')
            .toString(),
        boxName: (body['boxCode'] ?? body['BoxCode'] ?? '').toString(),
        crabType:
            (body['crabType'] ?? body['CrabType'] ?? 'Cua biển').toString(),
        lifecycleStatus: mapLifecycleStatus(
          status: (body['status'] ?? body['Status'] ?? 'alive').toString(),
          growthStage:
              (body['moltingStage'] ?? body['MoltingStage'])?.toString(),
          healthStatus: (body['condition'] ?? body['Condition'])?.toString(),
        ),
      );
      final profile = _profiles[crabId];
      var merged = mergeCrabDetail(base, body);
      if (profile != null) {
        merged = merged.copyWith(
          areaName:
              profile.areaName.isNotEmpty ? profile.areaName : merged.areaName,
          rowName:
              profile.rowName.isNotEmpty ? profile.rowName : merged.rowName,
          boxName:
              profile.boxCode.isNotEmpty ? profile.boxCode : merged.boxName,
          batchId:
              profile.lotCode.isNotEmpty ? profile.lotCode : merged.batchId,
        );
      }
      final i = _crabs.indexWhere((c) => c.id == merged.id || c.id == crabId);
      if (i >= 0) {
        _crabs = [..._crabs]..[i] = merged;
      } else {
        _crabs = [..._crabs, merged];
      }
      notifyListeners();
    } catch (e) {
      if (_current(generation)) {
        _error = e is CloudApiException ? e.message : '$e';
        notifyListeners();
      }
    }
  }

  void setSearch(String query) {
    _searchQuery = query;
    _currentPage = 1;
    notifyListeners();
  }

  void setAreaFilter(String value) {
    _areaFilter = value;
    _rowFilter = kAllFilter;
    _boxFilter = kAllFilter;
    _currentPage = 1;
    notifyListeners();
  }

  void setRowFilter(String value) {
    _rowFilter = value;
    _boxFilter = kAllFilter;
    _currentPage = 1;
    notifyListeners();
  }

  void setBoxFilter(String value) {
    _boxFilter = value;
    _currentPage = 1;
    notifyListeners();
  }

  void setBatchFilter(String value) {
    _batchFilter = value;
    _currentPage = 1;
    notifyListeners();
  }

  void setGenderFilter(CrabGender? value) {
    _genderFilter = value;
    _currentPage = 1;
    notifyListeners();
  }

  void setLifecycleFilter(CrabLifecycleStatus? value) {
    _lifecycleFilter = value;
    if (value == null) {
      if (_statusFilter != CrabManagementStatusFilter.monitoring) {
        _statusFilter = CrabManagementStatusFilter.all;
      }
    } else {
      _statusFilter = switch (value) {
        CrabLifecycleStatus.growing => CrabManagementStatusFilter.growing,
        CrabLifecycleStatus.molting => CrabManagementStatusFilter.molting,
        CrabLifecycleStatus.readyHarvest =>
          CrabManagementStatusFilter.readyHarvest,
        CrabLifecycleStatus.dead => CrabManagementStatusFilter.dead,
        CrabLifecycleStatus.pendingDeath =>
          CrabManagementStatusFilter.pendingDeath,
        CrabLifecycleStatus.missing => CrabManagementStatusFilter.missing,
        CrabLifecycleStatus.harvested => CrabManagementStatusFilter.harvested,
      };
    }
    _currentPage = 1;
    notifyListeners();
  }

  void setHealthFilter(CrabDisplayHealth? value) {
    _healthFilter = value;
    _currentPage = 1;
    notifyListeners();
  }

  void setStatusFilter(CrabManagementStatusFilter value) {
    _statusFilter = value;
    _lifecycleFilter = switch (value) {
      CrabManagementStatusFilter.harvested => CrabLifecycleStatus.harvested,
      CrabManagementStatusFilter.growing => CrabLifecycleStatus.growing,
      CrabManagementStatusFilter.molting => CrabLifecycleStatus.molting,
      CrabManagementStatusFilter.readyHarvest =>
        CrabLifecycleStatus.readyHarvest,
      CrabManagementStatusFilter.dead => CrabLifecycleStatus.dead,
      CrabManagementStatusFilter.pendingDeath =>
        CrabLifecycleStatus.pendingDeath,
      CrabManagementStatusFilter.missing => CrabLifecycleStatus.missing,
      _ => null,
    };
    _currentPage = 1;
    notifyListeners();
  }

  void setSort(CrabListSort value) {
    _sort = value;
    notifyListeners();
  }

  void setPageSize(int value) {
    _pageSize = value;
    _currentPage = 1;
    notifyListeners();
  }

  void clearFilters() {
    _searchQuery = '';
    _areaFilter = kAllFilter;
    _rowFilter = kAllFilter;
    _boxFilter = kAllFilter;
    _batchFilter = kAllFilter;
    _genderFilter = null;
    _lifecycleFilter = null;
    _healthFilter = null;
    _statusFilter = CrabManagementStatusFilter.all;
    _currentPage = 1;
    notifyListeners();
  }

  void goToPage(int page) {
    _currentPage = page.clamp(1, totalPages);
    notifyListeners();
  }

  CrabIndividual? getById(String id) => findCrabById(_crabs, id);

  Future<List<CrabIndividual>> loadPlacedCrabsForLot(String lotId) async {
    final allowedAreas = allAreasSelected
        ? _session.farms.map((farm) => farm.id).toSet()
        : {farmId};
    final results = await _api.fetchPlacedCrabsForLot(
      token, lotId, areaId: allAreasSelected ? null : farmId,
    ).timeout(const Duration(seconds: 15));
    return results
        .where((crab) => allowedAreas.contains(crab.areaId) &&
            crab.batchId.toLowerCase() == lotId.toLowerCase() &&
            crab.boxId.trim().isNotEmpty)
        .map(crabFromListItem)
        .toList();
  }

  Future<CrabProfile> loadStockingProfile(String crabId) async {
    final generation = _scopeGeneration;
    final profile = await _api.fetchCrabProfile(token, crabId);
    if (!_current(generation) || profile.crabId.toLowerCase() != crabId.toLowerCase()) {
      throw StateError('Hồ sơ cua không còn khả dụng.');
    }
    return profile;
  }

  List<CrabIndividual> crabsInLot({required String lotId, String? lotCode}) {
    final ids = _lastListItems
        .where((i) => i.batchId == lotId)
        .map((i) => i.id)
        .toSet();
    return _crabs.where((c) {
      if (ids.contains(c.id)) return true;
      if (lotCode != null && lotCode.isNotEmpty && c.batchId == lotCode) {
        return true;
      }
      return c.batchId == lotId;
    }).toList();
  }

  Future<void> refreshLots() async {
    await refreshLotsWithResult();
  }

  /// Refreshes the selected area's lot cache and reports whether
  /// the current session actually received a usable result.
  ///
  /// A failed refresh preserves the existing cache.
  Future<bool> refreshLotsWithResult() async {
    if (_disposed || farmId.isEmpty) return false;

    final generation = _scopeGeneration;
    final area = farmId;
    final auth = token;

    try {
      final lots = await _api.fetchCrabLots(auth);

      if (!_current(generation) || farmId != area) {
        return false;
      }

      _lots = lots.where((lot) => lot.farmingAreaIds.contains(area)).toList();

      notifyListeners();
      return true;
    } catch (e) {
      if (_current(generation) && farmId == area) {
        _error = e is CloudApiException ? e.message : '$e';
        notifyListeners();
      }
      return false;
    }
  }

  Future<FarmingBatchRecord?> ensureDefaultLot() async {
    if (_disposed || farmId.isEmpty) return null;
    if (_lots.isEmpty) await refreshLots();
    return _lots.isEmpty ? null : _lots.first;
  }

  Future<String> peekNextLotCode({DateTime? importDate}) async {
    return _api.fetchNextLotCode(token, importDate: importDate);
  }

  PendingCrabLotStore get _pendingLotStore => PendingCrabLotStore(_session.user.id);

  Future<bool> hasPendingLotCreate() async => await _pendingLotStore.load() != null;

  Future<FarmingBatchRecord> resumePendingLotCreate() async {
    final pending = await _pendingLotStore.load();
    if (pending == null) throw StateError('No pending create request');
    final key = pending['key'] as String;
    final payload = Map<String, dynamic>.from(pending['payload'] as Map);
    final result = await _api.postCrabLotPayload(token, key, payload);
    // A failed journal deletion must not turn a successful create into a failure.
    try { await _pendingLotStore.clear(key); } catch (_) {}
    await refreshLotsAfterRecovery();
    return result;
  }

  Future<void> refreshLotsAfterRecovery() async {
    try { await refreshLots(); } catch (_) {}
  }

  bool lastCreateOutcomeUnknown = false;
  final Map<String, Map<String, String>> _temporaryLotImages = {};
  Future<void> prepareLotImage(String key, String path) async {
    final cached = _temporaryLotImages.putIfAbsent(key, () => {});
    if (cached.containsKey(path)) return;
    cached[path] = await _api.uploadTemporaryLotImage(token, path);
  }

  Future<void> discardLotImage(String key, String path) async {
    final id = _temporaryLotImages[key]?.remove(path);
    if (id == null) return;
    try {
      await _api.removeTemporaryLotImage(token, id);
    } catch (_) {
      // Expired temporary images are cleaned up by the server.
    }
  }

  Future<FarmingBatchRecord?> importLot({
    required String name,
    required DateTime importDate,
    required int quantity,
    String? lotCode,
    String? idempotencyKey,
    String? supplierName,
    double? totalWeightKg,
    double? weightMinGram,
    double? weightMaxGram,
    double? unitPriceVndPerKg,
    double? shippingCostVnd,
    double? otherCostVnd,
    String condition = 'Good',
    int deadOnArrival = 0,
    String? notes,
    String? transportationMethod,
    String? otherTransportationMethod,
    List<String> imagePaths = const [],
    String? farmingAreaId,
    List<String>? farmingAreaIds,
    Map<String, int>? areaPlan,
  }) async {
    if (_disposed) return null;

    _lotImportWarning = null;
    _lotImportWarningGeneration = null;

    if (farmingAreaId != null && farmingAreaIds != null) {
      _error =
          'Ch\u1EC9 ch\u1ECDn m\u1ED9t c\u00E1ch truy\u1EC1n khu nu\u00F4i.';
      if (!_disposed) notifyListeners();
      return null;
    }

    final requestedAreaIds = farmingAreaIds ?? [farmingAreaId ?? farmId];

    final normalizedAreaIds =
        requestedAreaIds.map((id) => id.trim()).toList(growable: false);

    final areaIds = {
      for (final id in normalizedAreaIds) id.toLowerCase(): id,
    }.values.toList(growable: false);

    final assignedAreaIds =
        _session.farms.map((f) => f.id.toLowerCase()).toSet();
    // 2026-12-01 13:52 (+07): khu nhập chọn được, nhưng vẫn phải là khu được phân công.
    if (_disposed ||
        _session.user.role != UserRoles.farmManager ||
        areaIds.isEmpty ||
        areaIds.any((id) =>
            id.isEmpty ||
            id == '00000000-0000-0000-0000-000000000000' ||
            !assignedAreaIds.contains(id.toLowerCase()))) {
      _error = 'Chỉ Manager trong khu được phân công được tạo lô.';
      if (!_disposed) notifyListeners();
      return null;
    }
    final generation = _scopeGeneration;
    final auth = token;

    _error = null;

    FarmingBatchRecord lot;
    final pendingStore = _pendingLotStore;
    var hadPending = false;
    var createStarted = false;
    lastCreateOutcomeUnknown = false;
    try {
      if (idempotencyKey != null) {
        hadPending = await pendingStore.load() != null;
      }
      final temporaryIds = <String>[];
      if (idempotencyKey != null) {
        final cached =
            _temporaryLotImages.putIfAbsent(idempotencyKey, () => {});
        for (final path in imagePaths) {
          temporaryIds.add(
              cached[path] ??= await _api.uploadTemporaryLotImage(auth, path));
        }
      }
      createStarted = true;
      lot = await _api.createCrabLot(
        auth,
        farmingAreaId: farmingAreaIds == null ? areaIds.single : null,
        farmingAreaIds: farmingAreaIds == null ? null : areaIds,
        areaPlan: areaPlan,
        name: name,
        importDate: importDate,
        quantity: quantity,
        idempotencyKey: idempotencyKey,
        beforeSend: idempotencyKey == null ? null :
            (payload) => pendingStore.save(idempotencyKey, payload),
        temporaryAttachmentIds: idempotencyKey == null ? null : temporaryIds,
        lotCode: lotCode,
        supplierName: supplierName,
        totalWeightKg: totalWeightKg,
        weightMinGram: weightMinGram,
        weightMaxGram: weightMaxGram,
        unitPriceVndPerKg: unitPriceVndPerKg,
        shippingCostVnd: shippingCostVnd,
        otherCostVnd: otherCostVnd,
        condition: condition,
        deadOnArrival: deadOnArrival,
        notes: notes,
        transportationMethod: transportationMethod,
        otherTransportationMethod: otherTransportationMethod,
      );
    } on CloudApiException catch (e) {
      if (!hadPending && idempotencyKey != null &&
          const [400, 401, 403, 409, 422].contains(e.statusCode)) {
        try { await pendingStore.clear(idempotencyKey); } catch (_) {}
      }
      lastCreateOutcomeUnknown = createStarted && (e.statusCode == null || e.statusCode == 408 || e.statusCode! >= 500);
      if (_current(generation)) {
        _error = e.message;
        notifyListeners();
      }
      return null;
    } catch (e) {
      lastCreateOutcomeUnknown = createStarted;
      if (_current(generation)) {
        _error = '$e';
        notifyListeners();
      }
      return null;
    }

    if (idempotencyKey != null) {
      _temporaryLotImages.remove(idempotencyKey);
      try { await pendingStore.clear(idempotencyKey); } catch (_) {}
    }

    // The Create API has succeeded. Subsequent optional work
    // must never turn this successful result into null.
    if (!_current(generation)) return lot;

    String? warning;

    if (idempotencyKey == null && imagePaths.isNotEmpty) {
      var uploaded = false;

      try {
        final urls = await _api.uploadLotImages(
          auth,
          lot.id,
          List<String>.of(imagePaths),
        );

        if (!_current(generation)) return lot;

        uploaded = urls.isNotEmpty;

        if (!uploaded) {
          warning =
              'L\u00F4 \u0111\u00E3 \u0111\u01B0\u1EE3c t\u1EA1o, nh\u01B0ng ch\u01B0a x\u00E1c nh\u1EADn \u0111\u01B0\u1EE3c \u1EA3nh \u0111\u00E3 t\u1EA3i l\u00EAn.';
        }
      } catch (_) {
        if (!_current(generation)) return lot;

        warning =
            'L\u00F4 \u0111\u00E3 \u0111\u01B0\u1EE3c t\u1EA1o, nh\u01B0ng t\u1EA3i \u1EA3nh th\u1EA5t b\u1EA1i. C\u00F3 th\u1EC3 b\u1ED5 sung \u1EA3nh sau.';
      }

      if (uploaded && _current(generation)) {
        try {
          final refreshedLot = await _api.fetchCrabLot(
            auth,
            lot.id,
          );

          if (!_current(generation)) return lot;

          if (refreshedLot.id == lot.id) {
            lot = refreshedLot;
          } else {
            warning =
                'L\u00F4 \u0111\u00E3 \u0111\u01B0\u1EE3c t\u1EA1o, nh\u01B0ng ch\u01B0a c\u1EADp nh\u1EADt \u0111\u01B0\u1EE3c chi ti\u1EBFt.';
          }
        } catch (_) {
          if (!_current(generation)) return lot;

          warning =
              'L\u00F4 \u0111\u00E3 \u0111\u01B0\u1EE3c t\u1EA1o, nh\u01B0ng ch\u01B0a t\u1EA3i l\u1EA1i \u0111\u01B0\u1EE3c chi ti\u1EBFt.';
        }
      }
    }

    if (!_current(generation)) return lot;

    _lotImportWarning = warning;
    _lotImportWarningGeneration = generation;

    if (lot.farmingAreaIds.any(
      (id) => id.toLowerCase() == farmId.toLowerCase(),
    )) {
      _lots = [lot, ..._lots.where((l) => l.id != lot.id)];
      notifyListeners();
    }

    return lot;
  }

  Future<String?> generateNextCodeForBatch(String batchId) async {
    try {
      return await _api.fetchNextBatchCrabCode(token, batchId);
    } catch (_) {
      return null;
    }
  }

  Future<({String code, String qrCode})?> peekNextCrabIdentity() async {
    try {
      return await _api.fetchNextCrabIdentity(token);
    } catch (_) {
      return null;
    }
  }

  Future<List<AreaRecord>> fetchAreas() => _api.fetchAreas(token, '');

  /// Loads explicit active areas within the current Manager assignment.
  /// Does not change the selected farm or any shared area cache.
  Future<List<AreaRecord>> fetchEligibleLotAreas() async {
    if (_disposed || _session.user.role != UserRoles.farmManager) {
      throw StateError('Manager access is required.');
    }

    final generation = _scopeGeneration;
    final assigned =
        _session.farms.map((farm) => farm.id.trim().toLowerCase()).toSet();

    final areas = await fetchAreas();

    if (!_current(generation)) {
      throw StateError('Manager area scope changed.');
    }

    final grouped = <String, List<AreaRecord>>{};

    for (final area in areas) {
      final id = area.id.trim().toLowerCase();

      if (id.isEmpty ||
          id == 'null' ||
          id == '00000000-0000-0000-0000-000000000000' ||
          !assigned.contains(id)) {
        continue;
      }

      grouped.putIfAbsent(id, () => <AreaRecord>[]).add(area);
    }

    return [
      for (final records in grouped.values)
        if (records.every((area) => area.isEligibleForLotCreation))
          records.first,
    ];
  }

  Future<List<RowRecord>> fetchRows(String areaId) =>
      _api.fetchAllRows(token, areaId: areaId);

  Future<List<BoxRecord>> fetchEmptyBoxes({
    String? areaId,
    String? rowId,
  }) async {
    final boxes = await fetchBoxes(areaId: areaId, rowId: rowId);
    return boxes.where((b) => !b.hasCrab).toList();
  }

  Future<List<BoxRecord>> fetchBoxes({
    String? areaId,
    String? rowId,
  }) =>
      _api.fetchAllBoxes(
        token,
        areaId: areaId,
        rowId: rowId,
      );

  Future<({String code, String? boxCode})> addCrab({
    required String batchId,
    required CrabGender gender,
    double? weightGram,
    double? carapaceWidthMm,
    double? carapaceLengthMm,
    String? note,
    String? boxId,
    String? farmingAreaId,
    String? farmingRowId,
    String? crabType,
    String? initialCondition,
    String condition = 'normal',
    DateTime? stockedAt,
    List<String>? imagePaths,
  }) async {
    if (!_session.user.isStaff)
      throw CloudApiException('Thao tác này thuộc Farm Staff trên Mobile.');
    final imageUrls = (imagePaths == null || imagePaths.isEmpty)
        ? const <String>[]
        : await _api.uploadCrabImages(token, imagePaths);
    final created = await _api.createBatchCrabExtended(
      token,
      batchId,
      gender: genderToApi(gender),
      weight: weightGram,
      shellWidth: carapaceWidthMm,
      carapaceLengthMm: carapaceLengthMm,
      profileNote: note,
      boxId: boxId,
      farmingAreaId: farmingAreaId,
      farmingRowId: farmingRowId,
      crabType: crabType,
      initialCondition: initialCondition,
      condition: condition,
      stockedAt: stockedAt,
      imageUrls: imageUrls.isEmpty ? null : imageUrls,
    );
    await load();
    await refreshLots();
    return (
      code: created.crabCode.isEmpty ? created.id : created.crabCode,
      boxCode: created.boxCode,
    );
  }

  Future<({int saved, List<String> errors})> addCrabsBulk(
    List<
            ({
              String batchId,
              CrabGender gender,
              double weightGram,
              double carapaceWidthMm,
              double carapaceLengthMm,
              String? note,
              String? boxId,
              String? farmingAreaId,
              String? farmingRowId,
              String? crabType,
              String? initialCondition,
              String condition,
              DateTime? stockedAt,
              List<String>? imagePaths,
            })>
        rows,
  ) async {
    if (!_session.user.isStaff)
      throw CloudApiException('Thao tác này thuộc Farm Staff trên Mobile.');
    if (rows.isEmpty)
      return (saved: 0, errors: const ['Không có dòng nào để lưu.']);
    final first = rows.first;
    try {
      final items = <Map<String, dynamic>>[];
      for (final row in rows) {
        final imageUrls = (row.imagePaths == null || row.imagePaths!.isEmpty)
            ? const <String>[]
            : await _api.uploadCrabImages(token, row.imagePaths!);
        items.add({
          'gender': genderToApi(row.gender),
          'weightGram': row.weightGram,
          'carapaceWidthMm': row.carapaceWidthMm,
          'carapaceLengthMm': row.carapaceLengthMm,
          'autoAssign': row.boxId == null || row.boxId!.isEmpty,
          if (row.boxId != null && row.boxId!.isNotEmpty)
            'targetBoxId': row.boxId,
          if (row.note != null && row.note!.isNotEmpty) 'note': row.note,
          if (imageUrls.isNotEmpty) 'imageUrls': imageUrls,
        });
      }
      final saved = await _api.createCrabsBulk(
        token,
        batchId: first.batchId,
        farmingAreaId: first.farmingAreaId,
        farmingRowId: first.farmingRowId,
        crabType: first.crabType,
        condition: first.condition,
        initialCondition: first.initialCondition,
        stockedAt: first.stockedAt,
        items: items,
      );
      await load();
      await refreshLots();
      return (saved: saved, errors: const <String>[]);
    } on CloudApiException catch (e) {
      if (e.statusCode == 404) {
        return _addCrabsBulkSequential(rows);
      }
      _error = e.message;
      notifyListeners();
      return (saved: 0, errors: [e.message]);
    } catch (e) {
      _error = '$e';
      notifyListeners();
      return (saved: 0, errors: ['$e']);
    }
  }

  Future<({int saved, List<String> errors})> _addCrabsBulkSequential(
    List<
            ({
              String batchId,
              CrabGender gender,
              double weightGram,
              double carapaceWidthMm,
              double carapaceLengthMm,
              String? note,
              String? boxId,
              String? farmingAreaId,
              String? farmingRowId,
              String? crabType,
              String? initialCondition,
              String condition,
              DateTime? stockedAt,
              List<String>? imagePaths,
            })>
        rows,
  ) async {
    var saved = 0;
    final errors = <String>[];
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      try {
        final imageUrls = (row.imagePaths == null || row.imagePaths!.isEmpty)
            ? const <String>[]
            : await _api.uploadCrabImages(token, row.imagePaths!);
        await _api.createBatchCrabExtended(
          token,
          row.batchId,
          gender: genderToApi(row.gender),
          weight: row.weightGram,
          shellWidth: row.carapaceWidthMm,
          carapaceLengthMm: row.carapaceLengthMm,
          profileNote: row.note,
          boxId: row.boxId,
          farmingAreaId: row.farmingAreaId ?? farmId,
          farmingRowId: row.farmingRowId,
          crabType: row.crabType,
          initialCondition: row.initialCondition,
          condition: row.condition,
          stockedAt: row.stockedAt,
          imageUrls: imageUrls.isEmpty ? null : imageUrls,
        );
        saved++;
      } on CloudApiException catch (e) {
        errors.add('Dòng ${i + 1}: ${e.message}');
      } catch (e) {
        errors.add('Dòng ${i + 1}: $e');
      }
    }
    await load();
    await refreshLots();
    return (saved: saved, errors: errors);
  }

  Future<bool> updateCrabProfile(CrabIndividual crab) async {
    if (!_session.user.isStaff) {
      _error = 'Thao tác này thuộc Farm Staff trên Mobile.';
      return false;
    }
    try {
      await _api.updateCrabProfile(
        token,
        crab.id,
        gender: genderToApi(crab.gender),
        crabType: crab.crabType,
        growthStage: lifecycleToMoltingStage(
            crab.lifecycleStatus, crab.developmentStage),
        condition: crab.lifecycleStatus == CrabLifecycleStatus.molting
            ? 'molting'
            : crab.lifecycleStatus == CrabLifecycleStatus.readyHarvest
                ? 'softshell'
                : healthDisplayToCondition(crab.displayHealth),
        notes: crab.quickNote,
        isAlive: crab.lifecycleStatus != CrabLifecycleStatus.dead &&
            crab.lifecycleStatus != CrabLifecycleStatus.missing &&
            crab.lifecycleStatus != CrabLifecycleStatus.harvested,
      );
      await load();
      await loadDetail(crab.id);
      return true;
    } on CloudApiException catch (e) {
      _error = e.message;
      notifyListeners();
      return false;
    }
  }

  Future<bool> updateCrab(CrabIndividual crab) async {
    if (!_session.user.isStaff) {
      _error = 'Thao tác này thuộc Farm Staff trên Mobile.';
      return false;
    }
    try {
      await _api.updateBatchCrabExtended(
        token,
        crab.id,
        crabCode: crab.code,
        gender: genderToApi(crab.gender),
        weight: crab.weightGram,
        shellWidth: crab.shellSizeCm,
        shellLength: crab.carapaceLengthMm,
        status: lifeStatusToApi(crab.lifeStatus),
        healthStatus: healthStatusToApi(crab.healthStatus),
        growthStage: growthStageToApi(crab.developmentStage),
        profileNote: crab.quickNote.isEmpty ? null : crab.quickNote,
        moltCount: crab.moltCount,
      );
      await load();
      return true;
    } on CloudApiException catch (e) {
      _error = e.message;
      notifyListeners();
      return false;
    }
  }

  Future<bool> recoverMissing(
    String id, {
    required String boxId,
    required String reason,
  }) async {
    final text = reason.trim();
    if (!canRecoverMissing(id) ||
        text.isEmpty ||
        text.length > 1000 ||
        !recoveryBoxes.any((box) => box.id == boxId)) {
      _error = 'Chọn cua thất lạc, hộp trống cùng khu và nhập lý do hợp lệ.';
      if (!_disposed) notifyListeners();
      return false;
    }
    final generation = _scopeGeneration;
    try {
      await _api.recoverMissingCrab(token, id, boxId: boxId, reason: text);
      if (_current(generation)) await load();
      return true;
    } catch (e) {
      if (_current(generation)) {
        _error = e is CloudApiException ? e.message : '$e';
        notifyListeners();
      }
      return false;
    }
  }

  Future<bool> deleteCrab(String id) async {
    final crab = getById(id);
    if (crab == null || !canReleaseTerminalCrab(crab)) {
      _error =
          'Chỉ Manager được xử lý bản ghi cua đã kết thúc trong khu hiện tại. Không xóa cua đang sống.';
      if (!_disposed) notifyListeners();
      return false;
    }
    final generation = _scopeGeneration;
    try {
      await _api.deleteBatchCrab(token, id);
      if (_current(generation)) await load();
      return true;
    } catch (e) {
      if (_current(generation)) {
        _error = e is CloudApiException ? e.message : '$e';
        notifyListeners();
      }
      return false;
    }
  }

  Future<bool> recordHealth(
    String id, {
    required double weightGram,
    required double shellSizeCm,
    required String shellCondition,
    required String diseaseNote,
    String? note,
    required DateTime recordedAt,
  }) async {
    if (!_session.user.isStaff) {
      _error = 'Thao tác này thuộc Farm Staff trên Mobile.';
      return false;
    }
    try {
      await _api.recordCrabHealth(
        token,
        id,
        weight: weightGram,
        shellWidth: shellSizeCm,
        shellStatus: shellCondition,
        diseaseStatus: diseaseNote,
        recordedAt: recordedAt,
      );
      await load();
      await loadDetail(id);
      return true;
    } on CloudApiException catch (e) {
      _error = e.message;
      notifyListeners();
      return false;
    }
  }

  Future<bool> recordMolt(
    String id, {
    required DateTime date,
    required int moltCount,
    required MoltCondition condition,
    String? note,
    List<String> imagePaths = const [],
  }) async {
    if (!_session.user.isStaff) {
      _error = 'Thao tác này thuộc Farm Staff trên Mobile.';
      return false;
    }
    try {
      final y = date.year.toString().padLeft(4, '0');
      final m = date.month.toString().padLeft(2, '0');
      final d = date.day.toString().padLeft(2, '0');
      final crab = getById(id);
      final moltId = await _api.recordCrabMolt(
        token,
        id,
        moltDate: '$y-$m-$d',
        moltNumber: moltCount,
        condition: moltConditionToApi(condition),
        note: note,
        boxId: crab?.boxId,
      );
      if (imagePaths.isNotEmpty) {
        if (moltId == null || moltId.isEmpty) {
          _error = 'Đã ghi lột xác nhưng không lấy được mã bản ghi để tải ảnh';
          notifyListeners();
          await load();
          await loadDetail(id);
          return false;
        }
        await _api.uploadMoltImages(token, moltId, imagePaths);
      }
      await load();
      await loadDetail(id);
      return true;
    } on CloudApiException catch (e) {
      _error = e.message;
      notifyListeners();
      return false;
    }
  }

  Future<bool> markHarvested(String id, {String? note}) =>
      harvestToInventory(id, isSoftshell: false, note: note);

  Future<bool> exportSoftshell(String id, {String? note}) =>
      harvestToInventory(id, isSoftshell: true, note: note);

  Future<bool> harvestToInventory(
    String id, {
    required bool isSoftshell,
    String? note,
  }) async {
    final crab = getById(id);
    if (allAreasSelected || crab == null || crab.areaId != farmId) return false;
    if (crab.lifeStatus != CrabLifeStatus.raising) {
      _error = 'Chỉ xuất cua đang nuôi';
      notifyListeners();
      return false;
    }
    try {
      final grams = crab.weightGram.round();
      await _api.createHarvestVoucher(
        token,
        harvestDate: DateTime.now(),
        notes: note ??
            (isSoftshell
                ? 'Xuất cua lột ${crab.code}'
                : 'Thu hoạch ${crab.code}'),
        quantity: 1,
        totalWeightKg: grams / 1000,
        farmingAreaId: farmId,
        performedByName: _session.user.displayName,
        lines: [
          {
            'crabId': id,
            'weightGram': grams <= 0 ? 1 : grams,
            'grade': 'A',
            'isSoftshell': isSoftshell,
            'conditionLabel': isSoftshell ? 'Cua lột' : crab.healthStatus.label,
            'result': 'passed',
          },
        ],
      );
      await load();
      await loadDetail(id);
      return true;
    } on CloudApiException catch (e) {
      _error = e.message;
      notifyListeners();
      return false;
    }
  }

  Future<bool> markDead(String id,
      {required String cause, required DateTime date}) async {
    if (!_session.user.isStaff) {
      _error = 'Thao tác này thuộc Farm Staff trên Mobile.';
      return false;
    }
    try {
      await _api.recordMortality(
        token,
        crabId: id,
        cause: 'Unknown',
        at: date,
        notes: cause,
        farmId: farmId,
      );
      await load();
      await loadDetail(id);
      return true;
    } on CloudApiException catch (e) {
      _error = e.message;
      notifyListeners();
      return false;
    }
  }

  // Chỉ giải quyết cua PendingDeath tồn từ luồng cũ; báo chết mới được BE ghi ngay.
  Future<bool> confirmDeath(String crabId, {required bool confirmed}) async {
    if (!canManageCurrentArea || getById(crabId)?.areaId != farmId) {
      _error = 'Chọn khu của cua để xác nhận.';
      return false;
    }
    try {
      await _api.confirmPendingMortality(
        token,
        crabId,
        confirmed: confirmed,
        farmId: farmId,
      );
      await load();
      await loadDetail(crabId);
      return true;
    } on CloudApiException catch (e) {
      _error = e.message;
      notifyListeners();
      return false;
    }
  }

  Future<bool> markMolting(
    String id, {
    required DateTime date,
    String? note,
  }) async {
    if (!_session.user.isStaff) {
      _error = 'Thao tác này thuộc Farm Staff trên Mobile.';
      return false;
    }
    final crab = getById(id);
    if (crab == null) return false;
    final ok = await recordMolt(
      id,
      date: date,
      moltCount: crab.moltCount + 1,
      condition: MoltCondition.normal,
      note: note,
    );
    if (!ok) return false;
    return updateCrab(
      (getById(id) ?? crab).copyWith(
        lifecycleStatus: CrabLifecycleStatus.molting,
        lastMoltDate: date,
        updatedAt: date,
        quickNote: note ?? crab.quickNote,
      ),
    );
  }

  Future<bool> markReadyHarvest(String id) async {
    if (!_session.user.isStaff) {
      _error = 'Thao tác này thuộc Farm Staff trên Mobile.';
      return false;
    }
    final crab = getById(id);
    if (crab == null) return false;
    return updateCrab(
      crab.copyWith(
        developmentStage: CrabDevelopmentStage.harvestReady,
        lifecycleStatus: CrabLifecycleStatus.readyHarvest,
        updatedAt: DateTime.now(),
      ),
    );
  }

  Future<void> transferToBox(
    String id, {
    required String destinationBoxId,
    String? notes,
    String? targetFarmAreaId,
    String? targetRowId,
    String? reasonCode,
    String? reasonText,
    String? note,
  }) async {
    if (!_session.user.isStaff)
      throw CloudApiException('Thao tác này thuộc Farm Staff trên Mobile.');
    final crab = getById(id);
    await _api.transferCrab(
      token,
      crabId: id,
      destinationBoxId: destinationBoxId,
      sourceBoxId: crab?.boxId,
      notes: notes,
      targetFarmAreaId: targetFarmAreaId,
      targetRowId: targetRowId,
      reasonCode: reasonCode,
      reasonText: reasonText,
      note: note,
    );
    await load();
    await loadDetail(id);
  }

  Future<bool> bulkUpdateHealth(
    Iterable<String> ids,
    CrabDisplayHealth health,
  ) async {
    if (!_session.user.isStaff) {
      _error = 'Thao tác này thuộc Farm Staff trên Mobile.';
      return false;
    }
    final mapped = switch (health) {
      CrabDisplayHealth.healthy => CrabHealthStatus.healthy,
      CrabDisplayHealth.monitoring => CrabHealthStatus.monitoring,
      CrabDisplayHealth.alert => CrabHealthStatus.atRisk,
    };
    var ok = true;
    for (final id in ids) {
      final crab = getById(id);
      if (crab == null) continue;
      final saved = await updateCrab(crab.copyWith(healthStatus: mapped));
      if (!saved) ok = false;
    }
    return ok;
  }

  void updateWeight(
    String id, {
    required double weightGram,
    required double shellSizeCm,
    required DateTime measuredAt,
    String? note,
  }) {
    recordHealth(
      id,
      weightGram: weightGram,
      shellSizeCm: shellSizeCm,
      shellCondition: 'Bình thường',
      diseaseNote: 'Không',
      note: note,
      recordedAt: measuredAt,
    );
  }

  void recordDisease(
    String id, {
    required String name,
    required DiseaseSeverity severity,
    required String symptoms,
    required String treatment,
    required DateTime date,
  }) {
    recordHealth(
      id,
      weightGram: getById(id)?.weightGram ?? 0,
      shellSizeCm: getById(id)?.shellSizeCm ?? 0,
      shellCondition: symptoms,
      diseaseNote: '$name ($treatment)',
      recordedAt: date,
    );
  }

  void updateHealthStatus(String id, CrabHealthStatus status) {
    final crab = getById(id);
    if (crab == null) return;
    updateCrab(crab.copyWith(healthStatus: status, updatedAt: DateTime.now()));
  }

  Future<bool> markReadyForSale(String id) async {
    final crab = getById(id);
    if (crab == null) return false;
    return updateCrab(
      crab.copyWith(
        lifeStatus: CrabLifeStatus.readyForSale,
        healthStatus: CrabHealthStatus.good,
        developmentStage: CrabDevelopmentStage.harvestReady,
        updatedAt: DateTime.now(),
      ),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    ++_scopeGeneration;
    super.dispose();
  }

  @Deprecated('Dùng generateNextCodeForBatch')
  String generateDisplayCode() => 'CR-${1000 + _crabs.length}';

  @Deprecated('Dùng API batch')
  String generateNextId(String boxId) => 'legacy-$boxId';
}

double _asDouble(dynamic value) => value is num ? value.toDouble() : 0;
