import 'package:flutter/foundation.dart';

import '../models/auth_models.dart';
import '../models/crab_lot_status.dart';
import '../models/harvest_assignment.dart';
import '../models/crab_lot_inspection_models.dart';
import '../utils/crab_lot_inspection_validator.dart';
import '../models/production_models.dart';
import 'cloud_api_client.dart';
import 'crab_lot_stocking_service.dart';

class CrabLotInboundKpis {
  const CrabLotInboundKpis({
    required this.totalLots,
    required this.approvedLots,
    required this.totalCrabs,
    required this.placedCrabs,
    required this.pendingCrabs,
    required this.rejectedCrabs,
    required this.supplierCount,
    required this.lotsThisMonth,
    required this.crabsThisMonth,
  });

  final int totalLots;
  final int approvedLots;
  final int totalCrabs;
  final int placedCrabs;
  final int pendingCrabs;
  final int rejectedCrabs;
  final int supplierCount;
  final int lotsThisMonth;
  final int crabsThisMonth;

  int get placedPct =>
      totalCrabs <= 0 ? 0 : ((placedCrabs / totalCrabs) * 100).round();
  int get pendingPct =>
      totalCrabs <= 0 ? 0 : ((pendingCrabs / totalCrabs) * 100).round();
  int get rejectedPct =>
      totalCrabs <= 0 ? 0 : ((rejectedCrabs / totalCrabs) * 100).round();
}

/// Loading and execution state for one canonical lot inspection.
enum CrabLotInspectionLoadStatus {
  notLoaded,
  loading,
  loaded,
  unavailable,
  submitting,
  accepted,
  uncertain,
}

/// An immutable inspection snapshot scoped to a single session.
class CrabLotInspectionState {
  const CrabLotInspectionState({
    this.status = CrabLotInspectionLoadStatus.notLoaded,
    this.details,
    this.confirmedResponse,
    this.confirmedStaffAssignment,
    this.error,
  });

  final CrabLotInspectionLoadStatus status;
  final CrabLotInspectionDetails? details;
  final CrabLotDirectInspectionResponse? confirmedResponse;
  final CrabLotInspectionDetails? confirmedStaffAssignment;
  final String? error;

  bool get isLoading => status == CrabLotInspectionLoadStatus.loading;

  bool get isSubmitting => status == CrabLotInspectionLoadStatus.submitting;

  bool get isVerifiedEmpty =>
      status == CrabLotInspectionLoadStatus.loaded &&
      details != null &&
      details!.isEmpty &&
      confirmedResponse == null &&
      confirmedStaffAssignment == null;

  bool get hasAcceptedInspection =>
      confirmedResponse?.isAccepted == true ||
      details?.latestReport?.isAccepted == true;
}

enum CrabLotDirectInspectionOutcome {
  confirmed,
  rejected,
  uncertain,
  scopeChanged,
  alreadySubmitting,
}

/// Separates successful mutation from subsequent cache refresh.
class CrabLotDirectInspectionExecutionResult {
  const CrabLotDirectInspectionExecutionResult({
    required this.outcome,
    this.response,
    this.lot,
    this.details,
    this.message,
    this.refreshComplete = false,
  });

  final CrabLotDirectInspectionOutcome outcome;
  final CrabLotDirectInspectionResponse? response;
  final FarmingBatchRecord? lot;
  final CrabLotInspectionDetails? details;
  final String? message;
  final bool refreshComplete;

  bool get isConfirmed => outcome == CrabLotDirectInspectionOutcome.confirmed;

  bool get requiresRefresh => isConfirmed && !refreshComplete;
}

enum CrabLotStaffAssignmentOutcome {
  confirmed,
  rejected,
  uncertain,
  scopeChanged,
  alreadySubmitting,
}

/// Separates verified assignment from subsequent server refresh.
class CrabLotStaffAssignmentExecutionResult {
  const CrabLotStaffAssignmentExecutionResult({
    required this.outcome,
    this.response,
    this.details,
    this.lot,
    this.message,
    this.refreshComplete = false,
  });

  final CrabLotStaffAssignmentOutcome outcome;
  final CrabLotInspectionDetails? response;
  final CrabLotInspectionDetails? details;
  final FarmingBatchRecord? lot;
  final String? message;
  final bool refreshComplete;

  bool get isConfirmed => outcome == CrabLotStaffAssignmentOutcome.confirmed;

  bool get requiresRefresh => isConfirmed && !refreshComplete;
}

enum CrabLotStaffReviewOutcome {
  confirmed,
  rejected,
  uncertain,
  scopeChanged,
  alreadySubmitting,
}

class CrabLotStaffReviewExecutionResult {
  const CrabLotStaffReviewExecutionResult({
    required this.outcome,
    this.response,
    this.details,
    this.lot,
    this.message,
    this.refreshComplete = false,
  });

  final CrabLotStaffReviewOutcome outcome;
  final CrabLotInspectionDetails? response;
  final CrabLotInspectionDetails? details;
  final FarmingBatchRecord? lot;
  final String? message;
  final bool refreshComplete;

  bool get isConfirmed => outcome == CrabLotStaffReviewOutcome.confirmed;

  bool get requiresRefresh => isConfirmed && !refreshComplete;
}

class CrabLotInboundService extends ChangeNotifier {
  CrabLotInboundService({
    required AuthSession session,
    CloudApiClient? api,
  })  : _session = session,
        _api = api ?? CloudApiClient() {
    stockingService = CrabLotStockingService(session: session, api: _api);
  }

  late final CrabLotStockingService stockingService;
  AuthSession _session;
  final CloudApiClient _api;
  int _generation = 0;

  // Inspection lifetime is independent of ordinary list loading.
  int _inspectionScopeGeneration = 0;
  bool _inspectionDisposed = false;

  final Map<String, CrabLotInspectionState> _inspectionStates = {};
  final Map<String, int> _inspectionReadVersions = {};
  final Set<String> _inspectionExecutionIds = {};

  int get inspectionScopeGeneration => _inspectionScopeGeneration;

  bool isInspectionScopeCurrent(int generation) =>
      !_inspectionDisposed && generation == _inspectionScopeGeneration;

  CrabLotInspectionState inspectionStateFor(String lotId) {
    final lot = findById(lotId);

    if (_inspectionDisposed || lot == null || !canManageLot(lot)) {
      return const CrabLotInspectionState();
    }

    return _inspectionStates[lotId] ?? const CrabLotInspectionState();
  }

  String get areaId => _session.selectedFarm.id;
  bool get allAreasSelected => _session.allAreasSelected;

  bool _inVisibleAreas(FarmingBatchRecord lot) => allAreasSelected
      ? lot.farmingAreaIds.any((id) => _session.farms.any((farm) => farm.id == id))
      : lot.farmingAreaIds.contains(areaId);
  bool canManageLot(FarmingBatchRecord lot) =>
      _session.user.role == UserRoles.farmManager &&
      areaId.isNotEmpty &&
      !lot.isPartialScope &&
      _inVisibleAreas(lot) &&
      lot.farmingAreaIds.every((id) => _session.farms.any((f) => f.id == id));

  /// Metadata editing does not perform a workflow transition.
  /// Backend validation remains responsible for protected fields.
  bool canEditLot(FarmingBatchRecord lot) =>
      canManageLot(lot) &&
      !lot.isClosed &&
      lot.workflowStatus == CrabLotWorkflowStatus.pending &&
      lot.stockedAt == null &&
      lot.registeredQuantity == 0 &&
      (_inspectionStates[lot.id]?.isVerifiedEmpty ?? false);

  /// Generic lot photos are separate from inspection evidence.
  bool canUploadLotPhotos(FarmingBatchRecord lot) => canEditLot(lot);

  /// Preliminary UI eligibility only.
  /// The DTO cannot prove canonical workflow provenance or
  /// whether approved summaries and harvest reservations exist.
  bool canCloseLot(FarmingBatchRecord lot) {
    if (!canManageLot(lot) ||
        lot.isClosed ||
        lot.stockedAt == null ||
        !lot.hasKnownWorkflowStatus) {
      return false;
    }

    final status = lot.workflowStatus;

    if (status == CrabLotWorkflowStatus.cancelled ||
        status == CrabLotWorkflowStatus.pendingApproval) {
      return false;
    }

    // Preserve legacy closure compatibility.
    // Backend rejects unfinished canonical stocking workflows.
    return status == CrabLotWorkflowStatus.pending ||
        status == CrabLotWorkflowStatus.allocating ||
        status == CrabLotWorkflowStatus.completed;
  }

  /// A zero registered count is necessary but does not prove
  /// that the lot has no inspection assignment.
  /// Backend performs the final deletion authorization.
  bool canDeleteLot(FarmingBatchRecord lot) => canEditLot(lot);

  bool _guard(String id) {
    final lot = findById(id);
    if (lot != null && canManageLot(lot) && !lot.isClosed) return true;
    _error = 'Lô không thuộc phạm vi quản lý đầy đủ của khu hiện tại.';
    notifyListeners();
    return false;
  }

  List<FarmingBatchRecord> _lots = [];
  bool _loading = false;
  String? _error;
  String _search = '';
  CrabLotWorkflowStatus? _statusFilter;
  DateTime? _from;
  DateTime? _to;
  String _supplierFilter = '';
  CrabLotSort _sort = CrabLotSort.newest;
  CrabLotProgressBand _progressBand = CrabLotProgressBand.all;
  int? _qtyMin;
  int? _qtyMax;
  int _pageSize = 10;
  int _page = 0;

  bool get loading => _loading;
  String? get error => _error;
  String get search => _search;
  CrabLotWorkflowStatus? get statusFilter => _statusFilter;
  DateTime? get from => _from;
  DateTime? get to => _to;
  String get supplierFilter => _supplierFilter;
  CrabLotSort get sort => _sort;
  CrabLotProgressBand get progressBand => _progressBand;
  int? get qtyMin => _qtyMin;
  int? get qtyMax => _qtyMax;
  int get currentPage => _page;
  int get pageSize => _pageSize;
  List<FarmingBatchRecord> get lots => List.unmodifiable(_lots);

  String get token => _session.token;
  Future<Map<String, dynamic>> loadActivityHistory(String lotId, int offset) =>
      _api.fetchCrabLotActivityHistory(token, lotId, offset);

  String inspectionAreaName(String id) =>
      _session.farms.where((f) => f.id == id).map((f) => f.name).firstOrNull ?? id;
  Future<List<HarvestAssignmentStaff>> fetchAreaInspectionStaff(String area) =>
      _api.fetchHarvestAssignmentStaff(token, farmingAreaId: area);
  Future<List<Map<String, dynamic>>> fetchAreaInspections(String lot) => _api.fetchAreaInspections(token, lot);
  Future<Map<String, int>> loadInspectedAreaCapacity(FarmingBatchRecord lot) async {
    final generation = inspectionScopeGeneration;
    if (!canManageLot(lot)) throw StateError('Không có quyền quản lý lô.');
    final ids = lot.farmingAreaIds.map((id) => id.toLowerCase()).toSet();
    final capacity = await _api.fetchImportCapacity(token, ids, lotId: lot.id);
    if (!isInspectionScopeCurrent(generation)) {
      throw StateError('Phạm vi quản lý đã thay đổi.');
    }
    return capacity;
  }

  Future<({int available, int total})> loadDirectInspectionCapacity(
      FarmingBatchRecord lot) async {
    final generation = inspectionScopeGeneration;
    if (!canManageLot(lot)) throw StateError('Không có quyền quản lý lô.');
    var total = 0;
    final available = await _api.fetchImportCapacity(
      token, lot.farmingAreaIds.map((id) => id.toLowerCase()).toSet(),
      lotId: lot.id, onTotalBoxes: (value) => total = value,
    );
    if (!isInspectionScopeCurrent(generation)) {
      throw StateError('Phạm vi quản lý đã thay đổi.');
    }
    return (available: available.values.fold(0, (sum, count) => sum + count), total: total);
  }

  Future<void> assignAreaInspection(String lot, String area, String staff, int? version) =>
      _api.assignAreaInspection(token, lot, area, staff, version);
  Future<void> submitOwnAreaInspection(String lot, String area, Map<String, dynamic> payload) =>
      _api.submitOwnAreaInspection(token, lot, area, payload);
  Future<void> decideAreaInspection(String lot, String area, int version,
      String decision, int accepted, String notes) =>
      _api.decideAreaInspection(token, lot, area, version, decision, accepted, notes);

  Future<void> reviewAreaInspection(String lot, String area, int version, bool accept, String notes) =>
      _api.reviewAreaInspection(token, lot, area, version, accept, notes);
  String get currentUserId => _session.user.id;
  String get currentUserDisplayName {
    final name = _session.user.displayName.trim();
    if (name.isNotEmpty) return name;
    final username = _session.user.username?.trim();
    return username == null || username.isEmpty ? 'Quản lý' : username;
  }

  bool get hasActiveFilters =>
      _search.trim().isNotEmpty ||
      _statusFilter != null ||
      _from != null ||
      _to != null ||
      _supplierFilter.isNotEmpty ||
      _progressBand != CrabLotProgressBand.all ||
      _qtyMin != null ||
      _qtyMax != null;

  void updateSession(AuthSession session) {
    ++_inspectionScopeGeneration;
    _inspectionStates.clear();
    _inspectionReadVersions.clear();
    _inspectionExecutionIds.clear();
    ++_generation;
    _loading = false;
    _error = null;
    _session = session;
    _lots = [];
    _page = 0;
    stockingService.updateSession(session);
    notifyListeners();
  }

  List<String> get supplierOptions {
    final names = _lots
        .map((l) => l.supplierName?.trim() ?? '')
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    return names;
  }

  Map<CrabLotWorkflowStatus, int> get workflowCounts {
    final counts = <CrabLotWorkflowStatus, int>{};
    final counted = <String>{};
    for (final lot in _lots) {
      if (!counted.add(lot.id)) continue;
      final status = switch (lot.inboundDisplayStatus) {
        CrabLotWorkflowStatus.inspecting => CrabLotWorkflowStatus.pending,
        CrabLotWorkflowStatus.pendingApproval => CrabLotWorkflowStatus.allocating,
        final status => status,
      };
      counts.update(status, (total) => total + 1, ifAbsent: () => 1);
    }
    return counts;
  }

  CrabLotInboundKpis get kpis {
    final now = DateTime.now();
    var lotsThisMonth = 0;
    var approvedLots = 0;
    var crabsThisMonth = 0;
    var totalCrabs = 0;
    var placed = 0;
    var pending = 0;
    var rejected = 0;
    final suppliers = <String>{};

    for (final lot in _lots) {
      final workflow = lot.displayWorkflowStatus;
      if (workflow == CrabLotWorkflowStatus.pendingStocking ||
          workflow == CrabLotWorkflowStatus.allocating ||
          workflow == CrabLotWorkflowStatus.pendingApproval ||
          workflow == CrabLotWorkflowStatus.completed) {
        approvedLots++;
      }
      totalCrabs += lot.initialQuantity;
      placed += lot.placedCount;
      pending += lot.remainingCount;
      rejected += lot.rejectedCount;
      final s = lot.supplierName?.trim();
      if (s != null && s.isNotEmpty) suppliers.add(s);
      if (lot.startDate.year == now.year && lot.startDate.month == now.month) {
        lotsThisMonth++;
        crabsThisMonth += lot.initialQuantity;
      }
    }

    return CrabLotInboundKpis(
      totalLots: _lots.length,
      approvedLots: approvedLots,
      totalCrabs: totalCrabs,
      placedCrabs: placed,
      pendingCrabs: pending,
      rejectedCrabs: rejected,
      supplierCount: suppliers.length,
      lotsThisMonth: lotsThisMonth,
      crabsThisMonth: crabsThisMonth,
    );
  }

  List<FarmingBatchRecord> get filtered {
    final q = _search.trim().toLowerCase();
    final list = _lots.where((lot) {
      if (_statusFilter != null &&
          (lot.isClosed || lot.inboundDisplayStatus != _statusFilter)) {
        return false;
      }
      if (_supplierFilter.isNotEmpty &&
          (lot.supplierName ?? '').trim() != _supplierFilter) {
        return false;
      }
      if (_from != null) {
        final d = DateTime(
            lot.startDate.year, lot.startDate.month, lot.startDate.day);
        final f = DateTime(_from!.year, _from!.month, _from!.day);
        if (d.isBefore(f)) return false;
      }
      if (_to != null) {
        final d = DateTime(
            lot.startDate.year, lot.startDate.month, lot.startDate.day);
        final t = DateTime(_to!.year, _to!.month, _to!.day);
        if (d.isAfter(t)) return false;
      }
      if (_qtyMin != null && lot.initialQuantity < _qtyMin!) return false;
      if (_qtyMax != null && lot.initialQuantity > _qtyMax!) return false;
      if (!_progressBand.matches(lot.allocationPercent)) return false;
      if (q.isEmpty) return true;
      return lot.batchCode.toLowerCase().contains(q) ||
          (lot.name ?? '').toLowerCase().contains(q) ||
          (lot.supplierName ?? '').toLowerCase().contains(q);
    }).toList();

    list.sort((a, b) {
      final order = switch (_sort) {
        CrabLotSort.newest =>
          (b.importedAt ?? b.startDate).compareTo(a.importedAt ?? a.startDate),
        CrabLotSort.oldest =>
          (a.importedAt ?? a.startDate).compareTo(b.importedAt ?? b.startDate),
        CrabLotSort.qtyHigh => b.initialQuantity.compareTo(a.initialQuantity),
        CrabLotSort.qtyLow => a.initialQuantity.compareTo(b.initialQuantity),
        CrabLotSort.progress => b.allocationPercent.compareTo(a.allocationPercent),
      };
      return order != 0 ? order : a.id.compareTo(b.id);
    });
    return list;
  }

  int get filteredCount => filtered.length;

  int get totalPages =>
      filteredCount == 0 ? 1 : (filteredCount / _pageSize).ceil().clamp(1, 999);

  List<FarmingBatchRecord> get paged {
    final list = filtered;
    final start = _page * _pageSize;
    if (start >= list.length) return [];
    return list.sublist(start, (start + _pageSize).clamp(0, list.length));
  }

  FarmingBatchRecord? findById(String id) {
    for (final lot in _lots) {
      if (lot.id == id) return lot;
    }
    return null;
  }

  void setSearch(String value) {
    _search = value;
    _page = 0;
    notifyListeners();
  }

  void setStatusFilter(CrabLotWorkflowStatus? value) {
    _statusFilter = value;
    _page = 0;
    notifyListeners();
  }

  void setDateRange(DateTime? from, DateTime? to) {
    _from = from;
    _to = to;
    _page = 0;
    notifyListeners();
  }

  void setSupplierFilter(String value) {
    _supplierFilter = value;
    _page = 0;
    notifyListeners();
  }

  void setSort(CrabLotSort value) {
    _sort = value;
    _page = 0;
    notifyListeners();
  }

  void setProgressBand(CrabLotProgressBand value) {
    _progressBand = value;
    _page = 0;
    notifyListeners();
  }

  void setQtyRange(int? min, int? max) {
    _qtyMin = min;
    _qtyMax = max;
    _page = 0;
    notifyListeners();
  }

  void setPageSize(int value) {
    _pageSize = value;
    _page = 0;
    notifyListeners();
  }

  void goToPage(int page) {
    _page = page.clamp(0, totalPages - 1);
    notifyListeners();
  }

  void clearFilters() {
    _search = '';
    _statusFilter = null;
    _from = null;
    _to = null;
    _supplierFilter = '';
    _progressBand = CrabLotProgressBand.all;
    _qtyMin = null;
    _qtyMax = null;
    _page = 0;
    notifyListeners();
  }

  /// Local eligibility is preliminary; backend authorization is final.
  bool canDirectInspectLot(FarmingBatchRecord lot) {
    if (_inspectionDisposed ||
        _inspectionExecutionIds.contains(lot.id) ||
        !canManageLot(lot) ||
        _session.token.trim().isEmpty ||
        !_session.farms.any((farm) => farm.id == areaId)) {
      return false;
    }

    // Never authorize using a stale object held by a widget.
    final current = findById(lot.id);

    if (current == null ||
        !canManageLot(current) ||
        current.isPartialScope ||
        current.workflowStatus != CrabLotWorkflowStatus.pending ||
        current.isClosed ||
        current.stockedAt != null ||
        current.registeredQuantity != 0) {
      return false;
    }

    final state = inspectionStateFor(current.id);
    final details = state.details;

    return details != null &&
        (state.isVerifiedEmpty || _canTakeOverInspection(details)) &&
        details.crabLotId == current.id &&
        const {'Pending', 'PendingInspection', 'Inspecting'}.contains(details.crabLotStatus) &&
        details.declaredQuantity == current.initialQuantity &&
        details.declaredDeadOnArrival == current.deadOnArrival;
  }

  /// Legacy assignment must never replace an existing inspection.
  bool canAssignStaffInspection(FarmingBatchRecord lot) =>
      canDirectInspectLot(lot) && inspectionStateFor(lot.id).isVerifiedEmpty;

  /// Load active Staff names from every authorized area of the lot.
  ///
  /// Results are display data and advisory candidates. The backend remains
  /// responsible for final assignment eligibility and ownership checks.
  Future<List<HarvestAssignmentStaff>> loadInspectionStaffCandidates(
    String lotId, {
    required int expectedScopeGeneration,
  }) async {
    if (!isInspectionScopeCurrent(expectedScopeGeneration)) {
      throw StateError('Inspection scope changed.');
    }

    final lot = findById(lotId);

    if (lot == null || !canManageLot(lot)) {
      throw StateError('The lot is outside the current manager scope.');
    }

    final executionToken = token;
    final areaIds = lot.farmingAreaIds.toSet();

    if (areaIds.isEmpty || areaIds.any((id) => id.trim().isEmpty)) {
      throw StateError('Invalid lot farming areas.');
    }

    void requireCurrentScope() {
      final current = findById(lotId);

      if (!isInspectionScopeCurrent(expectedScopeGeneration) ||
          token != executionToken ||
          current == null ||
          !canManageLot(current) ||
          current.farmingAreaIds.toSet().length != areaIds.length ||
          !current.farmingAreaIds.toSet().containsAll(areaIds)) {
        throw StateError('Inspection assignment scope changed.');
      }
    }

    final candidates = <String, HarvestAssignmentStaff>{};

    for (final farmingAreaId in areaIds) {
      requireCurrentScope();

      final staff = await _api.fetchHarvestAssignmentStaff(
        executionToken,
        farmingAreaId: farmingAreaId,
      );

      requireCurrentScope();

      for (final item in staff) {
        if (CrabLotInspectionValidator.validateStaffUserId(item.id) != null) {
          continue;
        }

        candidates.putIfAbsent(
          item.id.toLowerCase(),
          () => item,
        );
      }
    }

    requireCurrentScope();

    final result = candidates.values.toList()
      ..sort((first, second) {
        final comparison = first.fullName.toLowerCase().compareTo(
              second.fullName.toLowerCase(),
            );

        return comparison != 0 ? comparison : first.id.compareTo(second.id);
      });

    return List<HarvestAssignmentStaff>.unmodifiable(result);
  }

  /// Local UI eligibility for accepting a Staff inspection report.
  ///
  /// The mutation executor must repeat the authorization checks
  /// against fresh server snapshots under the per-lot lock.
  bool canReviewStaffInspection(FarmingBatchRecord lot) {
    if (_inspectionDisposed ||
        _inspectionExecutionIds.contains(lot.id) ||
        _session.token.trim().isEmpty ||
        !_session.farms.any((farm) => farm.id == areaId) ||
        !_canReadInspection(lot.id)) {
      return false;
    }

    final current = findById(lot.id);
    final state = _inspectionStates[lot.id];
    final details = state?.details;

    if (current == null ||
        state == null ||
        state.status != CrabLotInspectionLoadStatus.loaded ||
        state.error != null ||
        state.confirmedResponse != null ||
        details == null) {
      return false;
    }

    // Never authorize from a stale widget-owned lot.
    if (!_isStaffInspectionReviewCandidate(current, details) ||
        !_isStaffInspectionReviewCandidate(lot, details)) {
      return false;
    }

    final currentAreas = current.farmingAreaIds.toSet();
    final visibleAreas = lot.farmingAreaIds.toSet();

    return currentAreas.length == visibleAreas.length &&
        currentAreas.containsAll(visibleAreas);
  }

  /// Review eligibility shared by UI checks and mutation preflight.
  ///
  /// Deliberately independent of the execution lock so the mutation
  /// executor can invoke it after acquiring that lock.
  bool _isStaffInspectionReviewCandidate(
    FarmingBatchRecord lot,
    CrabLotInspectionDetails details,
  ) {
    bool sameId(String first, String second) =>
        first.toLowerCase() == second.toLowerCase();

    final managerId = _session.user.id;
    final assignment = details.assignment;
    final report = details.latestReport;

    // Use the verified Desktop lifecycle contract.
    if (_inspectionDisposed ||
        _session.token.trim().isEmpty ||
        managerId.trim().isEmpty ||
        !_session.farms.any((farm) => farm.id == areaId) ||
        !canManageLot(lot) ||
        lot.isPartialScope ||
        lot.workflowStatus != CrabLotWorkflowStatus.pending ||
        lot.isClosed ||
        lot.stockedAt != null ||
        lot.registeredQuantity != 0 ||
        lot.initialQuantity <= 0 ||
        lot.deadOnArrival < 0 ||
        lot.deadOnArrival > lot.initialQuantity ||
        !sameId(details.crabLotId, lot.id) ||
        !const {'Pending', 'PendingInspection', 'Inspecting'}.contains(details.crabLotStatus) ||
        details.declaredQuantity != lot.initialQuantity ||
        details.declaredDeadOnArrival != lot.deadOnArrival ||
        assignment == null ||
        report == null) {
      return false;
    }

    if (assignment.inspectionMode != 'StaffInspection' ||
        assignment.status != 'Assigned' ||
        !sameId(assignment.crabLotId, lot.id) ||
        !sameId(assignment.responsibleManagerId, managerId) ||
        sameId(assignment.inspectorUserId, managerId) ||
        assignment.concurrencyVersion < 0 ||
        report.status != 'Submitted' ||
        !sameId(report.inspectionAssignmentId, assignment.id) ||
        !sameId(report.inspectorUserId, assignment.inspectorUserId) ||
        report.reviewedAt != null ||
        report.reviewedByUserId != null ||
        report.revisionNumber < 1 ||
        report.concurrencyVersion < 0 ||
        report.concurrencyVersion >=
            CrabLotInspectionValidator.maxSafeConcurrencyVersion ||
        report.declaredQuantity != details.declaredQuantity ||
        report.declaredDeadOnArrival != details.declaredDeadOnArrival) {
      return false;
    }

    for (final id in [
      lot.id,
      managerId,
      assignment.id,
      assignment.inspectorUserId,
      report.id,
    ]) {
      if (CrabLotInspectionValidator.validateStaffUserId(id) != null) {
        return false;
      }
    }

    if (assignment.farmingAreaId != null &&
        !lot.farmingAreaIds.any(
          (id) => sameId(id, assignment.farmingAreaId!),
        )) {
      return false;
    }

    final matchingReports = details.reports
        .where(
          (item) => sameId(item.id, report.id),
        )
        .toList();

    if (matchingReports.length != 1) {
      return false;
    }

    final historical = matchingReports.single;

    if (historical.status != report.status ||
        historical.revisionNumber != report.revisionNumber ||
        historical.concurrencyVersion != report.concurrencyVersion ||
        historical.result != report.result ||
        historical.declaredQuantity != report.declaredQuantity ||
        historical.declaredDeadOnArrival != report.declaredDeadOnArrival ||
        historical.actualQuantity != report.actualQuantity ||
        historical.actualDeadOnArrival != report.actualDeadOnArrival ||
        historical.actualLiveQuantity != report.actualLiveQuantity ||
        historical.conditionNotes != report.conditionNotes ||
        historical.rejectionReason != report.rejectionReason ||
        !sameId(
          historical.inspectionAssignmentId,
          assignment.id,
        ) ||
        !sameId(historical.inspectorUserId, assignment.inspectorUserId)) {
      return false;
    }

    if (details.reports.any(
      (item) =>
          !sameId(item.inspectionAssignmentId, assignment.id) ||
          item.revisionNumber > report.revisionNumber ||
          (item.revisionNumber == report.revisionNumber &&
              !sameId(item.id, report.id)),
    )) {
      return false;
    }

    // Historical Staff membership is not revalidated.
    // Final review authorization belongs to the backend.
    return true;
  }

  bool _canReadInspection(String lotId) {
    if (_inspectionDisposed ||
        lotId.trim().isEmpty ||
        _session.token.trim().isEmpty) {
      return false;
    }

    final lot = findById(lotId);

    return lot != null &&
        canManageLot(lot) &&
        _session.farms.any((farm) => farm.id == areaId);
  }

  bool _isInspectionReadCurrent(
    String lotId,
    int generation,
    int version,
  ) =>
      isInspectionScopeCurrent(generation) &&
      _inspectionReadVersions[lotId] == version &&
      _canReadInspection(lotId);

  /// Read-only inspection loading with session and request isolation.
  ///
  /// Failed or malformed GET responses must not enable submission.
  Future<CrabLotInspectionDetails?> loadInspectionDetails(
    String lotId, {
    bool force = false,
  }) async {
    if (!_canReadInspection(lotId) || _inspectionExecutionIds.contains(lotId)) {
      return null;
    }

    final previous = inspectionStateFor(lotId);

    // Execution owns the state while a POST is in progress.
    if (previous.isSubmitting || previous.isLoading) {
      return null;
    }

    if (!force && previous.status == CrabLotInspectionLoadStatus.loaded) {
      return previous.details;
    }

    final generation = _inspectionScopeGeneration;
    final version = (_inspectionReadVersions[lotId] ?? 0) + 1;

    _inspectionReadVersions[lotId] = version;

    _inspectionStates[lotId] = CrabLotInspectionState(
      status: CrabLotInspectionLoadStatus.loading,
      details: previous.details,
      confirmedResponse: previous.confirmedResponse,
      confirmedStaffAssignment: previous.confirmedStaffAssignment,
    );

    notifyListeners();

    try {
      // A synchronous listener may have changed the active session.
      if (!_isInspectionReadCurrent(lotId, generation, version)) {
        return null;
      }

      final details = await _api.fetchCrabLotInspectionDetails(
        token,
        lotId,
      );

      if (!_isInspectionReadCurrent(lotId, generation, version)) {
        return null;
      }

      final confirmed = previous.confirmedResponse;

      // An empty read after an ambiguous mutation does not by
      // itself prove that the original POST cannot still commit.
      if (previous.status == CrabLotInspectionLoadStatus.uncertain &&
          details.isEmpty) {
        _inspectionStates[lotId] = CrabLotInspectionState(
          status: CrabLotInspectionLoadStatus.uncertain,
          details: details,
          error: previous.error,
        );

        notifyListeners();
        return details;
      }

      final confirmedStaff = previous.confirmedStaffAssignment;

      // A confirmed Staff review must never be replaced by an
      // older Submitted report or an empty assignment snapshot.
      if ((confirmedStaff?.latestReport?.isAccepted == true ||
              confirmedStaff?.latestReport?.status == 'ChangesRequested') &&
          !_preservesConfirmedStaffReview(confirmedStaff!, details)) {
        throw const FormatException(
          'Confirmed Staff review is not yet reconciled.',
        );
      }

      if (confirmedStaff != null &&
          (details.assignment == null ||
              details.assignment!.id != confirmedStaff.assignment?.id ||
              details.assignment!.inspectionMode != 'StaffInspection')) {
        throw const FormatException(
          'Confirmed Staff assignment is not yet reconciled.',
        );
      }

      // A confirmed mutation cannot be replaced by an empty GET.
      if (confirmed != null &&
          (details.assignment?.id != confirmed.inspectionAssignmentId ||
              !details.reports.any(
                    (report) => report.id == confirmed.id && report.isAccepted,
                  ) &&
                  !(details.latestReport?.id == confirmed.id &&
                      details.latestReport?.isAccepted == true))) {
        throw const FormatException(
          'Confirmed inspection is not yet reconciled.',
        );
      }

      _inspectionStates[lotId] = CrabLotInspectionState(
        status: CrabLotInspectionLoadStatus.loaded,
        details: details,
        confirmedResponse: confirmed,
        confirmedStaffAssignment: confirmedStaff,
      );

      notifyListeners();
      return details;
    } catch (e) {
      if (!_isInspectionReadCurrent(lotId, generation, version)) {
        return null;
      }

      final confirmed = previous.confirmedResponse;

      _inspectionStates[lotId] = CrabLotInspectionState(
        status: confirmed != null ||
                previous.confirmedStaffAssignment?.latestReport?.isAccepted ==
                    true
            ? CrabLotInspectionLoadStatus.accepted
            : previous.status == CrabLotInspectionLoadStatus.uncertain
                ? CrabLotInspectionLoadStatus.uncertain
                : CrabLotInspectionLoadStatus.unavailable,
        confirmedResponse: confirmed,
        confirmedStaffAssignment: previous.confirmedStaffAssignment,
        details: previous.details ?? previous.confirmedStaffAssignment,
        error: e is CloudApiException ? e.message : '$e',
      );

      notifyListeners();
      return null;
    } finally {
      // If a lot leaves the current authorized cache while loading,
      // do not leave a permanently stuck loading entry.
      if (isInspectionScopeCurrent(generation) &&
          _inspectionReadVersions[lotId] == version &&
          !_canReadInspection(lotId)) {
        final state = _inspectionStates[lotId];

        if (state?.confirmedResponse != null ||
            previous.confirmedStaffAssignment != null ||
            previous.status == CrabLotInspectionLoadStatus.uncertain) {
          _inspectionStates[lotId] = CrabLotInspectionState(
            status: state?.confirmedResponse != null
                ? CrabLotInspectionLoadStatus.accepted
                : CrabLotInspectionLoadStatus.uncertain,
            confirmedResponse: state?.confirmedResponse,
            confirmedStaffAssignment: previous.confirmedStaffAssignment,
            details: previous.confirmedStaffAssignment == null
                ? null
                : previous.details ?? previous.confirmedStaffAssignment,
            error: previous.error,
          );
        } else {
          _inspectionStates.remove(lotId);
        }

        _inspectionReadVersions.remove(lotId);
      }
    }
  }

  // Execution identity must survive ordinary lot-cache refreshes.
  // Lot authorization is checked separately before mutation.
  bool _isInspectionExecutionCurrent(
    String lotId,
    int generation,
  ) =>
      isInspectionScopeCurrent(generation) &&
      _inspectionExecutionIds.contains(lotId);

  bool _canTakeOverInspection(CrabLotInspectionDetails details) {
    final assignment = details.assignment;
    if (assignment == null || assignment.inspectionMode != 'StaffInspection' ||
        assignment.responsibleManagerId != _session.user.id) return false;
    return (assignment.status == 'Assigned' && details.latestReport == null) ||
        (assignment.status == 'Completed' &&
            details.latestReport?.status == 'ChangesRequested');
  }

  bool _isDirectInspectionCandidate(
    FarmingBatchRecord lot,
    CrabLotInspectionDetails details,
  ) {
    return canManageLot(lot) &&
        !lot.isPartialScope &&
        lot.workflowStatus == CrabLotWorkflowStatus.pending &&
        !lot.isClosed &&
        lot.stockedAt == null &&
        lot.registeredQuantity == 0 &&
        lot.initialQuantity > 0 &&
        lot.deadOnArrival >= 0 &&
        lot.deadOnArrival <= lot.initialQuantity &&
        details.crabLotId == lot.id &&
        const {'Pending', 'PendingInspection', 'Inspecting'}.contains(details.crabLotStatus) &&
        details.declaredQuantity == lot.initialQuantity &&
        details.declaredDeadOnArrival == lot.deadOnArrival &&
        (details.isEmpty || _canTakeOverInspection(details));
  }

  String _inspectionError(Object error) =>
      error is CloudApiException ? error.message : '$error';

  /// Perform Manager Direct Inspection exactly once per execution.
  ///
  /// Validation and preflight reads occur under a per-lot lock.
  /// Backend acceptance is retained independently of refresh success.
  Future<CrabLotDirectInspectionExecutionResult> executeDirectInspection(
    String lotId,
    CreateDirectCrabLotInspectionRequest request, {
    required int expectedScopeGeneration,
  }) async {
    const scopeChanged = CrabLotDirectInspectionExecutionResult(
      outcome: CrabLotDirectInspectionOutcome.scopeChanged,
      message: 'Inspection scope changed.',
    );

    if (!isInspectionScopeCurrent(expectedScopeGeneration)) {
      return scopeChanged;
    }

    if (_inspectionExecutionIds.contains(lotId)) {
      return const CrabLotDirectInspectionExecutionResult(
        outcome: CrabLotDirectInspectionOutcome.alreadySubmitting,
        message: 'An inspection is already being submitted.',
      );
    }

    final current = findById(lotId);

    if (current == null || !canDirectInspectLot(current)) {
      return const CrabLotDirectInspectionExecutionResult(
        outcome: CrabLotDirectInspectionOutcome.rejected,
        message: 'This lot is not eligible for direct inspection.',
      );
    }

    final initialError = CrabLotInspectionValidator.validateRequest(request);

    if (initialError != null) {
      return CrabLotDirectInspectionExecutionResult(
        outcome: CrabLotDirectInspectionOutcome.rejected,
        message: initialError,
      );
    }

    final generation = _inspectionScopeGeneration;
    final executionToken = token;

    // Acquire synchronously before the first await or notification.
    _inspectionExecutionIds.add(lotId);

    _inspectionReadVersions[lotId] = (_inspectionReadVersions[lotId] ?? 0) + 1;

    _inspectionStates[lotId] = const CrabLotInspectionState(
      status: CrabLotInspectionLoadStatus.submitting,
    );

    bool postStarted = false;
    CrabLotDirectInspectionResponse? confirmed;
    FarmingBatchRecord? refreshedLot;
    CrabLotInspectionDetails? refreshedDetails;
    bool refreshComplete = false;
    String? failure;

    bool scopeCurrent() =>
        _isInspectionExecutionCurrent(lotId, generation) &&
        token == executionToken;

    try {
      notifyListeners();

      if (!scopeCurrent()) return scopeChanged;

      if (!_canReadInspection(lotId)) {
        throw StateError(
          'The lot is no longer available for inspection.',
        );
      }

      final freshLot = await _api.fetchCrabLot(
        executionToken,
        lotId,
      );

      if (!scopeCurrent()) return scopeChanged;

      if (freshLot.id != lotId || !canManageLot(freshLot)) {
        throw StateError('Fresh lot is outside the inspection scope.');
      }

      final freshDetails = await _api.fetchCrabLotInspectionDetails(
        executionToken,
        lotId,
      );

      if (!scopeCurrent()) return scopeChanged;

      if (!_isDirectInspectionCandidate(freshLot, freshDetails)) {
        throw StateError(
          'The lot is no longer eligible for direct inspection.',
        );
      }

      final validationError = CrabLotInspectionValidator.validateRequest(
        request,
        registeredLotImageUrls: freshLot.imageUrls,
      );

      if (validationError != null) {
        throw ArgumentError(validationError);
      }

      // Send only the exact backend request contract.
      // Evidence strings are preserved, with duplicates removed.
      final canonicalRequest = CreateDirectCrabLotInspectionRequest(
        actualQuantity: request.actualQuantity,
        actualDeadOnArrival: request.actualDeadOnArrival,
        result: request.result,
        healthyQuantity: request.healthyQuantity,
        weakQuantity: request.weakQuantity,
        injuredQuantity: request.injuredQuantity,
        acceptedQuantity: request.acceptedQuantity,
        conditionNotes: request.conditionNotes,
        rejectionReason: request.rejectionReason,
        evidenceUrls: CrabLotInspectionValidator.distinctEvidenceUrls(
          request.evidenceUrls,
        ),
      );

      if (!scopeCurrent()) return scopeChanged;

      // Recheck current local authorization immediately before POST.
      // Once POST starts, retain its outcome independently of the cache.
      if (!_canReadInspection(lotId) ||
          !_isDirectInspectionCandidate(freshLot, freshDetails)) {
        throw StateError(
          'Inspection authorization or lot eligibility changed.',
        );
      }

      postStarted = true;

      confirmed = await _api.createDirectCrabLotInspection(
        executionToken,
        lotId,
        canonicalRequest,
      );

      if (!scopeCurrent()) return scopeChanged;

      final previousReport = freshDetails.latestReport;
      final expectedRevision =
          previousReport?.status == 'ChangesRequested'
              ? previousReport!.revisionNumber + 1
              : 1;

      if (confirmed.inspectorUserId != _session.user.id ||
          confirmed.responsibleManagerId != _session.user.id ||
          confirmed.revisionNumber != expectedRevision ||
          confirmed.declaredQuantity != freshLot.initialQuantity ||
          confirmed.declaredDeadOnArrival != freshLot.deadOnArrival) {
        confirmed = null;

        throw const FormatException(
          'Inspection actor or declared data could not be verified.',
        );
      }

      // Persist the verified acceptance before any further await.
      _inspectionStates[lotId] = CrabLotInspectionState(
        status: CrabLotInspectionLoadStatus.accepted,
        confirmedResponse: confirmed,
      );

      notifyListeners();

      if (!scopeCurrent()) return scopeChanged;

      // Refresh failures are not mutation failures.
      try {
        final lot = await _api.fetchCrabLot(
          executionToken,
          lotId,
        );

        if (!scopeCurrent()) return scopeChanged;

        if (lot.id != lotId || !canManageLot(lot)) {
          throw const FormatException(
            'Refreshed lot is outside the inspection scope.',
          );
        }

        final details = await _api.fetchCrabLotInspectionDetails(
          executionToken,
          lotId,
        );

        if (!scopeCurrent()) return scopeChanged;

        final response = confirmed;

        final report = details.latestReport;

        if (details.assignment?.id != response.inspectionAssignmentId ||
            report == null ||
            report.id != response.id ||
            !report.isAccepted ||
            report.actualQuantity != response.actualQuantity ||
            report.actualDeadOnArrival != response.actualDeadOnArrival ||
            report.result != response.result ||
            details.crabLotStatus != response.crabLotStatus ||
            (response.result == CrabLotInspectionResult.good
                ? lot.workflowStatus != CrabLotWorkflowStatus.allocating
                : lot.workflowStatus != CrabLotWorkflowStatus.cancelled) ||
            lot.initialQuantity != response.declaredQuantity ||
            lot.deadOnArrival != response.declaredDeadOnArrival) {
          throw const FormatException(
            'Accepted inspection refresh is not yet consistent.',
          );
        }

        refreshedLot = lot;
        refreshedDetails = details;
        refreshComplete = true;

        // Invalidate ordinary list reads started before this
        // authoritative mutation refresh.
        ++_generation;
        _loading = false;

        _lots = [
          lot,
          ..._lots.where((item) => item.id != lotId),
        ];
      } catch (error) {
        failure = _inspectionError(error);
      }

      if (!scopeCurrent()) return scopeChanged;

      _inspectionStates[lotId] = CrabLotInspectionState(
        status: CrabLotInspectionLoadStatus.accepted,
        confirmedResponse: confirmed,
        details: refreshedDetails,
        error: failure,
      );

      return CrabLotDirectInspectionExecutionResult(
        outcome: CrabLotDirectInspectionOutcome.confirmed,
        response: confirmed,
        lot: refreshedLot,
        details: refreshedDetails,
        refreshComplete: refreshComplete,
        message: failure,
      );
    } catch (error) {
      if (!scopeCurrent()) return scopeChanged;

      failure = _inspectionError(error);

      if (confirmed != null) {
        // Never turn verified acceptance into a retryable failure.
        _inspectionStates[lotId] = CrabLotInspectionState(
          status: CrabLotInspectionLoadStatus.accepted,
          confirmedResponse: confirmed,
          error: failure,
        );

        return CrabLotDirectInspectionExecutionResult(
          outcome: CrabLotDirectInspectionOutcome.confirmed,
          response: confirmed,
          message: failure,
        );
      }

      _inspectionStates[lotId] = CrabLotInspectionState(
        status: postStarted
            ? CrabLotInspectionLoadStatus.uncertain
            : CrabLotInspectionLoadStatus.unavailable,
        error: failure,
      );

      return CrabLotDirectInspectionExecutionResult(
        outcome: postStarted
            ? CrabLotDirectInspectionOutcome.uncertain
            : CrabLotDirectInspectionOutcome.rejected,
        message: failure,
      );
    } finally {
      // Never remove a lock owned by a newer session execution.
      if (isInspectionScopeCurrent(generation) &&
          token == executionToken &&
          _inspectionExecutionIds.contains(lotId)) {
        final state = _inspectionStates[lotId];

        // No exit path may leave an orphaned submitting state.
        if (state?.isSubmitting == true) {
          final response = confirmed;

          _inspectionStates[lotId] = CrabLotInspectionState(
            status: response != null
                ? CrabLotInspectionLoadStatus.accepted
                : postStarted
                    ? CrabLotInspectionLoadStatus.uncertain
                    : CrabLotInspectionLoadStatus.unavailable,
            confirmedResponse: response,
            error: 'Inspection execution requires reconciliation.',
          );
        }

        _inspectionExecutionIds.remove(lotId);

        if (!_inspectionDisposed) {
          notifyListeners();
        }
      }
    }
  }

  /// Assign Staff under the same per-lot lock as Direct Inspection.
  ///
  /// A successful POST is retained independently of refresh success.
  Future<CrabLotStaffAssignmentExecutionResult> assignStaffInspection(
    String lotId,
    AssignCrabLotInspectionRequest request, {
    required int expectedScopeGeneration,
  }) async {
    const scopeChanged = CrabLotStaffAssignmentExecutionResult(
      outcome: CrabLotStaffAssignmentOutcome.scopeChanged,
      message: 'Inspection scope changed.',
    );

    if (!isInspectionScopeCurrent(expectedScopeGeneration)) {
      return scopeChanged;
    }

    if (_inspectionExecutionIds.contains(lotId)) {
      return const CrabLotStaffAssignmentExecutionResult(
        outcome: CrabLotStaffAssignmentOutcome.alreadySubmitting,
        message: 'An inspection operation is already running.',
      );
    }

    final current = findById(lotId);

    if (current == null || !canAssignStaffInspection(current)) {
      return const CrabLotStaffAssignmentExecutionResult(
        outcome: CrabLotStaffAssignmentOutcome.rejected,
        message: 'The lot is not eligible for Staff assignment.',
      );
    }

    final validationError =
        CrabLotInspectionValidator.validateAssignmentRequest(request);

    if (validationError != null) {
      return CrabLotStaffAssignmentExecutionResult(
        outcome: CrabLotStaffAssignmentOutcome.rejected,
        message: validationError,
      );
    }

    final generation = _inspectionScopeGeneration;
    final executionToken = token;
    final managerId = _session.user.id;

    // Acquire synchronously before any await or notification.
    _inspectionExecutionIds.add(lotId);
    _inspectionReadVersions[lotId] = (_inspectionReadVersions[lotId] ?? 0) + 1;

    _inspectionStates[lotId] = const CrabLotInspectionState(
      status: CrabLotInspectionLoadStatus.submitting,
    );

    bool postStarted = false;
    CrabLotInspectionDetails? confirmed;
    CrabLotInspectionDetails? refreshedDetails;
    FarmingBatchRecord? refreshedLot;
    String? failure;

    bool sameId(String first, String second) =>
        first.toLowerCase() == second.toLowerCase();

    bool scopeCurrent() =>
        _isInspectionExecutionCurrent(lotId, generation) &&
        token == executionToken &&
        _session.user.id == managerId;

    try {
      notifyListeners();

      if (!scopeCurrent()) return scopeChanged;

      if (!_canReadInspection(lotId)) {
        throw StateError('Inspection authorization changed.');
      }

      final freshLot = await _api.fetchCrabLot(
        executionToken,
        lotId,
      );

      if (!scopeCurrent()) return scopeChanged;

      if (freshLot.id != lotId || !canManageLot(freshLot)) {
        throw StateError('Fresh lot is outside the inspection scope.');
      }

      final freshDetails = await _api.fetchCrabLotInspectionDetails(
        executionToken,
        lotId,
      );

      if (!scopeCurrent()) return scopeChanged;

      if (!_isDirectInspectionCandidate(freshLot, freshDetails)) {
        throw StateError('The lot is no longer eligible for assignment.');
      }

      final areas = freshLot.farmingAreaIds.toSet();

      if (areas.isEmpty || areas.any((id) => id.trim().isEmpty)) {
        throw StateError('Invalid lot farming areas.');
      }

      bool selectedStaffFound = false;

      // Revalidate candidates inside the mutation lock.
      // The public candidate loader cannot be used while locked.
      for (final farmingAreaId in areas) {
        if (!scopeCurrent()) return scopeChanged;

        if (!_canReadInspection(lotId) || !canManageLot(freshLot)) {
          throw StateError('Inspection authorization changed.');
        }

        final staff = await _api.fetchHarvestAssignmentStaff(
          executionToken,
          farmingAreaId: farmingAreaId,
        );

        if (!scopeCurrent()) return scopeChanged;

        if (staff.any(
          (item) => sameId(item.id, request.staffUserId),
        )) {
          selectedStaffFound = true;
        }
      }

      if (!selectedStaffFound) {
        throw StateError(
          'The selected Staff is no longer an eligible candidate.',
        );
      }

      if (!scopeCurrent()) return scopeChanged;

      // Recheck immediately before the mutation.
      final currentLot = findById(lotId);

      if (currentLot == null ||
          !_canReadInspection(lotId) ||
          !_isDirectInspectionCandidate(freshLot, freshDetails) ||
          !_isDirectInspectionCandidate(currentLot, freshDetails) ||
          currentLot.farmingAreaIds.toSet().length != areas.length ||
          !currentLot.farmingAreaIds.toSet().containsAll(areas)) {
        throw StateError('Inspection eligibility changed.');
      }

      postStarted = true;

      final response = await _api.assignCrabLotInspection(
        executionToken,
        lotId,
        request,
      );

      if (!scopeCurrent()) return scopeChanged;

      final assignment = response.assignment;

      if (assignment == null ||
          !sameId(response.crabLotId, lotId) ||
          !sameId(assignment.crabLotId, lotId) ||
          !sameId(assignment.responsibleManagerId, managerId) ||
          !sameId(assignment.inspectorUserId, request.staffUserId) ||
          assignment.inspectionMode != 'StaffInspection' ||
          assignment.status != 'Assigned' ||
          !const {'Pending', 'Inspecting'}.contains(response.crabLotStatus) ||
          response.latestReport != null ||
          response.reports.isNotEmpty ||
          response.declaredQuantity != freshLot.initialQuantity ||
          response.declaredDeadOnArrival != freshLot.deadOnArrival ||
          (assignment.farmingAreaId != null &&
              !areas.contains(assignment.farmingAreaId))) {
        throw const FormatException(
          'Staff assignment response could not be verified.',
        );
      }

      // Persist confirmation before any subsequent await.
      confirmed = response;

      _inspectionStates[lotId] = CrabLotInspectionState(
        status: CrabLotInspectionLoadStatus.loaded,
        details: response,
        confirmedStaffAssignment: response,
      );

      notifyListeners();

      if (!scopeCurrent()) return scopeChanged;

      // GET failures must never turn confirmed POST into rejection.
      try {
        final lot = await _api.fetchCrabLot(
          executionToken,
          lotId,
        );

        if (!scopeCurrent()) return scopeChanged;

        if (lot.id != lotId || !canManageLot(lot)) {
          throw const FormatException(
            'Refreshed lot is outside the inspection scope.',
          );
        }

        final details = await _api.fetchCrabLotInspectionDetails(
          executionToken,
          lotId,
        );

        if (!scopeCurrent()) return scopeChanged;

        final refreshedAssignment = details.assignment;

        if (details.crabLotId != lotId ||
            refreshedAssignment == null ||
            refreshedAssignment.id != assignment.id ||
            refreshedAssignment.inspectionMode != 'StaffInspection' ||
            refreshedAssignment.concurrencyVersion <
                assignment.concurrencyVersion ||
            details.declaredQuantity != lot.initialQuantity ||
            details.declaredDeadOnArrival != lot.deadOnArrival) {
          throw const FormatException(
            'Confirmed Staff assignment is not yet reconciled.',
          );
        }

        refreshedLot = lot;
        refreshedDetails = details;

        ++_generation;
        _loading = false;

        _lots = [
          lot,
          ..._lots.where((item) => item.id != lotId),
        ];
      } catch (error) {
        failure = _inspectionError(error);
      }

      if (!scopeCurrent()) return scopeChanged;

      _inspectionStates[lotId] = CrabLotInspectionState(
        status: refreshedDetails == null
            ? CrabLotInspectionLoadStatus.unavailable
            : CrabLotInspectionLoadStatus.loaded,
        details: refreshedDetails ?? confirmed,
        confirmedStaffAssignment: confirmed,
        error: failure,
      );

      return CrabLotStaffAssignmentExecutionResult(
        outcome: CrabLotStaffAssignmentOutcome.confirmed,
        response: confirmed,
        details: refreshedDetails,
        lot: refreshedLot,
        refreshComplete: refreshedDetails != null && refreshedLot != null,
        message: failure,
      );
    } catch (error) {
      if (!scopeCurrent()) return scopeChanged;

      failure = _inspectionError(error);

      if (confirmed != null) {
        _inspectionStates[lotId] = CrabLotInspectionState(
          status: CrabLotInspectionLoadStatus.unavailable,
          details: confirmed,
          confirmedStaffAssignment: confirmed,
          error: failure,
        );

        return CrabLotStaffAssignmentExecutionResult(
          outcome: CrabLotStaffAssignmentOutcome.confirmed,
          response: confirmed,
          message: failure,
        );
      }

      _inspectionStates[lotId] = CrabLotInspectionState(
        status: postStarted
            ? CrabLotInspectionLoadStatus.uncertain
            : CrabLotInspectionLoadStatus.unavailable,
        error: failure,
      );

      return CrabLotStaffAssignmentExecutionResult(
        outcome: postStarted
            ? CrabLotStaffAssignmentOutcome.uncertain
            : CrabLotStaffAssignmentOutcome.rejected,
        message: failure,
      );
    } finally {
      // Never release an execution lock owned by a newer session.
      if (scopeCurrent()) {
        final state = _inspectionStates[lotId];

        if (state?.isSubmitting == true) {
          _inspectionStates[lotId] = CrabLotInspectionState(
            status: confirmed != null
                ? CrabLotInspectionLoadStatus.unavailable
                : postStarted
                    ? CrabLotInspectionLoadStatus.uncertain
                    : CrabLotInspectionLoadStatus.unavailable,
            details: confirmed,
            confirmedStaffAssignment: confirmed,
            error: 'Inspection assignment requires reconciliation.',
          );
        }

        _inspectionExecutionIds.remove(lotId);

        if (!_inspectionDisposed) {
          notifyListeners();
        }
      }
    }
  }

  /// Compare immutable report content independently of review metadata.
  bool _sameStaffReviewReport(
    CrabLotInspectionReport first,
    CrabLotInspectionReport second,
  ) {
    return first.id == second.id &&
        first.inspectionAssignmentId == second.inspectionAssignmentId &&
        first.inspectorUserId == second.inspectorUserId &&
        first.revisionNumber == second.revisionNumber &&
        first.result == second.result &&
        first.declaredQuantity == second.declaredQuantity &&
        first.declaredDeadOnArrival == second.declaredDeadOnArrival &&
        first.actualQuantity == second.actualQuantity &&
        first.actualDeadOnArrival == second.actualDeadOnArrival &&
        first.actualLiveQuantity == second.actualLiveQuantity &&
        first.conditionNotes == second.conditionNotes &&
        first.rejectionReason == second.rejectionReason &&
        first.inspectedAt.isAtSameMomentAs(second.inspectedAt) &&
        first.submittedAt.isAtSameMomentAs(second.submittedAt);
  }

  /// Validate confirmation without synthesizing any workflow transition.
  bool _isConfirmedStaffReview(
    CrabLotInspectionDetails submitted,
    CrabLotInspectionDetails reviewed,
    String managerId,
    int expectedReportVersion,
    CrabLotInspectionReviewAction action,
  ) {
    final previousAssignment = submitted.assignment;
    final assignment = reviewed.assignment;
    final previousReport = submitted.latestReport;
    final report = reviewed.latestReport;
    final accepted = action == CrabLotInspectionReviewAction.accept;

    if (previousAssignment == null ||
        assignment == null ||
        previousReport == null ||
        report == null) {
      return false;
    }

    final expectedLotStatuses = !accepted
        ? {submitted.crabLotStatus}
        : previousReport.result == CrabLotInspectionResult.good
            ? const {'PendingStocking', 'Allocating'}
            : const {'Cancelled'};

    if (reviewed.crabLotId != submitted.crabLotId ||
        !expectedLotStatuses.contains(reviewed.crabLotStatus) ||
        reviewed.declaredQuantity != submitted.declaredQuantity ||
        reviewed.declaredDeadOnArrival != submitted.declaredDeadOnArrival ||
        assignment.id != previousAssignment.id ||
        assignment.crabLotId != submitted.crabLotId ||
        assignment.inspectionMode != 'StaffInspection' ||
        assignment.status != 'Completed' ||
        assignment.responsibleManagerId.toLowerCase() !=
            managerId.toLowerCase() ||
        assignment.inspectorUserId != previousAssignment.inspectorUserId ||
        assignment.farmingAreaId != previousAssignment.farmingAreaId ||
        assignment.concurrencyVersion <=
            previousAssignment.concurrencyVersion ||
        report.status != (accepted ? 'Accepted' : 'ChangesRequested') ||
        report.reviewedByUserId?.toLowerCase() != managerId.toLowerCase() ||
        report.reviewedAt == null ||
        report.concurrencyVersion != expectedReportVersion + 1 ||
        !_sameStaffReviewReport(previousReport, report)) {
      return false;
    }

    final matches = reviewed.reports
        .where(
          (item) => item.id == report.id,
        )
        .toList();

    return matches.length == 1 &&
        matches.single.status == report.status &&
        matches.single.concurrencyVersion == report.concurrencyVersion &&
        _sameStaffReviewReport(report, matches.single);
  }

  /// Validate a subsequent authoritative GET against a known acceptance.
  ///
  /// Review is immutable. A newer lot lifecycle state is allowed, but
  /// the accepted report and completed assignment must not regress.
  bool _preservesConfirmedStaffReview(
    CrabLotInspectionDetails confirmed,
    CrabLotInspectionDetails incoming,
  ) {
    final knownAssignment = confirmed.assignment;
    final assignment = incoming.assignment;
    final knownReport = confirmed.latestReport;
    final report = incoming.latestReport;

    final accepted = knownReport?.isAccepted == true;
    final changesRequested = knownReport?.status == 'ChangesRequested';

    if (knownAssignment == null ||
        assignment == null ||
        knownReport == null ||
        report == null ||
        (!accepted && !changesRequested)) {
      return false;
    }

    final expectedStatus = accepted ? 'Accepted' : 'ChangesRequested';
    final expectedAssignmentStatus = 'Completed';

    if (incoming.crabLotId != confirmed.crabLotId ||
        incoming.declaredQuantity != confirmed.declaredQuantity ||
        incoming.declaredDeadOnArrival != confirmed.declaredDeadOnArrival ||
        assignment.id != knownAssignment.id ||
        assignment.crabLotId != confirmed.crabLotId ||
        assignment.inspectionMode != 'StaffInspection' ||
        assignment.status != expectedAssignmentStatus ||
        assignment.responsibleManagerId !=
            knownAssignment.responsibleManagerId ||
        assignment.inspectorUserId != knownAssignment.inspectorUserId ||
        assignment.farmingAreaId != knownAssignment.farmingAreaId ||
        assignment.concurrencyVersion < knownAssignment.concurrencyVersion ||
        report.status != expectedStatus ||
        report.concurrencyVersion < knownReport.concurrencyVersion ||
        report.reviewedByUserId != knownReport.reviewedByUserId ||
        report.reviewedAt == null ||
        knownReport.reviewedAt == null ||
        !report.reviewedAt!.isAtSameMomentAs(knownReport.reviewedAt!) ||
        report.reviewNotes != knownReport.reviewNotes ||
        !_sameStaffReviewReport(knownReport, report)) {
      return false;
    }

    final matches = incoming.reports
        .where(
          (item) => item.id == report.id,
        )
        .toList();

    if (matches.length != 1 ||
        matches.single.status != expectedStatus ||
        matches.single.concurrencyVersion != report.concurrencyVersion ||
        !_sameStaffReviewReport(report, matches.single)) {
      return false;
    }

    if (changesRequested) {
      return const {'Pending', 'PendingInspection', 'Inspecting'}
          .contains(incoming.crabLotStatus);
    }

    if (knownReport.result == CrabLotInspectionResult.bad) {
      return incoming.crabLotStatus == 'Cancelled';
    }

    return const {
      'Allocating',
      'InProgress',
      'PendingStocking',
      'PendingApproval',
      'Completed',
      'Cancelled',
    }.contains(incoming.crabLotStatus);
  }

  /// Accept the exact latest Staff report under the shared lot lock.
  ///
  /// A confirmed review is independent of subsequent refresh success.
  /// No automatic POST retry or local workflow mutation is performed.
  Future<CrabLotStaffReviewExecutionResult> reviewStaffInspection(
    String lotId,
    String reportId,
    ReviewCrabLotInspectionReportRequest request, {
    required int expectedScopeGeneration,
  }) async {
    const scopeChanged = CrabLotStaffReviewExecutionResult(
      outcome: CrabLotStaffReviewOutcome.scopeChanged,
      message: 'Inspection scope changed.',
    );

    if (!isInspectionScopeCurrent(expectedScopeGeneration)) {
      return scopeChanged;
    }

    if (_inspectionExecutionIds.contains(lotId)) {
      return const CrabLotStaffReviewExecutionResult(
        outcome: CrabLotStaffReviewOutcome.alreadySubmitting,
        message: 'An inspection operation is already running.',
      );
    }

    final current = findById(lotId);

    if (current == null || !canReviewStaffInspection(current)) {
      return const CrabLotStaffReviewExecutionResult(
        outcome: CrabLotStaffReviewOutcome.rejected,
        message: 'The lot is not eligible for Staff report review.',
      );
    }

    final validationError =
        CrabLotInspectionValidator.validateReviewRequest(request);

    if (validationError != null ||
        CrabLotInspectionValidator.validateStaffUserId(reportId) != null) {
      return CrabLotStaffReviewExecutionResult(
        outcome: CrabLotStaffReviewOutcome.rejected,
        message: validationError ?? 'Invalid review request.',
      );
    }

    final previous = _inspectionStates[lotId]!;
    final original = previous.details!;
    final originalReport = original.latestReport!;
    final originalAssignment = original.assignment!;

    if (originalReport.id.toLowerCase() != reportId.toLowerCase() ||
        originalReport.concurrencyVersion != request.expectedReportVersion) {
      return const CrabLotStaffReviewExecutionResult(
        outcome: CrabLotStaffReviewOutcome.rejected,
        message: 'The report has changed. Reload before reviewing.',
      );
    }

    final generation = _inspectionScopeGeneration;
    final executionToken = token;
    final managerId = _session.user.id;

    _inspectionExecutionIds.add(lotId);
    _inspectionReadVersions[lotId] = (_inspectionReadVersions[lotId] ?? 0) + 1;

    _inspectionStates[lotId] = CrabLotInspectionState(
      status: CrabLotInspectionLoadStatus.submitting,
      details: original,
      confirmedStaffAssignment: previous.confirmedStaffAssignment,
    );

    bool postStarted = false;
    CrabLotInspectionDetails? confirmed;
    CrabLotInspectionDetails? refreshedDetails;
    FarmingBatchRecord? refreshedLot;
    String? failure;

    bool scopeCurrent() =>
        _isInspectionExecutionCurrent(lotId, generation) &&
        token == executionToken &&
        _session.user.id == managerId;

    try {
      notifyListeners();

      if (!scopeCurrent()) return scopeChanged;

      if (!_canReadInspection(lotId)) {
        throw StateError('Inspection authorization changed.');
      }

      final freshLot = await _api.fetchCrabLot(
        executionToken,
        lotId,
      );

      if (!scopeCurrent()) return scopeChanged;

      if (freshLot.id != lotId || !canManageLot(freshLot)) {
        throw StateError('Fresh lot is outside the review scope.');
      }

      final freshDetails = await _api.fetchCrabLotInspectionDetails(
        executionToken,
        lotId,
      );

      if (!scopeCurrent()) return scopeChanged;

      if (!_isStaffInspectionReviewCandidate(
        freshLot,
        freshDetails,
      )) {
        throw StateError('The report is no longer eligible for review.');
      }

      final freshReport = freshDetails.latestReport!;
      final freshAssignment = freshDetails.assignment!;

      if (freshAssignment.id != originalAssignment.id ||
          freshAssignment.inspectorUserId !=
              originalAssignment.inspectorUserId ||
          freshAssignment.responsibleManagerId !=
              originalAssignment.responsibleManagerId ||
          freshAssignment.farmingAreaId != originalAssignment.farmingAreaId ||
          freshAssignment.concurrencyVersion !=
              originalAssignment.concurrencyVersion ||
          freshReport.id.toLowerCase() != reportId.toLowerCase() ||
          freshReport.concurrencyVersion != request.expectedReportVersion ||
          !_sameStaffReviewReport(originalReport, freshReport) ||
          freshDetails.declaredQuantity != original.declaredQuantity ||
          freshDetails.declaredDeadOnArrival !=
              original.declaredDeadOnArrival) {
        throw StateError('The reviewed snapshot has changed.');
      }

      final currentLot = findById(lotId);
      final freshAreas = freshLot.farmingAreaIds.toSet();
      final originalAreas = current.farmingAreaIds.toSet();

      if (currentLot == null ||
          !_canReadInspection(lotId) ||
          !_isStaffInspectionReviewCandidate(
            currentLot,
            freshDetails,
          ) ||
          originalAreas.length != freshAreas.length ||
          !originalAreas.containsAll(freshAreas) ||
          currentLot.farmingAreaIds.toSet().length != freshAreas.length ||
          !currentLot.farmingAreaIds.toSet().containsAll(freshAreas)) {
        throw StateError('Inspection review scope changed.');
      }

      if (!scopeCurrent()) return scopeChanged;

      // Dispatch exactly once using the captured session token.
      postStarted = true;

      final response = await _api.reviewCrabLotInspectionReport(
        executionToken,
        lotId,
        reportId,
        request,
      );

      if (!scopeCurrent()) return scopeChanged;

      if (!_isConfirmedStaffReview(
        freshDetails,
        response,
        managerId,
        request.expectedReportVersion,
        request.action,
      )) {
        throw const FormatException(
          'Staff review response could not be verified.',
        );
      }

      // Preserve acceptance before any subsequent await.
      confirmed = response;

      // The existing confirmation slot stores the most recent
      // confirmed Staff inspection mutation, including review.
      _inspectionStates[lotId] = CrabLotInspectionState(
        status: request.action == CrabLotInspectionReviewAction.accept
            ? CrabLotInspectionLoadStatus.accepted
            : CrabLotInspectionLoadStatus.loaded,
        details: response,
        confirmedStaffAssignment: response,
      );

      notifyListeners();

      if (!scopeCurrent()) return scopeChanged;

      try {
        final lot = await _api.fetchCrabLot(
          executionToken,
          lotId,
        );

        if (!scopeCurrent()) return scopeChanged;

        if (lot.id != lotId || !canManageLot(lot)) {
          throw const FormatException(
            'Refreshed lot is outside the review scope.',
          );
        }

        final details = await _api.fetchCrabLotInspectionDetails(
          executionToken,
          lotId,
        );

        if (!scopeCurrent()) return scopeChanged;

        if (!_preservesConfirmedStaffReview(response, details) ||
            details.declaredQuantity != lot.initialQuantity ||
            details.declaredDeadOnArrival != lot.deadOnArrival) {
          throw const FormatException(
            'Confirmed Staff review is not yet reconciled.',
          );
        }

        final report = response.latestReport!;

        // Compare the fresh lot's typed workflow state with the
        // immediate acceptance transition expected by this operation.
        final expectedWorkflow =
            request.action == CrabLotInspectionReviewAction.requestChanges
                ? CrabLotWorkflowStatus.pending
                : report.result == CrabLotInspectionResult.good
                    ? CrabLotWorkflowStatus.allocating
                    : CrabLotWorkflowStatus.cancelled;

        if (lot.workflowStatus != expectedWorkflow ||
            details.crabLotStatus != response.crabLotStatus) {
          throw const FormatException(
            'Reviewed lot workflow requires reconciliation.',
          );
        }

        refreshedLot = lot;
        refreshedDetails = details;

        ++_generation;
        _loading = false;

        // Update only from the authoritative lot GET.
        _lots = [
          lot,
          ..._lots.where((item) => item.id != lotId),
        ];
      } catch (error) {
        failure = _inspectionError(error);
      }

      if (!scopeCurrent()) return scopeChanged;

      _inspectionStates[lotId] = CrabLotInspectionState(
        status: refreshedDetails != null ||
                request.action == CrabLotInspectionReviewAction.requestChanges
            ? CrabLotInspectionLoadStatus.loaded
            : CrabLotInspectionLoadStatus.accepted,
        details: refreshedDetails ?? confirmed,
        confirmedStaffAssignment: refreshedDetails ?? confirmed,
        error: failure,
      );

      return CrabLotStaffReviewExecutionResult(
        outcome: CrabLotStaffReviewOutcome.confirmed,
        response: confirmed,
        details: refreshedDetails,
        lot: refreshedLot,
        refreshComplete: refreshedDetails != null && refreshedLot != null,
        message: failure,
      );
    } catch (error) {
      if (!scopeCurrent()) return scopeChanged;

      failure = _inspectionError(error);

      if (confirmed != null) {
        _inspectionStates[lotId] = CrabLotInspectionState(
          status: request.action == CrabLotInspectionReviewAction.accept
              ? CrabLotInspectionLoadStatus.accepted
              : CrabLotInspectionLoadStatus.loaded,
          details: confirmed,
          confirmedStaffAssignment: confirmed,
          error: failure,
        );

        return CrabLotStaffReviewExecutionResult(
          outcome: CrabLotStaffReviewOutcome.confirmed,
          response: confirmed,
          message: failure,
        );
      }

      _inspectionStates[lotId] = CrabLotInspectionState(
        status: postStarted
            ? CrabLotInspectionLoadStatus.uncertain
            : CrabLotInspectionLoadStatus.unavailable,
        details: original,
        confirmedStaffAssignment: previous.confirmedStaffAssignment,
        error: failure,
      );

      return CrabLotStaffReviewExecutionResult(
        outcome: postStarted
            ? CrabLotStaffReviewOutcome.uncertain
            : CrabLotStaffReviewOutcome.rejected,
        message: failure,
      );
    } finally {
      // The scope generation protects locks owned by newer sessions.
      if (scopeCurrent()) {
        final state = _inspectionStates[lotId];

        if (state?.isSubmitting == true) {
          _inspectionStates[lotId] = CrabLotInspectionState(
            status: confirmed != null
                ? request.action == CrabLotInspectionReviewAction.accept
                    ? CrabLotInspectionLoadStatus.accepted
                    : CrabLotInspectionLoadStatus.loaded
                : postStarted
                    ? CrabLotInspectionLoadStatus.uncertain
                    : CrabLotInspectionLoadStatus.unavailable,
            details: confirmed ?? original,
            confirmedStaffAssignment:
                confirmed ?? previous.confirmedStaffAssignment,
            error: 'Inspection review requires reconciliation.',
          );
        }

        _inspectionExecutionIds.remove(lotId);

        if (!_inspectionDisposed) {
          notifyListeners();
        }
      }
    }
  }

  Future<void> load() async {
    if (areaId.isEmpty) return;
    final generation = ++_generation;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final rows = await _api.fetchCrabLots(token);
      if (generation != _generation) return;
      _lots = rows.where(_inVisibleAreas).toList();
      _error = null;
    } on CloudApiException catch (e) {
      if (generation != _generation) return;
      _error = e.message;
    } catch (e) {
      if (generation != _generation) return;
      _error = '$e';
    } finally {
      if (generation == _generation) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  Future<FarmingBatchRecord?> refreshOne(String id) async {
    if (areaId.isEmpty) return null;
    final generation = _generation;
    try {
      final lot = await _api.fetchCrabLot(token, id);
      if (generation != _generation || !_inVisibleAreas(lot))
        return null;
      _lots = [lot, ..._lots.where((l) => l.id != id)];
      notifyListeners();
      return lot;
    } on CloudApiException catch (e) {
      if (generation != _generation) return null;
      _error = e.message;
      notifyListeners();
      return null;
    }
  }

  Future<void> upsert(FarmingBatchRecord lot) async {
    if (!_inVisibleAreas(lot)) return;
    _lots = [lot, ..._lots.where((l) => l.id != lot.id)];
    notifyListeners();
  }

  Future<FarmingBatchRecord?> updateInfo(
    String id, {
    String? name,
    String? supplierName,
    String? notes,
    String? transportationMethod,
    String? otherTransportationMethod,
    int? quantity,
    DateTime? importDate,
    double? totalWeightKg,
    double? weightMinGram,
    double? weightMaxGram,
    double? unitPriceVndPerKg,
    double? shippingCostVnd,
    double? otherCostVnd,
    String? condition,
    int? deadOnArrival,
    List<String>? farmingAreaIds,
  }) async {
    final current = findById(id);
    if (current == null || !canEditLot(current)) {
      _error =
          'L\u00F4 kh\u00F4ng \u0111\u1EE7 \u0111i\u1EC1u ki\u1EC7n ch\u1EC9nh s\u1EEDa.';
      notifyListeners();
      return null;
    }
    final generation = _generation;
    try {
      final lot = await _api.updateCrabLot(
        token,
        id,
        name: name,
        supplierName: supplierName,
        notes: notes,
        transportationMethod: transportationMethod,
        otherTransportationMethod: otherTransportationMethod,
        quantity: quantity,
        importDate: importDate,
        totalWeightKg: totalWeightKg,
        weightMinGram: weightMinGram ?? 0,
        weightMaxGram: weightMaxGram ?? 0,
        unitPriceVndPerKg: unitPriceVndPerKg,
        shippingCostVnd: shippingCostVnd,
        otherCostVnd: otherCostVnd,
        condition: condition,
        deadOnArrival: deadOnArrival,
        farmingAreaIds: farmingAreaIds,
      );
      if (generation != _generation) return null;
      _lots = [lot, ..._lots.where((l) => l.id != id)];
      notifyListeners();
      return lot;
    } on CloudApiException catch (e) {
      if (generation != _generation) return null;
      _error = e.message;
      notifyListeners();
      return null;
    }
  }

  Future<FarmingBatchRecord?> uploadPhotos(
      String lotId, List<String> paths) async {
    final current = findById(lotId);
    if (current == null || !canUploadLotPhotos(current)) {
      _error =
          'L\u00F4 kh\u00F4ng \u0111\u1EE7 \u0111i\u1EC1u ki\u1EC7n th\u00EAm \u1EA3nh.';
      notifyListeners();
      return null;
    }
    final generation = _generation;
    if (paths.isEmpty) return findById(lotId);
    try {
      await _api.uploadLotImages(token, lotId, paths);
      if (generation != _generation) return null;
      return await refreshOne(lotId);
    } on CloudApiException catch (e) {
      if (generation != _generation) return null;
      _error = e.message;
      notifyListeners();
      return null;
    }
  }

  Future<FarmingBatchRecord?> cancel(String id) async {
    if (!_guard(id)) return null;

    // Generic status changes are not authorized in WF-01.
    // Cancellation must use the applicable workflow operation.
    _error =
        'Kh\u00F4ng th\u1EC3 h\u1EE7y l\u00F4 b\u1EB1ng c\u1EADp nh\u1EADt tr\u1EA1ng th\u00E1i tr\u1EF1c ti\u1EBFp.';
    notifyListeners();
    return null;
  }

  Future<FarmingBatchRecord?> close(String id, String disposition) async {
    final lot = findById(id);
    if (lot == null || !canCloseLot(lot) || disposition.trim().isEmpty) {
      _error = 'Lô không thể kết thúc hoặc thiếu phương án xử lý.';
      notifyListeners();
      return null;
    }
    final generation = _generation;
    try {
      final next =
          await _api.closeCrabLot(token, id, disposition: disposition.trim());
      if (generation != _generation) return null;
      _lots = [next, ..._lots.where((l) => l.id != id)];
      _error = null;
      notifyListeners();
      return next;
    } catch (e) {
      if (generation == _generation) {
        _error = '$e';
        notifyListeners();
      }
      return null;
    }
  }

  Future<bool> deleteUnused(String id, String reason) async {
    final lot = findById(id);
    if (lot == null || !canDeleteLot(lot)) {
      _error = 'Chỉ xóa lô chưa kết thúc và không có cua tham chiếu.';
      notifyListeners();
      return false;
    }
    final generation = _inspectionScopeGeneration;
    try {
      await _api.softDeleteBatch(token, id, reason);
      if (!isInspectionScopeCurrent(generation)) return false;
      ++_generation;
      _loading = false;
      _lots = [
        for (final item in _lots)
          if (item.id == id) item.asCancelled() else item,
      ];
      _error = null;
      notifyListeners();
      return true;
    } catch (e) {
      if (isInspectionScopeCurrent(generation)) {
        _error = '$e';
        notifyListeners();
      }
      return false;
    }
  }

  @override
  void dispose() {
    _inspectionDisposed = true;
    ++_inspectionScopeGeneration;
    _inspectionStates.clear();
    _inspectionReadVersions.clear();
    _inspectionExecutionIds.clear();
    ++_generation;
    stockingService.dispose();
    super.dispose();
  }
}
