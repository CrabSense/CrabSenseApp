import 'package:flutter/foundation.dart';

import '../models/auth_models.dart';
import '../models/crab_lot_status.dart';
import '../models/crab_lot_inspection_models.dart';
import '../utils/crab_lot_inspection_validator.dart';
import '../models/production_models.dart';
import 'cloud_api_client.dart';

class CrabLotInboundKpis {
  const CrabLotInboundKpis({
    required this.totalLots,
    required this.totalCrabs,
    required this.placedCrabs,
    required this.pendingCrabs,
    required this.rejectedCrabs,
    required this.supplierCount,
    required this.lotsThisMonth,
    required this.crabsThisMonth,
  });

  final int totalLots;
  final int totalCrabs;
  final int placedCrabs;
  final int pendingCrabs;
  final int rejectedCrabs;
  final int supplierCount;
  final int lotsThisMonth;
  final int crabsThisMonth;

  int get placedPct => totalCrabs <= 0 ? 0 : ((placedCrabs / totalCrabs) * 100).round();
  int get pendingPct => totalCrabs <= 0 ? 0 : ((pendingCrabs / totalCrabs) * 100).round();
  int get rejectedPct => totalCrabs <= 0 ? 0 : ((rejectedCrabs / totalCrabs) * 100).round();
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
    this.error,
  });

  final CrabLotInspectionLoadStatus status;
  final CrabLotInspectionDetails? details;
  final CrabLotDirectInspectionResponse? confirmedResponse;
  final String? error;

  bool get isLoading =>
      status == CrabLotInspectionLoadStatus.loading;

  bool get isSubmitting =>
      status == CrabLotInspectionLoadStatus.submitting;

  bool get isVerifiedEmpty =>
      status == CrabLotInspectionLoadStatus.loaded &&
      details != null &&
      details!.isEmpty &&
      confirmedResponse == null;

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

  bool get isConfirmed =>
      outcome == CrabLotDirectInspectionOutcome.confirmed;

  bool get requiresRefresh =>
      isConfirmed && !refreshComplete;
}

class CrabLotInboundService extends ChangeNotifier {
  CrabLotInboundService({
    required AuthSession session,
    CloudApiClient? api,
  })  : _session = session,
        _api = api ?? CloudApiClient();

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
      !_inspectionDisposed &&
      generation == _inspectionScopeGeneration;

  CrabLotInspectionState inspectionStateFor(String lotId) {
    final lot = findById(lotId);

    if (_inspectionDisposed ||
        lot == null ||
        !canManageLot(lot)) {
      return const CrabLotInspectionState();
    }

    return _inspectionStates[lotId] ??
        const CrabLotInspectionState();
  }
  String get areaId => _session.selectedFarm.id;
  bool canManageLot(FarmingBatchRecord lot) => _session.user.role == UserRoles.farmManager && areaId.isNotEmpty && !lot.isPartialScope && lot.farmingAreaIds.contains(areaId) && lot.farmingAreaIds.every((id) => _session.farms.any((f) => f.id == id));
  /// Metadata editing does not perform a workflow transition.
  /// Backend validation remains responsible for protected fields.
  bool canEditLot(FarmingBatchRecord lot) =>
      canManageLot(lot) && !lot.isClosed;

  /// Generic lot photos are separate from inspection evidence.
  bool canUploadLotPhotos(FarmingBatchRecord lot) =>
      canManageLot(lot) && !lot.isClosed;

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
  bool canDeleteLot(FarmingBatchRecord lot) =>
      canManageLot(lot) &&
      !lot.isClosed &&
      lot.hasKnownWorkflowStatus &&
      lot.registeredQuantity == 0;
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

  CrabLotInboundKpis get kpis {
    final now = DateTime.now();
    var lotsThisMonth = 0;
    var crabsThisMonth = 0;
    var totalCrabs = 0;
    var placed = 0;
    var pending = 0;
    var rejected = 0;
    final suppliers = <String>{};

    for (final lot in _lots) {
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
      if (_statusFilter != null && (lot.isClosed || lot.displayWorkflowStatus != _statusFilter)) {
        return false;
      }
      if (_supplierFilter.isNotEmpty &&
          (lot.supplierName ?? '').trim() != _supplierFilter) {
        return false;
      }
      if (_from != null) {
        final d = DateTime(lot.startDate.year, lot.startDate.month, lot.startDate.day);
        final f = DateTime(_from!.year, _from!.month, _from!.day);
        if (d.isBefore(f)) return false;
      }
      if (_to != null) {
        final d = DateTime(lot.startDate.year, lot.startDate.month, lot.startDate.day);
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
      switch (_sort) {
        case CrabLotSort.newest:
          return b.startDate.compareTo(a.startDate);
        case CrabLotSort.oldest:
          return a.startDate.compareTo(b.startDate);
        case CrabLotSort.qtyHigh:
          return b.initialQuantity.compareTo(a.initialQuantity);
        case CrabLotSort.qtyLow:
          return a.initialQuantity.compareTo(b.initialQuantity);
        case CrabLotSort.progress:
          return b.allocationPercent.compareTo(a.allocationPercent);
      }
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

    return state.isVerifiedEmpty &&
        details != null &&
        details.crabLotId == current.id &&
        details.crabLotStatus == 'Pending' &&
        details.declaredQuantity == current.initialQuantity &&
        details.declaredDeadOnArrival == current.deadOnArrival;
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
    if (!_canReadInspection(lotId) ||
        _inspectionExecutionIds.contains(lotId)) {
      return null;
    }

    final previous = inspectionStateFor(lotId);

    // Execution owns the state while a POST is in progress.
    if (previous.isSubmitting || previous.isLoading) {
      return null;
    }

    if (!force &&
        previous.status == CrabLotInspectionLoadStatus.loaded) {
      return previous.details;
    }

    final generation = _inspectionScopeGeneration;
    final version = (_inspectionReadVersions[lotId] ?? 0) + 1;

    _inspectionReadVersions[lotId] = version;

    _inspectionStates[lotId] = CrabLotInspectionState(
      status: CrabLotInspectionLoadStatus.loading,
      confirmedResponse: previous.confirmedResponse,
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

      // A confirmed mutation cannot be replaced by an empty GET.
      if (confirmed != null &&
          (details.assignment?.id != confirmed.inspectionAssignmentId ||
              !details.reports.any(
                (report) =>
                    report.id == confirmed.id && report.isAccepted,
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
      );

      notifyListeners();
      return details;
    } catch (e) {
      if (!_isInspectionReadCurrent(lotId, generation, version)) {
        return null;
      }

      final confirmed = previous.confirmedResponse;

      _inspectionStates[lotId] = CrabLotInspectionState(
        status: confirmed != null
            ? CrabLotInspectionLoadStatus.accepted
            : previous.status == CrabLotInspectionLoadStatus.uncertain
                ? CrabLotInspectionLoadStatus.uncertain
                : CrabLotInspectionLoadStatus.unavailable,
        confirmedResponse: confirmed,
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
            previous.status == CrabLotInspectionLoadStatus.uncertain) {
          _inspectionStates[lotId] = CrabLotInspectionState(
            status: state?.confirmedResponse != null
                ? CrabLotInspectionLoadStatus.accepted
                : CrabLotInspectionLoadStatus.uncertain,
            confirmedResponse: state?.confirmedResponse,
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
        details.crabLotStatus == 'Pending' &&
        details.declaredQuantity == lot.initialQuantity &&
        details.declaredDeadOnArrival == lot.deadOnArrival &&
        details.isEmpty;
  }

  String _inspectionError(Object error) =>
      error is CloudApiException ? error.message : '$error';

  /// Perform Manager Direct Inspection exactly once per execution.
  ///
  /// Validation and preflight reads occur under a per-lot lock.
  /// Backend acceptance is retained independently of refresh success.
  Future<CrabLotDirectInspectionExecutionResult>
      executeDirectInspection(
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

    final initialError =
        CrabLotInspectionValidator.validateRequest(request);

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

    _inspectionReadVersions[lotId] =
        (_inspectionReadVersions[lotId] ?? 0) + 1;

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

      final validationError =
          CrabLotInspectionValidator.validateRequest(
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

      if (confirmed.inspectorUserId != _session.user.id ||
          confirmed.responsibleManagerId != _session.user.id ||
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

  Future<void> load() async {
    if (areaId.isEmpty) return;
    final generation = ++_generation;
    final area = areaId;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final rows = await _api.fetchCrabLots(token);
      if (generation != _generation) return;
      _lots = rows.where((l) => l.farmingAreaIds.contains(area)).toList();
      _error = null;
    } on CloudApiException catch (e) {
      if (generation != _generation) return;
      _error = e.message;
    } catch (e) {
      if (generation != _generation) return;
      _error = '$e';
    } finally {
      if (generation == _generation) { _loading = false; notifyListeners(); }
    }
  }

  Future<FarmingBatchRecord?> refreshOne(String id) async {
    if (areaId.isEmpty) return null;
    final generation = _generation;
    final area = areaId;
    try {
      final lot = await _api.fetchCrabLot(token, id);
      if (generation != _generation || !lot.farmingAreaIds.contains(area)) return null;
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
    if (!lot.farmingAreaIds.contains(areaId)) return;
    _lots = [lot, ..._lots.where((l) => l.id != lot.id)];
    notifyListeners();
  }

  Future<FarmingBatchRecord?> updateInfo(
    String id, {
    String? name,
    String? supplierName,
    String? notes,
    int? quantity,
    DateTime? importDate,
  }) async {
    final current = findById(id);
    if (current == null || !canEditLot(current)) {
      _error = 'L\u00F4 kh\u00F4ng \u0111\u1EE7 \u0111i\u1EC1u ki\u1EC7n ch\u1EC9nh s\u1EEDa.';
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
        quantity: quantity,
        importDate: importDate,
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

  Future<FarmingBatchRecord?> uploadPhotos(String lotId, List<String> paths) async {
    final current = findById(lotId);
    if (current == null || !canUploadLotPhotos(current)) {
      _error = 'L\u00F4 kh\u00F4ng \u0111\u1EE7 \u0111i\u1EC1u ki\u1EC7n th\u00EAm \u1EA3nh.';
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
    _error = 'Kh\u00F4ng th\u1EC3 h\u1EE7y l\u00F4 b\u1EB1ng c\u1EADp nh\u1EADt tr\u1EA1ng th\u00E1i tr\u1EF1c ti\u1EBFp.';
    notifyListeners();
    return null;
  }

  Future<FarmingBatchRecord?> close(String id, String disposition) async {
    final lot = findById(id);
    if (lot == null || !canCloseLot(lot) || disposition.trim().isEmpty) {
      _error = 'Lô không thể kết thúc hoặc thiếu phương án xử lý.';
      notifyListeners(); return null;
    }
    final generation = _generation;
    try {
      final next = await _api.closeCrabLot(token,id,disposition:disposition.trim());
      if (generation != _generation) return null;
      _lots = [next,..._lots.where((l)=>l.id != id)];
      _error = null; notifyListeners(); return next;
    } catch (e) {
      if (generation == _generation) { _error = '$e'; notifyListeners(); }
      return null;
    }
  }

  Future<bool> deleteUnused(String id) async {
    final lot = findById(id);
    if (lot == null || !canDeleteLot(lot)) {
      _error = 'Chỉ xóa lô chưa kết thúc và không có cua tham chiếu.';
      notifyListeners(); return false;
    }
    final generation = _generation;
    try {
      await _api.deleteBatch(token,id);
      if (generation != _generation) return false;
      _lots = _lots.where((l)=>l.id != id).toList();
      _error = null; notifyListeners(); return true;
    } catch (e) {
      if (generation == _generation) { _error = '$e'; notifyListeners(); }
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
    super.dispose();
  }
}
