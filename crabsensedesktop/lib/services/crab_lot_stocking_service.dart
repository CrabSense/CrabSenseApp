import 'dart:async';

// WF-01 STEP 06C.1-06C.2: Manager stocking read state and eligibility.
import 'package:flutter/foundation.dart';

import '../models/auth_models.dart';
import '../models/crab_lot_inspection_models.dart';
import '../models/crab_lot_stocking_models.dart';
import '../models/crab_lot_stocking_summary_models.dart';
import '../models/crab_lot_status.dart';
import '../models/production_models.dart';
import '../models/harvest_assignment.dart';
import '../utils/crab_lot_stocking_validator.dart';
import '../utils/stocking_area_decisions.dart';
import 'cloud_api_client.dart';

enum CrabLotStockingReadStatus { idle, loading, absent, available, failed }

enum CrabLotStockingExecutionStatus {
  idle,
  executing,
  confirmed,
  rejected,
  uncertain,
}

/// Read state is not an authorization grant. Backend remains authoritative.
class CrabLotStockingState {
  const CrabLotStockingState({
    this.status = CrabLotStockingReadStatus.idle,
    this.executionStatus = CrabLotStockingExecutionStatus.idle,
    this.lot,
    this.inspection,
    this.details,
    this.message,
    this.confirmedOperation,
  });

  final CrabLotStockingReadStatus status;
  final CrabLotStockingExecutionStatus executionStatus;
  final FarmingBatchRecord? lot;
  final CrabLotInspectionDetails? inspection;
  final CrabLotStockingDetails? details;
  final String? message;
  final CrabLotStockingOperation? confirmedOperation;

  int? get targetQuantity =>
      details?.assignment.targetQuantity ??
      inspection?.latestReport?.stockingQuantity;
}

/// A rejected result means no mutation was invoked by this method.
class CrabLotStockingExecutionResult {
  const CrabLotStockingExecutionResult(
    this.status, {
    this.operation,
    this.message,
  });
  final CrabLotStockingExecutionStatus status;
  final CrabLotStockingOperation? operation;
  final String? message;
}

class CrabLotStockingService extends ChangeNotifier {
  CrabLotStockingService({required AuthSession session, CloudApiClient? api})
    : _session = session,
      _api = api ?? CloudApiClient();

  AuthSession _session;
  final CloudApiClient _api;
  int _scopeGeneration = 0;
  int _nextRead = 0;
  bool _disposed = false;
  final Map<String, CrabLotStockingState> _states = {};
  final Map<String, int> _readVersions = {};
  final Map<String, Object> _candidateReads = {};
  // Do not turn a previously observed persisted assignment into absence
  // on a subsequent read failure, even after a session refresh.
  final Set<String> _observedAssignments = {};
  // Locks and outcomes survive session changes. Only scoped payloads are exposed.
  final Set<String> _executionLocks = {};
  final Set<String> _uncertainAssignments = {};
  final Set<String> _confirmedAssignments = {};
  final Map<
    String,
    ({
      int generation,
      FarmingBatchRecord lot,
      CrabLotStockingOperation operation,
    })
  >
  _confirmedOperations = {};

  String _executionKey(String lotId) =>
      '${_session.user.id.toLowerCase()}:${lotId.toLowerCase()}';

  int get scopeGeneration => _scopeGeneration;
  bool isScopeCurrent(int generation) =>
      !_disposed && generation == _scopeGeneration;
  String get areaId => _session.selectedFarm.id;
  String get token => _session.token;

  static bool _same(String a, String b) => a.toLowerCase() == b.toLowerCase();
  static bool _guid(String? id) => CrabLotStockingValidator.isValidGuid(id);
  static Set<String> _areas(FarmingBatchRecord lot) =>
      lot.farmingAreaIds.map((id) => id.toLowerCase()).toSet();

  String _scopeSignature() {
    final ids = _session.farms.map((f) => f.id.toLowerCase()).toList()..sort();
    return '${_session.user.id}|${_session.user.role}|$areaId|${ids.join(',')}';
  }

  bool get _isManager =>
      !_disposed &&
      _session.user.role == UserRoles.farmManager &&
      _guid(_session.user.id) &&
      _guid(areaId) &&
      token.isNotEmpty &&
      token == token.trim() &&
      _session.farms.any((f) => _same(f.id, areaId));

  bool canManageLot(FarmingBatchRecord lot) {
    if (!_isManager ||
        !_guid(lot.id) ||
        lot.isPartialScope ||
        lot.farmingAreaIds.isEmpty ||
        !lot.farmingAreaIds.every(_guid)) {
      return false;
    }
    final areas = _areas(lot);
    final allowed = _session.farms.map((f) => f.id.toLowerCase()).toSet();
    return areas.length == lot.farmingAreaIds.length &&
        (_session.allAreasSelected || areas.contains(areaId.toLowerCase())) &&
        allowed.containsAll(areas);
  }

  CrabLotStockingState stateFor(String lotId) {
    if (!_isManager || !_guid(lotId)) return const CrabLotStockingState();
    final state = _states[lotId.toLowerCase()] ?? const CrabLotStockingState();
    if (state.lot != null && !canManageLot(state.lot!)) {
      return const CrabLotStockingState();
    }
    final key = _executionKey(lotId);
    final execution = _executionLocks.contains(key)
        ? CrabLotStockingExecutionStatus.executing
        : _confirmedAssignments.contains(key)
        ? CrabLotStockingExecutionStatus.confirmed
        : _uncertainAssignments.contains(key)
        ? CrabLotStockingExecutionStatus.uncertain
        : state.executionStatus;
    if (execution == CrabLotStockingExecutionStatus.idle) return state;
    final known = _confirmedOperations[key];
    return CrabLotStockingState(
      status: state.status,
      executionStatus: execution,
      lot: state.lot,
      inspection: state.inspection,
      details: state.details,
      message: state.message,
      confirmedOperation:
          known != null &&
              isScopeCurrent(known.generation) &&
              canManageLot(known.lot) &&
              state.status == CrabLotStockingReadStatus.available &&
              state.details != null
          ? known.operation
          : null,
    );
  }

  void updateSession(AuthSession session) {
    if (_disposed) return;
    ++_scopeGeneration;
    _session = session;
    _states.clear();
    _readVersions.clear();
    _candidateReads.clear();
    _confirmedOperations.clear();
    notifyListeners();
  }

  bool _sameLot(FarmingBatchRecord a, FarmingBatchRecord b) =>
      _same(a.id, b.id) &&
      a.batchCode == b.batchCode &&
      a.initialQuantity == b.initialQuantity &&
      a.deadOnArrival == b.deadOnArrival &&
      a.rawWorkflowStatus == b.rawWorkflowStatus &&
      a.stockedAt == b.stockedAt &&
      a.closedAt == b.closedAt &&
      a.registeredQuantity == b.registeredQuantity &&
      setEquals(_areas(a), _areas(b));

  bool _utc(DateTime? value) =>
      value != null && value.isUtc && value.year >= 1 && value.year <= 9999;

  /// Strict preliminary eligibility; the canonical server resolver still
  /// validates persisted provenance and capacity during the mutation.
  bool isAcceptedInspectionEligible(
    FarmingBatchRecord lot,
    CrabLotInspectionDetails inspection, {
    bool allowStarted = false,
  }) {
    final a = inspection.assignment;
    final r = inspection.latestReport;
    if (!canManageLot(lot) ||
        !const {'PendingStocking', 'Allocating'}.contains(lot.rawWorkflowStatus ?? lot.status) ||
        lot.closedAt != null ||
        (!allowStarted && lot.stockedAt != null) ||
        (!allowStarted && lot.registeredQuantity != 0) ||
        lot.initialQuantity <= 0 ||
        lot.deadOnArrival < 0 ||
        lot.deadOnArrival > lot.initialQuantity ||
        lot.batchCode.trim().isEmpty ||
        !_same(lot.id, inspection.crabLotId) ||
        inspection.lotCode != lot.batchCode ||
        inspection.crabLotStatus != (lot.rawWorkflowStatus ?? lot.status) ||
        inspection.declaredQuantity != lot.initialQuantity ||
        inspection.declaredDeadOnArrival != lot.deadOnArrival ||
        CrabLotStockingValidator.validateExpectedLotVersion(
              inspection.crabLotConcurrencyVersion,
            ) !=
            null ||
        a == null ||
        r == null)
      return false;
    if (!_guid(a.id) ||
        !_guid(a.inspectorUserId) ||
        !_same(a.crabLotId, lot.id) ||
        !_same(a.responsibleManagerId, _session.user.id) ||
        a.status != 'Completed' ||
        !CrabLotStockingValidator.isValidAssignmentVersion(
          a.concurrencyVersion,
        ) ||
        !_utc(a.createdAt) ||
        !_utc(a.assignedAt) ||
        a.assignedAt.isBefore(a.createdAt) ||
        (a.farmingAreaId != null &&
            (!_guid(a.farmingAreaId) ||
                !_areas(lot).contains(a.farmingAreaId!.toLowerCase()))))
      return false;
    if (a.inspectionMode == 'SelfInspection') {
      if (!_same(a.inspectorUserId, a.responsibleManagerId)) return false;
    } else if (a.inspectionMode == 'StaffInspection') {
      if (_same(a.inspectorUserId, a.responsibleManagerId)) return false;
    } else {
      return false;
    }
    if (r.status != 'Accepted' ||
        r.stockingQuantity <= 0 || r.stockingQuantity > r.actualLiveQuantity ||
        r.actualQuantity <= 0 ||
        r.actualDeadOnArrival < 0 ||
        r.actualDeadOnArrival > r.actualQuantity ||
        r.actualLiveQuantity != r.actualQuantity - r.actualDeadOnArrival ||
        CrabLotStockingValidator.validateTargetQuantity(r.stockingQuantity) !=
            null ||
        !_validReport(
          r,
          a,
          lot,
          requireCurrentInspector: true,
        ) ||
        r.reviewedByUserId == null ||
        !_same(r.reviewedByUserId!, a.responsibleManagerId) ||
        !_utc(r.reviewedAt) ||
        r.reviewedAt!.isBefore(r.submittedAt) ||
        r.revisionNumber != inspection.reports.length)
      return false;
    final revisions = <int>{};
    final ids = <String>{};
    for (final item in inspection.reports) {
      final isCurrentRevision = item.revisionNumber == r.revisionNumber;
      if (!_validReport(
            item,
            a,
            lot,
            requireCurrentInspector: isCurrentRevision,
          ) ||
          item.revisionNumber > r.revisionNumber ||
          !revisions.add(item.revisionNumber) ||
          !ids.add(item.id.toLowerCase()))
        return false;
      if (isCurrentRevision) {
        if (!_same(item.id, r.id) ||
            item.status != 'Accepted' ||
            item.result != r.result ||
            item.concurrencyVersion != r.concurrencyVersion ||
            item.actualQuantity != r.actualQuantity ||
            item.actualDeadOnArrival != r.actualDeadOnArrival ||
            item.actualLiveQuantity != r.actualLiveQuantity ||
            item.reviewedAt != r.reviewedAt ||
            item.reviewedByUserId != r.reviewedByUserId)
          return false;
      } else if (item.status != 'ChangesRequested' ||
          item.reviewedByUserId == null ||
          !_same(item.reviewedByUserId!, a.responsibleManagerId) ||
          !_utc(item.reviewedAt) ||
          item.reviewedAt!.isBefore(item.submittedAt)) {
        return false;
      }
    }
    return true;
  }

  bool _validReport(
    CrabLotInspectionReport r,
    CrabLotInspectionAssignment a,
    FarmingBatchRecord lot,
    {required bool requireCurrentInspector,}
  ) =>
      _guid(r.id) &&
      _guid(r.inspectorUserId) &&
      _same(r.inspectionAssignmentId, a.id) &&
      (!requireCurrentInspector ||
          _same(r.inspectorUserId, a.inspectorUserId)) &&
      r.revisionNumber >= 1 &&
      CrabLotStockingValidator.isValidAssignmentVersion(r.concurrencyVersion) &&
      r.declaredQuantity == lot.initialQuantity &&
      r.declaredDeadOnArrival == lot.deadOnArrival &&
      _utc(r.inspectedAt) &&
      _utc(r.submittedAt) &&
      _utc(r.createdAt) &&
      !r.submittedAt.isBefore(r.inspectedAt);

  bool canAssignStocking(FarmingBatchRecord lot) {
    final state = stateFor(lot.id);
    final fresh = state.lot;
    final inspection = state.inspection;
    final key = _executionKey(lot.id);
    return !_executionLocks.contains(key) &&
        !_uncertainAssignments.contains(key) &&
        !_confirmedAssignments.contains(key) &&
        state.status == CrabLotStockingReadStatus.absent &&
        state.executionStatus == CrabLotStockingExecutionStatus.idle &&
        fresh != null &&
        inspection != null &&
        canManageLot(lot) &&
        _sameLot(lot, fresh) &&
        isAcceptedInspectionEligible(fresh, inspection) &&
        !_observedAssignments.contains(
          '${_session.user.id.toLowerCase()}:${lot.id.toLowerCase()}',
        );
  }

  /// Invalidate a pending lookup when the dialog changes area or closes.
  void invalidateStaffCandidates(String lotId) {
    _candidateReads.remove(lotId.toLowerCase());
  }

  /// Candidates are preliminary; the server checks ownership and membership
  /// again during assignment. Only the chosen execution area is queried.
  Future<List<HarvestAssignmentStaff>> loadTeamCandidates(
      FarmingBatchRecord lot, String area, int generation) async {
    if (!isScopeCurrent(generation) || !canManageLot(lot) ||
        !_areas(lot).contains(area.toLowerCase())) {
      throw StateError('Phạm vi phân công không hợp lệ.');
    }
    final currentToken = token;
    final signature = _scopeSignature();
    final staff = await _api.fetchHarvestAssignmentStaff(currentToken, farmingAreaId: area);
    if (!isScopeCurrent(generation) || !canManageLot(lot) ||
        token != currentToken || signature != _scopeSignature()) {
      throw StateError('Phạm vi quản lý đã thay đổi.');
    }
    return staff.where((person) => !_same(person.id, _session.user.id)).toList();
  }

  Future<List<HarvestAssignmentStaff>> loadStaffCandidates(
    FarmingBatchRecord lot, {
    required String farmingAreaId,
    required int expectedScopeGeneration,
  }) async {
    final key = lot.id.toLowerCase();
    final marker = Object();
    _candidateReads.remove(key);
    if (!isScopeCurrent(expectedScopeGeneration) ||
        !canAssignStocking(lot) ||
        !_guid(farmingAreaId) ||
        !_areas(lot).contains(farmingAreaId.toLowerCase())) {
      throw StateError('Stocking candidate scope is invalid.');
    }
    final snapshot = stateFor(lot.id);
    final executionToken = token;
    final manager = _session.user.id;
    final signature = _scopeSignature();
    _candidateReads[key] = marker;

    bool current() =>
        isScopeCurrent(expectedScopeGeneration) &&
        identical(_candidateReads[key], marker) &&
        token == executionToken &&
        _scopeSignature() == signature &&
        identical(stateFor(lot.id), snapshot) &&
        canAssignStocking(lot);

    try {
      final staff = await _api.fetchHarvestAssignmentStaff(
        executionToken,
        farmingAreaId: farmingAreaId,
      );
      if (!current()) {
        throw StateError('Stocking candidate scope changed.');
      }
      final candidates = <String, HarvestAssignmentStaff>{};
      for (final item in staff) {
        if (!_guid(item.id) || _same(item.id, manager)) {
          throw StateError('Invalid stocking Staff candidate.');
        }
        final id = item.id.toLowerCase();
        final previous = candidates[id];
        if (previous != null && previous.fullName != item.fullName) {
          throw StateError('Conflicting stocking Staff candidate.');
        }
        candidates.putIfAbsent(id, () => item);
      }
      final result = candidates.values.toList()
        ..sort((a, b) {
          final name = a.fullName.toLowerCase().compareTo(
            b.fullName.toLowerCase(),
          );
          return name != 0
              ? name
              : a.id.toLowerCase().compareTo(b.id.toLowerCase());
        });
      if (!current()) {
        throw StateError('Stocking candidate scope changed.');
      }
      return List<HarvestAssignmentStaff>.unmodifiable(result);
    } finally {
      if (identical(_candidateReads[key], marker)) {
        _candidateReads.remove(key);
      }
    }
  }

  bool _assignmentNotFound(CloudApiException error) =>
      error.statusCode == 404 &&
      error.message == 'CrabLotStockingAssignment not found.';

  /// A resource-specific 404 is corroborated by a successful scoped task
  /// read and fresh lot/inspection reads. This is only a read snapshot,
  /// not a transaction or permission to bypass the POST preflight.
  // Read-only; never changes assignment or summary state.
  Future<({CrabLotStockingSummaryReviewDto review,
      CrabLotStockingSummaryHistoryDto history})> readSummaryMonitor(
    FarmingBatchRecord lot, {required bool Function() viewCurrent,}
  ) async {
    final generation = _scopeGeneration;
    final pinnedToken = token;
    final manager = _session.user.id;
    final signature = _scopeSignature();
    bool current() => viewCurrent() && isScopeCurrent(generation) &&
        _isManager && token == pinnedToken && _scopeSignature() == signature &&
        canManageLot(lot);
    void guard() {
      if (!current()) throw StateError('Summary scope changed.');
    }
    guard();
    final freshLot = await _api.fetchCrabLot(pinnedToken, lot.id);
    guard();
    if (!_same(freshLot.id, lot.id) || !canManageLot(freshLot)) {
      throw StateError('Summary lot scope changed.');
    }
    final r = await _api.fetchStockingSummaryReview(pinnedToken, lot.id);
    guard();
    final d = await _api.fetchCrabLotStockingDetails(pinnedToken, lot.id,
        managerUserId: manager, areaId: r.farmingAreaId);
    guard();
    final a = d.assignment;
    if (!_areas(freshLot).contains(a.farmingAreaId.toLowerCase()) ||
        !_same(a.crabLotId, lot.id) || d.lotCode != freshLot.batchCode ||
        d.lotStatus != (freshLot.rawWorkflowStatus ?? freshLot.status)) {
      throw StateError('Summary assignment scope changed.');
    }
    guard();
    final tasks = await loadAreaTasks(freshLot);
    guard();
    final totalTarget = tasks.fold<int>(0, (n, t) => n + t.targetQuantity);
    final totalRegistered = tasks.fold<int>(0, (n, t) => n + t.registeredQuantity);
    final multi = freshLot.plannedAreaQuantities.length > 1;
    if (!_same(r.crabLotId, lot.id) || !_same(r.stockingAssignmentId, a.id) ||
        !_same(r.inspectionReportId, a.inspectionReportId) ||
        !_same(r.responsibleManagerId, manager) ||
        !_same(r.assignedStaffUserId, a.assignedStaffUserId) ||
        !_same(r.farmingAreaId, a.farmingAreaId) ||
        r.lotConcurrencyVersion != d.lotConcurrencyVersion ||
        r.assignmentConcurrencyVersion != a.concurrencyVersion ||
        r.lotStatus != d.lotStatus ||
        r.targetQuantity != (multi ? totalTarget : a.targetQuantity) ||
        r.registeredQuantity != (multi ? totalRegistered : d.registeredQuantity) ||
        r.remainingQuantity != (multi ? totalTarget - totalRegistered : d.remainingQuantity)) {
      throw StateError('Summary context changed. Refresh required.');
    }
    final approved = r.approvedSummary;
    if (approved != null &&
        (approved.status != 'Approved' ||
         r.currentSummaryMetadata?.status != 'Approved' ||
         !_same(approved.id, r.currentSummaryMetadata!.summaryId) ||
         approved.revision != r.currentSummaryMetadata!.revision ||
         !_same(approved.crabLotId, lot.id) ||
         !_same(approved.stockingAssignmentId, a.id) ||
         !_same(approved.farmingAreaId, a.farmingAreaId) ||
         !_same(approved.responsibleManagerId, manager) ||
         !_same(approved.inspectionReportId, a.inspectionReportId))) {
      throw StateError('Approved summary identity mismatch.');
    }
    final s = r.summary;
    if (s != null && (!_same(s.crabLotId, lot.id) ||
        !_same(s.stockingAssignmentId, a.id) ||
        !_same(s.farmingAreaId, a.farmingAreaId) ||
        !_same(s.responsibleManagerId, manager) ||
        !_same(s.inspectionReportId, a.inspectionReportId))) {
      throw StateError('Summary identity mismatch.');
    }
    final h = await _api.fetchStockingSummaryHistory(pinnedToken, lot.id);
    guard();
    if (!_same(h.crabLotId, lot.id) || !_same(h.stockingAssignmentId, a.id) ||
        !_same(h.farmingAreaId, a.farmingAreaId) ||
        !_same(h.responsibleManagerId, manager) ||
        !_same(h.assignedStaffUserId, a.assignedStaffUserId) ||
        h.lotConcurrencyVersion != r.lotConcurrencyVersion ||
        h.assignmentConcurrencyVersion != r.assignmentConcurrencyVersion ||
        h.lotStatus != r.lotStatus || h.assignmentStatus != r.assignmentStatus ||
        (r.historyCount != null && h.historyCount != r.historyCount)) {
      throw StateError('Summary history context changed. Refresh required.');
    }
    final metadata = r.currentSummaryMetadata;
    if (metadata != null) {
      final matches = h.revisions.where((v) => _same(v.summaryId, metadata.summaryId)).toList();
      if (matches.length != 1 || matches.single.concurrencyVersion != metadata.concurrencyVersion ||
          matches.single.status != metadata.status || matches.single.revision != metadata.revision) {
        throw StateError('Summary revision changed. Refresh required.');
      }
    }
    return (review: r, history: h);
  }

  final Set<String> _summaryReviewLocks = {};
  final Set<String> _summaryReviewUncertain = {};
  final Set<String> _summaryReviewConfirmed = {};

  String _summaryReviewKey(CrabLotStockingSummaryReviewDto r) =>
      '${r.crabLotId.toLowerCase()}:${r.currentSummaryMetadata?.summaryId.toLowerCase()}';

  bool canReviewSummary(FarmingBatchRecord lot, CrabLotStockingSummaryReviewDto r,
      {required bool approve}) {
    if (!canManageLot(lot) || !_same(lot.id, r.crabLotId) ||
        !_same(r.responsibleManagerId, _session.user.id) ||
        !_areas(lot).contains(r.farmingAreaId.toLowerCase()) ||
        !_session.farms.any((f) => _same(f.id, r.farmingAreaId)) ||
        _summaryReviewLocks.contains(_summaryReviewKey(r)) ||
        _summaryReviewUncertain.contains(_summaryReviewKey(r)) ||
        _summaryReviewConfirmed.contains(_summaryReviewKey(r))) return false;
    try {
      StockingReviewRequest(r, approve: approve, notes: approve ? null : 'validation');
      return true;
    } on Object { return false; }
  }

  Future<CrabLotStockingExecutionStatus> executeSummaryReview(
    FarmingBatchRecord lot, StockingReviewRequest request, {
    required int expectedScopeGeneration, required bool Function() viewCurrent,
  }) async {
    final r = request.review;
    final key = _summaryReviewKey(r);
    if (!viewCurrent() || !isScopeCurrent(expectedScopeGeneration) ||
        !canReviewSummary(lot, r, approve: request.approve) ||
        !_summaryReviewLocks.add(key)) return CrabLotStockingExecutionStatus.rejected;
    final pinnedToken = token;
    final signature = _scopeSignature();
    bool current() => viewCurrent() && isScopeCurrent(expectedScopeGeneration) &&
        _isManager && token == pinnedToken && _scopeSignature() == signature;
    bool invoked = false;
    try {
      final fresh = (await readSummaryMonitor(lot, viewCurrent: current)).review;
      final m = r.currentSummaryMetadata!;
      final n = fresh.currentSummaryMetadata;
      if (!current() || n == null || !_same(n.summaryId, m.summaryId) ||
          n.revision != m.revision || n.status != m.status ||
          n.concurrencyVersion != m.concurrencyVersion ||
          fresh.lotConcurrencyVersion != r.lotConcurrencyVersion ||
          fresh.assignmentConcurrencyVersion != r.assignmentConcurrencyVersion ||
          !_same(fresh.stockingAssignmentId, r.stockingAssignmentId) ||
          !_same(fresh.responsibleManagerId, r.responsibleManagerId) ||
          !_same(fresh.assignedStaffUserId, r.assignedStaffUserId) ||
          !_same(fresh.farmingAreaId, r.farmingAreaId) ||
          !_same(fresh.inspectionReportId, r.inspectionReportId) ||
          fresh.stockedAt != r.stockedAt || n.submittedAt != m.submittedAt ||
          n.submittedByUserId != m.submittedByUserId) {
        return CrabLotStockingExecutionStatus.rejected;
      }
      final checked = StockingReviewRequest(fresh, approve: request.approve, notes: request.notes);
      if (!current()) return CrabLotStockingExecutionStatus.rejected;
      _summaryReviewUncertain.add(key);
      invoked = true;
      await _api.reviewStockingSummary(pinnedToken, checked);
      _summaryReviewConfirmed.add(key);
      _summaryReviewUncertain.remove(key);
      return CrabLotStockingExecutionStatus.confirmed;
    } on Object {
      return invoked ? CrabLotStockingExecutionStatus.uncertain : CrabLotStockingExecutionStatus.rejected;
    } finally {
      _summaryReviewLocks.remove(key);
    }
  }

  Future<void> loadDetails(String lotId) async {
    if (!_isManager || !_guid(lotId)) return;
    final key = lotId.toLowerCase();
    final generation = _scopeGeneration;
    final read = ++_nextRead;
    final executionToken = token;
    final manager = _session.user.id;
    final signature = _scopeSignature();
    final observedKey = '${manager.toLowerCase()}:$key';
    final previous = _states[key]?.details;
    final known = _confirmedOperations[observedKey]?.operation;
    // Never expose a mutation payload while read authorization is unverified.
    _confirmedOperations.remove(observedKey);
    _readVersions[key] = read;
    _candidateReads.remove(key);
    bool current() =>
        isScopeCurrent(generation) &&
        _readVersions[key] == read &&
        _isManager &&
        token == executionToken &&
        _scopeSignature() == signature;
    void publish(CrabLotStockingState state) {
      if (!current()) return;
      _states[key] = state;
      notifyListeners();
    }

    publish(
      const CrabLotStockingState(status: CrabLotStockingReadStatus.loading),
    );
    try {
      if (!current()) return;
      final lot = await _api.fetchCrabLot(executionToken, lotId);
      if (!current()) return;
      if (!_same(lot.id, lotId) || !canManageLot(lot))
        throw StateError('Lot scope changed.');
      CrabLotStockingDetails? details;
      try {
        details = await _api.fetchCrabLotStockingDetails(
          executionToken,
          lotId,
          managerUserId: manager,
        );
      } on CloudApiException catch (error) {
        if (!current()) return;
        if (!_assignmentNotFound(error) ||
            _observedAssignments.contains(observedKey))
          rethrow;
      }
      if (!current()) return;
      if (details != null) {
        _observedAssignments.add(observedKey);
        if (details.lotCode != lot.batchCode ||
            !_areas(
              lot,
            ).contains(details.assignment.farmingAreaId.toLowerCase()) ||
            details.lotStatus != (lot.rawWorkflowStatus ?? lot.status) ||
            details.stockedAt != lot.stockedAt ||
            details.closedAt != lot.closedAt ||
            (lot.registeredQuantity != null &&
                lot.registeredQuantity != details.registeredQuantity)) {
          throw StateError('Stocking detail scope mismatch.');
        }
        if (previous != null &&
            (!_same(previous.assignment.id, details.assignment.id) ||
                details.lotConcurrencyVersion <
                    previous.lotConcurrencyVersion ||
                details.assignment.concurrencyVersion <
                    previous.assignment.concurrencyVersion)) {
          throw StateError('Stale stocking details.');
        }
        if (known != null &&
            (!_same(known.assignment.id, details.assignment.id) ||
                details.lotConcurrencyVersion < known.lotConcurrencyVersion ||
                details.assignment.concurrencyVersion <
                    known.assignment.concurrencyVersion)) {
          throw StateError('Stocking details precede confirmed operation.');
        }
        // A canonical assignment exists; no second assignment may be sent.
        if (_uncertainAssignments.remove(observedKey)) {
          _confirmedAssignments.add(observedKey);
        }
        publish(
          CrabLotStockingState(
            status: CrabLotStockingReadStatus.available,
            lot: lot,
            details: details,
          ),
        );
        return;
      }
      final inspection = await _api.fetchCrabLotInspectionDetails(
        executionToken,
        lotId,
      );
      if (!current()) return;
      if (!isAcceptedInspectionEligible(lot, inspection))
        throw StateError('Stocking eligibility is not established.');
      final tasks = await _api.fetchCrabLotStockingTasks(
        executionToken,
        managerUserId: manager,
        lotId: lotId,
      );
      if (!current()) return;
      if (tasks.any((task) => _same(task.crabLotId, lotId))) {
        _observedAssignments.add(observedKey);
        throw StateError('Existing stocking task found; reload details.');
      }
      final freshLot = await _api.fetchCrabLot(executionToken, lotId);
      if (!current()) return;
      final freshInspection = await _api.fetchCrabLotInspectionDetails(
        executionToken,
        lotId,
      );
      if (!current()) return;
      if (!_sameLot(lot, freshLot) ||
          !isAcceptedInspectionEligible(freshLot, freshInspection) ||
          inspection.crabLotConcurrencyVersion !=
              freshInspection.crabLotConcurrencyVersion ||
          inspection.assignment?.id != freshInspection.assignment?.id ||
          inspection.latestReport?.id != freshInspection.latestReport?.id ||
          inspection.latestReport?.concurrencyVersion !=
              freshInspection.latestReport?.concurrencyVersion ||
          inspection.latestReport?.actualLiveQuantity !=
              freshInspection.latestReport?.actualLiveQuantity) {
        throw StateError('Stocking snapshot changed.');
      }
      publish(
        CrabLotStockingState(
          status: CrabLotStockingReadStatus.absent,
          lot: freshLot,
          inspection: freshInspection,
        ),
      );
    } catch (_) {
      // Do not expose response bodies or authentication data to UI/logs.
      publish(
        const CrabLotStockingState(
          status: CrabLotStockingReadStatus.failed,
          message: 'Không thể xác minh thông tin phân công thả cua.',
        ),
      );
    }
  }

  Future<(FarmingBatchRecord, Map<String, int>, int)> loadStockingPlan(
      FarmingBatchRecord lot) async {
    final generation = scopeGeneration;
    if (!canManageLot(lot)) throw StateError('Không có quyền quản lý lô.');
    final inspection = await _api.fetchCrabLotInspectionDetails(token, lot.id);
    final fresh = await _api.fetchCrabLot(token, lot.id);
    if (!isScopeCurrent(generation) || !canManageLot(fresh) ||
        fresh.displayWorkflowStatus != CrabLotWorkflowStatus.pendingStocking ||
        (inspection.latestReport?.stockingQuantity ?? 0) <= 0) {
      throw StateError('Hãy chốt số cua tiếp nhận trước khi phân bổ.');
    }
    final capacity = await _api.fetchImportCapacity(token,
      fresh.farmingAreaIds.map((id) => id.toLowerCase()).toSet(), lotId: lot.id);
    if (!isScopeCurrent(generation)) throw StateError('Phạm vi quản lý đã thay đổi.');
    return (fresh, capacity, inspection.crabLotConcurrencyVersion);
  }

  Future<void> saveStockingPlan(FarmingBatchRecord lot, int version,
      Map<String, int> plan) async {
    final generation = scopeGeneration;
    if (!canManageLot(lot)) throw StateError('Không có quyền quản lý lô.');
    await _api.adjustCrabLotAreaPlan(token, lot.id, version, plan);
    if (!isScopeCurrent(generation)) throw StateError('Phạm vi quản lý đã thay đổi.');
  }

  final Set<String> _multiAreaPending = {};

  Future<List<CrabLotStockingTask>> loadAreaTasks(FarmingBatchRecord lot) async {
    final generation = _scopeGeneration;
    if (!canManageLot(lot)) throw StateError('Không có quyền quản lý lô.');
    final tasks = await _api.fetchCrabLotStockingTasks(
      token,
      managerUserId: _session.user.id,
      lotId: lot.id,
    );
    if (!isScopeCurrent(generation) || !canManageLot(lot)) {
      throw StateError('Phạm vi quản lý đã thay đổi.');
    }
    return tasks.where((t) => _same(t.crabLotId, lot.id)).toList();
  }

  Future<CrabLotStockingTask> assignAreaTask(FarmingBatchRecord lot, String area, List<String> staffIds) async {
    final generation = _scopeGeneration;
    final key = '${lot.id.toLowerCase()}:${area.toLowerCase()}';
    if (!canManageLot(lot) || !_multiAreaPending.add(key)) {
      throw StateError('Phân công đang được xử lý. Vui lòng tải lại.');
    }
    bool current() => isScopeCurrent(generation) && canManageLot(lot);
    var sent = false;
    try {
      final executionToken = token;
      final (fresh, inspection, tasks, rows, candidates) = await (
        _api.fetchCrabLot(executionToken, lot.id),
        _api.fetchCrabLotInspectionDetails(executionToken, lot.id),
        loadAreaTasks(lot),
        _api.fetchAreaInspections(executionToken, lot.id),
        loadTeamCandidates(lot, area, generation),
      ).wait;
      final original = fresh.plannedAreaQuantities[area.toLowerCase()] ??
          (fresh.farmingAreaIds.length == 1 ? inspection.latestReport?.stockingQuantity ?? 0 : 0);
      final decisions = StockingAreaDecisions.fromRows(rows, expectedAreas: fresh.farmingAreaIds);
      final target = decisions.target(area, original);
      if (!current() || token != executionToken ||
          !_areas(fresh).contains(area.toLowerCase()) ||
          (fresh.concurrencyVersion != null &&
              fresh.concurrencyVersion != inspection.crabLotConcurrencyVersion) ||
          !isAcceptedInspectionEligible(fresh, inspection, allowStarted: true) ||
          target <= 0 || tasks.any((t) => _same(t.farmingAreaId, area))) {
        throw StateError('Kế hoạch hoặc phân công đã thay đổi.');
      }
      if (!current() || staffIds.isEmpty || staffIds.any((staff) =>
          !_same(staff, _session.user.id) && !candidates.any((x) => _same(x.id, staff)))) {
        throw StateError('Nhân viên không còn hợp lệ.');
      }
      final report = inspection.latestReport!;
      sent = true;
      final operation = await _api.assignCrabLotStocking(executionToken, lot.id,
        AssignCrabLotStockingRequest(staffUserId: staffIds.first, staffUserIds: staffIds, farmingAreaId: area,
          expectedLotVersion: inspection.crabLotConcurrencyVersion),
        managerUserId: _session.user.id, expectedInspectionReportId: report.id,
        expectedTargetQuantity: target, expectedLotCode: fresh.batchCode);
      _multiAreaPending.remove(key);
      return CrabLotStockingTask.fromAssignedOperation(operation);
    } on ParallelWaitError catch (error) {
      _multiAreaPending.remove(key);
      final (lotError, inspectionError, taskError, areaError, staffError) =
          error.errors as (AsyncError?, AsyncError?, AsyncError?, AsyncError?, AsyncError?);
      final cause = (lotError ?? inspectionError ?? taskError ?? areaError ?? staffError)!;
      Error.throwWithStackTrace(cause.error, cause.stackTrace);
    } catch (_) {
      // A response may be lost after commit. Reload tasks before retrying.
      if (!sent) _multiAreaPending.remove(key);
      rethrow;
    }
  }

  Future<List<({String id, int missing, String reason, String? reporter, DateTime? reportedAt})>> loadShortfalls(CrabLotStockingTask task) =>
      _api.fetchStockingShortfalls(token, task);

  Future<List<({String? reason, int before, int after, String? approver, DateTime approvedAt, String? reporter, DateTime? reportedAt})>>
      loadShortfallHistory(CrabLotStockingTask task) => _api.fetchStockingShortfallHistory(token, task);

  Future<void> approveShortfall(CrabLotStockingTask task, String reportId) =>
      _api.approveStockingShortfall(token, task, reportId);

  Future<void> updateAreaTeam(CrabLotStockingTask task, List<String> staffIds, {String? reason}) async {
    final generation = _scopeGeneration;
    if (!_isManager || !isScopeCurrent(generation)) throw StateError('Không có quyền quản lý.');
    await _api.updateCrabLotStockingTeam(token, task, staffIds, reason: reason);
    if (!isScopeCurrent(generation)) throw StateError('Phạm vi quản lý đã thay đổi.');
  }

  String get currentManagerId => _session.user.id;
  String get currentManagerName => _session.user.displayName;

  Future<CrabLotStockingDetails> loadManagerExecution(String lotId, String area) =>
      _api.fetchCrabLotStockingDetails(token, lotId, managerUserId: currentManagerId, areaId: area);

  Future<List<({String id, String code, String rowId, String rowName})>> loadExecutionBoxes(String area) =>
      _api.managerStockingBoxes(token, area);

  Future<String> holdExecutionBoxes(CrabLotStockingDetails details, List<String> boxes, String? previous) =>
      _api.holdManagerStockingBoxes(token, details, boxes, previous);

  Future<void> releaseExecutionBoxes(String holdId) =>
      _api.releaseManagerStockingBoxes(token, holdId);

  Future<void> executeManagerStocking(CrabLotStockingDetails details, String action,
      {Map<String, dynamic> fields = const {}, List<List<StockingRegistrationPhoto>> photoSets = const []}) async {
    final generation = scopeGeneration;
    final accessToken = token;
    if (!_isManager || !details.isAssignedStaff ||
        !_same(details.assignment.assignedByUserId, currentManagerId)) {
      throw StateError('Bạn chưa tự phân công tại khu này.');
    }
    if (action == 'register') {
      final items = (fields['items'] as List).cast<Map<String, dynamic>>();
      if (items.length != photoSets.length) throw ArgumentError('Thiếu dữ liệu ảnh.');
      final uploaded = <Map<String, dynamic>>[];
      for (var i = 0; i < items.length; i++) {
        final photos = photoSets[i];
        if (photos.isEmpty || photos.length > 5) throw ArgumentError('Chọn từ 1 đến 5 ảnh mỗi con.');
        final urls = <String>[];
        for (final photo in photos) {
          if (!isScopeCurrent(generation) || accessToken != token) {
            throw StateError('Phiên quản lý đã thay đổi.');
          }
          urls.add(await _api.uploadStockingRegistrationPhoto(accessToken, photo));
        }
        uploaded.add({...items[i], 'imageUrls': urls});
      }
      final hold = await _api.holdManagerStockingBoxes(accessToken, details,
        items.map((item) => item['boxId'] as String).toList(), fields['stockingHoldId'] as String?);
      fields = {...fields, 'items': uploaded, 'stockingHoldId': hold};
    }
    if (!isScopeCurrent(generation) || accessToken != token) {
      throw StateError('Phiên quản lý đã thay đổi.');
    }
    await _api.executeManagerStocking(accessToken, details, action, fields: fields);
  }

  Future<void> clearAreaAssignmentUncertainty(FarmingBatchRecord lot, String area) async {
    final tasks = await loadAreaTasks(lot);
    final key = '${lot.id.toLowerCase()}:${area.toLowerCase()}';
    if (!tasks.any((t) => _same(t.farmingAreaId, area))) _multiAreaPending.remove(key);
  }

  /// Execute one assignment against the exact snapshot reviewed by the Manager.
  /// A transport or response failure after invocation is deliberately uncertain.
  Future<int> loadStockingCapacity(FarmingBatchRecord lot, String area,
      {required int expectedScopeGeneration}) async {
    if (!isScopeCurrent(expectedScopeGeneration) || !_isManager ||
        !_areas(lot).contains(area.toLowerCase())) {
      throw StateError('Phạm vi khu đã thay đổi.');
    }
    final result = await _api.fetchStockingCapacity(token, lot.id, area);
    if (!isScopeCurrent(expectedScopeGeneration)) {
      throw StateError('Phạm vi khu đã thay đổi.');
    }
    return result;
  }

  Future<CrabLotStockingExecutionResult> assignStocking(
    FarmingBatchRecord lot,
    AssignCrabLotStockingRequest request, {
    required int expectedScopeGeneration,
    required String expectedInspectionReportId,
    required int expectedTargetQuantity,
  }) async {
    const rejected = CrabLotStockingExecutionResult(
      CrabLotStockingExecutionStatus.rejected,
      message: 'Không thể xác minh điều kiện phân công. Vui lòng tải lại.',
    );
    const uncertain = CrabLotStockingExecutionResult(
      CrabLotStockingExecutionStatus.uncertain,
      message: 'Chưa xác định kết quả phân công. Không gửi lại thao tác.',
    );
    final key = lot.id.toLowerCase();
    final actorKey = _executionKey(lot.id);
    if (!isScopeCurrent(expectedScopeGeneration) ||
        !canAssignStocking(lot) ||
        CrabLotStockingValidator.validateAssignRequest(
              lotId: lot.id,
              request: request,
            ) !=
            null ||
        !_guid(expectedInspectionReportId) ||
        CrabLotStockingValidator.validateTargetQuantity(
              expectedTargetQuantity,
            ) !=
            null ||
        !_areas(lot).contains(request.farmingAreaId.toLowerCase()) ||
        _same(request.staffUserId, _session.user.id)) {
      return rejected;
    }
    final original = stateFor(lot.id).inspection!;
    final originalReport = original.latestReport!;
    if (!_same(originalReport.id, expectedInspectionReportId) ||
        originalReport.actualLiveQuantity != expectedTargetQuantity ||
        original.crabLotConcurrencyVersion != request.expectedLotVersion ||
        !_executionLocks.add(actorKey)) {
      return rejected;
    }
    final executionToken = token;
    final manager = _session.user.id;
    final signature = _scopeSignature();
    bool current() =>
        isScopeCurrent(expectedScopeGeneration) &&
        _isManager &&
        token == executionToken &&
        _scopeSignature() == signature;
    bool postStarted = false;
    try {
      invalidateStaffCandidates(lot.id);
      notifyListeners();
      if (!current()) return rejected;
      final expectedRead = _nextRead + 1;
      await loadDetails(lot.id);
      if (!current() || _readVersions[key] != expectedRead) return rejected;
      final fresh = _states[key];
      final freshLot = fresh?.lot;
      final inspection = fresh?.inspection;
      final report = inspection?.latestReport;
      if (fresh == null ||
          fresh.status != CrabLotStockingReadStatus.absent ||
          freshLot == null ||
          inspection == null ||
          report == null ||
          !_sameLot(lot, freshLot) ||
          !isAcceptedInspectionEligible(freshLot, inspection) ||
          !_same(report.id, expectedInspectionReportId) ||
          report.actualLiveQuantity != expectedTargetQuantity ||
          report.concurrencyVersion != originalReport.concurrencyVersion ||
          inspection.assignment?.id != original.assignment?.id ||
          inspection.assignment?.concurrencyVersion !=
              original.assignment?.concurrencyVersion ||
          inspection.crabLotConcurrencyVersion != request.expectedLotVersion ||
          !_areas(freshLot).contains(request.farmingAreaId.toLowerCase()) ||
          _observedAssignments.contains(actorKey) ||
          _uncertainAssignments.contains(actorKey) ||
          _confirmedAssignments.contains(actorKey)) {
        return rejected;
      }
      final staff = await _api.fetchHarvestAssignmentStaff(
        executionToken,
        farmingAreaId: request.farmingAreaId,
      );
      final seen = <String, HarvestAssignmentStaff>{};
      for (final item in staff) {
        if (!_guid(item.id) || _same(item.id, manager)) return rejected;
        final prior = seen[item.id.toLowerCase()];
        if (prior != null && prior.fullName != item.fullName) return rejected;
        seen[item.id.toLowerCase()] = item;
      }
      if (!seen.containsKey(request.staffUserId.toLowerCase()) ||
          !current() ||
          _readVersions[key] != expectedRead ||
          !identical(_states[key], fresh) ||
          !isAcceptedInspectionEligible(freshLot, inspection) ||
          _observedAssignments.contains(actorKey)) {
        return rejected;
      }
      // No await between the final local check and the one POST invocation.
      _uncertainAssignments.add(actorKey);
      postStarted = true;
      final operation = await _api.assignCrabLotStocking(
        executionToken,
        lot.id,
        request,
        managerUserId: manager,
        expectedInspectionReportId: expectedInspectionReportId,
        expectedTargetQuantity: expectedTargetQuantity,
        expectedLotCode: freshLot.batchCode,
      );
      if (!_disposed) {
        _observedAssignments.add(actorKey);
        _confirmedAssignments.add(actorKey);
        _uncertainAssignments.remove(actorKey);
        if (current()) {
          _confirmedOperations[actorKey] = (
            generation: expectedScopeGeneration,
            lot: freshLot,
            operation: operation,
          );
        }
      }
      if (!current()) {
        return const CrabLotStockingExecutionResult(
          CrabLotStockingExecutionStatus.confirmed,
        );
      }
      // A failed read cannot undo the verified mutation result.
      await loadDetails(lot.id);
      return CrabLotStockingExecutionResult(
        CrabLotStockingExecutionStatus.confirmed,
        operation: current() ? operation : null,
      );
    } catch (_) {
      if (_confirmedAssignments.contains(actorKey)) {
        return CrabLotStockingExecutionResult(
          CrabLotStockingExecutionStatus.confirmed,
          operation: current()
              ? _confirmedOperations[actorKey]?.operation
              : null,
        );
      }
      return postStarted ? uncertain : rejected;
    } finally {
      _executionLocks.remove(actorKey);
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    ++_scopeGeneration;
    _states.clear();
    _readVersions.clear();
    _candidateReads.clear();
    _observedAssignments.clear();
    _executionLocks.clear();
    _uncertainAssignments.clear();
    _confirmedAssignments.clear();
    _confirmedOperations.clear();
    super.dispose();
  }
}
