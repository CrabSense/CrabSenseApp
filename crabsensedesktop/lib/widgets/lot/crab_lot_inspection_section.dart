import '../../theme/lot_detail_design.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/crab_lot_status.dart';
import '../../models/crab_lot_inspection_models.dart';
import '../../models/production_models.dart';
import '../crab/crab_auth_image.dart';
import '../../services/crab_lot_inbound_service.dart';
import '../../services/crab_service.dart';
import '../../theme/dashboard_theme.dart';
import 'crab_lot_direct_inspection_dialog.dart';
import 'crab_lot_area_inspection_panel.dart';
import 'crab_lot_staff_review_dialog.dart';

/// Shared Manager inspection entry point for both detail surfaces.
///
/// All canonical state and mutation protection remain in the service.
class CrabLotInspectionSection extends StatefulWidget {
  const CrabLotInspectionSection({
    super.key,
    required this.service,
    required this.crabService,
    required this.lotId,
    this.enabled = true,
    this.onInspectionDialogVisibilityChanged,
    this.onReportsChanged,
    this.compactTable = false,
  });

  final CrabLotInboundService service;
  final CrabService crabService;
  final String lotId;
  final bool enabled;
  final ValueChanged<bool>? onInspectionDialogVisibilityChanged;
  final VoidCallback? onReportsChanged;
  final bool compactTable;

  @override
  State<CrabLotInspectionSection> createState() =>
      _CrabLotInspectionSectionState();
}

class _CrabLotInspectionSectionState extends State<CrabLotInspectionSection> {
  bool _dialogOpen = false;
  bool _executing = false;
  bool _synchronizing = false;
  bool _synchronizationRequired = false;
  Map<String, String> _staffNames = const {};
  String? _staffNamesRequestKey;

  CrabLotInboundService get _service => widget.service;

  @override
  void initState() {
    super.initState();
    _service.addListener(_onServiceChanged);
    _scheduleInitialLoad();
  }

  @override
  void didUpdateWidget(
    covariant CrabLotInspectionSection oldWidget,
  ) {
    super.didUpdateWidget(oldWidget);

    if (!identical(oldWidget.service, widget.service)) {
      oldWidget.service.removeListener(_onServiceChanged);
      _service.addListener(_onServiceChanged);
    }

    if (!identical(oldWidget.service, widget.service) ||
        !identical(oldWidget.crabService, widget.crabService) ||
        oldWidget.lotId != widget.lotId) {
      _dialogOpen = false;
      _executing = false;
      _synchronizing = false;
      _synchronizationRequired = false;
      _staffNames = const {};
      _staffNamesRequestKey = null;
      _scheduleInitialLoad();
    }
  }

  @override
  void dispose() {
    _service.removeListener(_onServiceChanged);
    super.dispose();
  }

  void _onServiceChanged() {
    if (!mounted) return;
    setState(() {});
    _scheduleInitialLoad();
  }

  void _scheduleInitialLoad() {
    final service = _service;
    final lotId = widget.lotId;
    final generation = service.inspectionScopeGeneration;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_isCurrent(service, lotId, generation)) return;

      final lot = service.findById(lotId);

      if (lot == null || !service.canManageLot(lot)) return;

      final nameRequestKey = '$lotId:$generation';
      if (_staffNamesRequestKey != nameRequestKey) {
        _staffNamesRequestKey = nameRequestKey;
        unawaited(_loadStaffNames(service, lotId, generation));
      }

      final state = service.inspectionStateFor(lotId);

      if (state.status == CrabLotInspectionLoadStatus.notLoaded) {
        unawaited(_loadInspectionAutomatically(service, lotId, generation));
      }
    });
  }

  Future<void> _loadInspectionAutomatically(
    CrabLotInboundService service,
    String lotId,
    int generation,
  ) async {
    await service.loadInspectionDetails(lotId);
    if (!_isCurrent(service, lotId, generation)) return;

    final state = service.inspectionStateFor(lotId);
    if (state.status != CrabLotInspectionLoadStatus.unavailable &&
        state.status != CrabLotInspectionLoadStatus.uncertain) {
      return;
    }

    await Future<void>.delayed(const Duration(seconds: 2));
    if (!_isCurrent(service, lotId, generation)) return;

    final latest = service.inspectionStateFor(lotId);
    if (latest.status == CrabLotInspectionLoadStatus.unavailable ||
        latest.status == CrabLotInspectionLoadStatus.uncertain) {
      await service.loadInspectionDetails(lotId, force: true);
    }
  }

  Future<void> _loadStaffNames(
    CrabLotInboundService service,
    String lotId,
    int generation,
  ) async {
    try {
      final staff = await service.loadInspectionStaffCandidates(
        lotId,
        expectedScopeGeneration: generation,
      );
      if (!_isCurrent(service, lotId, generation)) return;
      setState(() {
        _staffNames = {
          for (final person in staff)
            if (person.fullName.trim().isNotEmpty)
              person.id.toLowerCase(): person.fullName.trim(),
        };
      });
    } catch (_) {
      // The inspection report remains useful if names cannot be resolved.
    }
  }

  String _personName(String? userId, {required String fallback}) {
    final id = userId?.trim();
    if (id == null || id.isEmpty) return '—';
    if (id.toLowerCase() == _service.currentUserId.toLowerCase()) {
      return _service.currentUserDisplayName;
    }
    return _staffNames[id.toLowerCase()] ?? fallback;
  }

  bool _isCurrent(
    CrabLotInboundService service,
    String lotId,
    int generation,
  ) =>
      mounted &&
      identical(widget.service, service) &&
      widget.lotId == lotId &&
      service.isInspectionScopeCurrent(generation);

  void _message(String message) {
    if (!mounted) return;

    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  bool _sameCacheScope(
    CrabLotInboundService inbound,
    CrabService crabs,
    String lotId,
    int inboundGeneration,
    int crabGeneration,
  ) =>
      _isCurrent(inbound, lotId, inboundGeneration) &&
      identical(widget.crabService, crabs) &&
      crabs.scopeGeneration == crabGeneration &&
      (crabs.canManageCurrentArea ||
          (crabs.allAreasSelected &&
              inbound.allAreasSelected &&
              inbound.findById(lotId) != null &&
              inbound.canManageLot(inbound.findById(lotId)!))) &&
      inbound.allAreasSelected == crabs.allAreasSelected &&
      inbound.areaId.isNotEmpty &&
      inbound.areaId == crabs.farmId &&
      inbound.token == crabs.token;

  bool _matchesInspectionStatus(
    FarmingBatchRecord lot,
    String expectedStatus,
  ) {
    return switch (expectedStatus) {
      'Allocating' ||
      'PendingStocking' =>
        lot.workflowStatus == CrabLotWorkflowStatus.allocating,
      'Cancelled' => lot.workflowStatus == CrabLotWorkflowStatus.cancelled,
      'Pending' ||
      'PendingInspection' ||
      'Inspecting' =>
        lot.workflowStatus == CrabLotWorkflowStatus.pending,
      'PendingApproval' =>
        lot.workflowStatus == CrabLotWorkflowStatus.pendingApproval,
      'Completed' => lot.workflowStatus == CrabLotWorkflowStatus.completed,
      _ => false,
    };
  }

  /// Recognize authoritative acceptance for either inspection mode.
  ///
  /// A retained Staff confirmation remains accepted even if a
  /// subsequent GET cannot reconcile the latest cache state.
  bool _hasAcceptedInspection(
    CrabLotInspectionState state,
  ) {
    if (state.hasAcceptedInspection) {
      return true;
    }

    for (final details in [
      state.details,
      state.confirmedStaffAssignment,
    ]) {
      final assignment = details?.assignment;
      final report = details?.latestReport;

      if (assignment != null &&
          report != null &&
          assignment.inspectionMode == 'StaffInspection' &&
          assignment.status == 'Completed' &&
          report.isAccepted &&
          report.inspectionAssignmentId == assignment.id &&
          report.inspectorUserId == assignment.inspectorUserId &&
          report.reviewedAt != null &&
          report.reviewedByUserId == assignment.responsibleManagerId) {
        return true;
      }
    }

    return false;
  }

  Future<bool> _synchronizeCaches({
    required CrabLotInboundService inbound,
    required CrabService crabs,
    required String lotId,
    required int inboundGeneration,
    required int crabGeneration,
  }) async {
    bool scopeCurrent() => _sameCacheScope(
          inbound,
          crabs,
          lotId,
          inboundGeneration,
          crabGeneration,
        );

    if (!scopeCurrent() || _synchronizing) return false;

    setState(() {
      _synchronizing = true;
      _synchronizationRequired = true;
    });

    try {
      // Refresh the inbound cache from the canonical lot endpoint.
      final lot = await inbound.refreshOne(lotId);

      if (!scopeCurrent()) return false;

      // Independently reconcile the canonical inspection report.
      final details = await inbound.loadInspectionDetails(
        lotId,
        force: true,
      );

      if (!scopeCurrent()) return false;

      // Refresh the second existing cache, even if the first
      // cache could not be fully reconciled.
      final crabRefresh = await crabs.refreshLotsWithResult();

      if (!scopeCurrent()) return false;

      final state = inbound.inspectionStateFor(lotId);

      final expectedStatus = details?.crabLotStatus;

      if (lot == null ||
          details == null ||
          expectedStatus == null ||
          !_hasAcceptedInspection(state) ||
          state.error != null ||
          !crabRefresh ||
          !inbound.canManageLot(lot) ||
          !_matchesInspectionStatus(lot, expectedStatus)) {
        return false;
      }

      FarmingBatchRecord? cachedLot;

      for (final item in crabs.lots) {
        if (item.id == lotId) {
          cachedLot = item;
          break;
        }
      }

      final inboundLot = inbound.findById(lotId);

      if (cachedLot == null ||
          inboundLot == null ||
          !_matchesInspectionStatus(
            inboundLot,
            expectedStatus,
          ) ||
          !_matchesInspectionStatus(
            cachedLot,
            expectedStatus,
          ) ||
          cachedLot.initialQuantity != lot.initialQuantity ||
          cachedLot.deadOnArrival != lot.deadOnArrival ||
          cachedLot.stockedAt != lot.stockedAt ||
          cachedLot.closedAt != lot.closedAt ||
          cachedLot.registeredQuantity != lot.registeredQuantity) {
        return false;
      }

      setState(() => _synchronizationRequired = false);
      return true;
    } catch (_) {
      // A cache refresh failure never changes a confirmed POST
      // into a failed or retryable inspection mutation.
      return false;
    } finally {
      if (scopeCurrent()) {
        setState(() => _synchronizing = false);
      }
    }
  }

  Future<void> _openInspection() async {
    final service = _service;
    final crabs = widget.crabService;
    final crabGeneration = crabs.scopeGeneration;
    final lotId = widget.lotId;
    final generation = service.inspectionScopeGeneration;
    final lot = service.findById(lotId);

    if (!widget.enabled ||
        _dialogOpen ||
        _executing ||
        _synchronizing ||
        !_sameCacheScope(
          service,
          crabs,
          lotId,
          generation,
          crabGeneration,
        ) ||
        lot == null ||
        !service.canDirectInspectLot(lot)) {
      return;
    }

    setState(() => _dialogOpen = true);

    try {
      final ({int available, int total}) capacity;
      try {
        capacity = await service.loadDirectInspectionCapacity(lot);
      } catch (_) {
        if (_isCurrent(service, lotId, generation)) {
          _message('Không tải được số hộp khả dụng. Vui lòng thử lại.');
        }
        return;
      }
      if (!_isCurrent(service, lotId, generation)) return;

      CreateDirectCrabLotInspectionRequest? request;
      widget.onInspectionDialogVisibilityChanged?.call(true);
      try {
        await WidgetsBinding.instance.endOfFrame;
        request = await showCrabLotDirectInspectionDialog(
          context,
          lot: lot,
          availableCapacity: capacity.available,
          totalBoxCount: capacity.total,
        );
      } finally {
        widget.onInspectionDialogVisibilityChanged?.call(false);
      }

      if (!_isCurrent(service, lotId, generation)) return;

      if (request == null ||
          !_sameCacheScope(
            service,
            crabs,
            lotId,
            generation,
            crabGeneration,
          )) {
        return;
      }

      final currentLot = service.findById(lotId);

      if (!widget.enabled ||
          currentLot == null ||
          !service.canDirectInspectLot(currentLot)) {
        _message('Lô cua không còn đủ điều kiện kiểm tra.');
        return;
      }

      setState(() {
        _dialogOpen = false;
        _executing = true;
      });

      final result = await service.executeDirectInspection(
        lotId,
        request,
        expectedScopeGeneration: generation,
      );

      if (!_isCurrent(service, lotId, generation)) return;

      switch (result.outcome) {
        case CrabLotDirectInspectionOutcome.confirmed:
          final synchronized = await _synchronizeCaches(
            inbound: service,
            crabs: crabs,
            lotId: lotId,
            inboundGeneration: generation,
            crabGeneration: crabGeneration,
          );

          if (!_sameCacheScope(
            service,
            crabs,
            lotId,
            generation,
            crabGeneration,
          )) {
            return;
          }

          _message(
            synchronized
                ? 'Kiểm tra lô cua thành công.'
                : 'Kết quả đã được chấp nhận. '
                    'Cần tải lại dữ liệu để đồng bộ.',
          );
          break;

        case CrabLotDirectInspectionOutcome.rejected:
          _message(
            'Không thể thực hiện kiểm tra. '
            'Vui lòng kiểm tra lại thông tin lô.',
          );
          break;

        case CrabLotDirectInspectionOutcome.uncertain:
          _message(
            'Chưa xác minh được kết quả kiểm tra. '
            'Vui lòng tải lại kết quả, không gửi lại.',
          );
          break;

        case CrabLotDirectInspectionOutcome.scopeChanged:
          break;

        case CrabLotDirectInspectionOutcome.alreadySubmitting:
          _message('Lô cua đang được kiểm tra.');
          break;
      }
    } finally {
      if (mounted &&
          identical(widget.service, service) &&
          widget.lotId == lotId) {
        setState(() {
          _dialogOpen = false;
          _executing = false;
        });
      }
    }
  }

  /// Collect Staff assignment input and delegate execution to the service.
  Future<void> _openStaffReview() async {
    final service = _service;
    final crabs = widget.crabService;
    final lotId = widget.lotId;
    final generation = service.inspectionScopeGeneration;
    final crabGeneration = crabs.scopeGeneration;
    final executionToken = service.token;
    final lot = service.findById(lotId);

    bool scopeCurrent() =>
        _sameCacheScope(
          service,
          crabs,
          lotId,
          generation,
          crabGeneration,
        ) &&
        service.token == executionToken;

    if (!widget.enabled ||
        _dialogOpen ||
        _executing ||
        _synchronizing ||
        !scopeCurrent() ||
        lot == null ||
        !service.canReviewStaffInspection(lot)) {
      return;
    }

    final details = service.inspectionStateFor(lotId).details;
    final report = details?.latestReport;
    final assignment = details?.assignment;

    if (details == null ||
        report == null ||
        assignment == null ||
        report.status != 'Submitted') {
      return;
    }

    final reportId = report.id;
    final reportVersion = report.concurrencyVersion;
    final assignmentId = assignment.id;
    final assignmentVersion = assignment.concurrencyVersion;

    setState(() => _dialogOpen = true);

    try {
      if (!mounted || !scopeCurrent()) return;

      var staffName = 'Không tìm thấy tên nhân viên';
      try {
        final candidates = await service.loadInspectionStaffCandidates(
          lotId,
          expectedScopeGeneration: generation,
        );
        for (final candidate in candidates) {
          if (candidate.id.toLowerCase() ==
              assignment.inspectorUserId.toLowerCase()) {
            final name = candidate.fullName.trim();
            if (name.isNotEmpty) staffName = name;
            break;
          }
        }
      } catch (_) {
        // The review remains available if the staff directory is unavailable.
      }

      if (!mounted || !scopeCurrent()) return;

      ReviewCrabLotInspectionReportRequest? request;
      widget.onInspectionDialogVisibilityChanged?.call(true);
      try {
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
        request = await showCrabLotStaffReviewDialog(
          context,
          details: details,
          staffName: staffName,
        );
      } finally {
        widget.onInspectionDialogVisibilityChanged?.call(false);
      }

      if (!mounted || !scopeCurrent() || !widget.enabled || request == null) {
        return;
      }

      final latestLot = service.findById(lotId);
      final latestDetails = service.inspectionStateFor(lotId).details;
      final latestReport = latestDetails?.latestReport;
      final latestAssignment = latestDetails?.assignment;

      if (latestLot == null ||
          !service.canReviewStaffInspection(latestLot) ||
          latestReport == null ||
          latestAssignment == null ||
          latestReport.id != reportId ||
          latestReport.concurrencyVersion != reportVersion ||
          latestAssignment.id != assignmentId ||
          latestAssignment.concurrencyVersion != assignmentVersion ||
          request.expectedReportVersion != reportVersion) {
        _message(
          'Báo cáo kiểm tra đã thay đổi. '
          'Vui lòng tải lại trước khi duyệt.',
        );
        return;
      }

      setState(() {
        _dialogOpen = false;
        _executing = true;
      });

      final result = await service.reviewStaffInspection(
        lotId,
        reportId,
        request,
        expectedScopeGeneration: generation,
      );

      if (!scopeCurrent()) return;

      switch (result.outcome) {
        case CrabLotStaffReviewOutcome.confirmed:
          final acceptedReport = result.response?.latestReport;
          final accepted =
              request.action == CrabLotInspectionReviewAction.accept;

          // A confirmed review is never retried because of GET failure.
          // Both existing caches must be independently reconciled.
          var synchronized = false;

          if (accepted) {
            try {
              synchronized = await _synchronizeCaches(
                inbound: service,
                crabs: crabs,
                lotId: lotId,
                inboundGeneration: generation,
                crabGeneration: crabGeneration,
              );
            } catch (_) {
              // The validated POST response remains authoritative.
              // Synchronization is retried through read-only reload.
              synchronized = false;
            }
          } else {
            synchronized = result.refreshComplete;
          }

          if (!scopeCurrent()) return;

          if (!synchronized) {
            setState(() => _synchronizationRequired = true);
          }

          final message = !accepted
              ? 'Đã từ chối kết quả. Lô cua sẽ được quản lý kiểm tra trực tiếp.'
              : acceptedReport?.result == CrabLotInspectionResult.good
                  ? 'Đã chấp nhận báo cáo. Lô cua chuyển sang phân bổ.'
                  : acceptedReport?.result == CrabLotInspectionResult.bad
                      ? 'Đã chấp nhận báo cáo kiểm tra. Lô cua đã bị hủy.'
                      : 'Đã chấp nhận báo cáo kiểm tra.';

          _message(
            synchronized
                ? message
                : '$message Vui lòng tải lại để đồng bộ thông tin.',
          );
          break;

        case CrabLotStaffReviewOutcome.rejected:
          _message(
            'Không thể duyệt báo cáo. '
            'Vui lòng tải lại và kiểm tra thông tin.',
          );
          break;

        case CrabLotStaffReviewOutcome.uncertain:
          _message(
            'Chưa xác minh được kết quả duyệt báo cáo. '
            'Vui lòng tải lại thông tin, không gửi lại.',
          );
          break;

        case CrabLotStaffReviewOutcome.scopeChanged:
          break;

        case CrabLotStaffReviewOutcome.alreadySubmitting:
          _message('Lô cua đang có thao tác kiểm tra.');
          break;
      }
    } catch (_) {
      if (scopeCurrent()) {
        _message(
          'Không thể hoàn tất thao tác duyệt báo cáo. '
          'Vui lòng tải lại để xác minh kết quả.',
        );
      }
    } finally {
      if (mounted && scopeCurrent()) {
        setState(() {
          _dialogOpen = false;
          _executing = false;
        });
      }
    }
  }

  /// Render an Accept action only for a submitted Staff report.
  ///
  /// Visibility and authorization are separate: a report may exist
  /// without granting this Manager permission to accept it.
  Widget _staffReviewAction(
    CrabLotInspectionState state,
    bool canReview,
  ) {
    final details = state.details ?? state.confirmedStaffAssignment;
    final assignment = details?.assignment;
    final report = details?.latestReport;

    if (assignment == null ||
        assignment.inspectionMode != 'StaffInspection' ||
        report == null ||
        report.status != 'Submitted') {
      return const SizedBox.shrink();
    }

    final passed = report.result == CrabLotInspectionResult.good;
    final resultColor =
        passed ? LotDetailTokens.success : LotDetailTokens.danger;

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: LotDetailTokens.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: LotDetailTokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.fact_check_outlined, color: LotDetailTokens.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Kết quả kiểm tra thực tế',
                  style: TextStyle(
                    color: LotDetailTokens.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: resultColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  passed ? 'Đạt' : 'Không đạt',
                  style: TextStyle(
                    color: resultColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _inspectionMetric('Số cua thực nhận', report.actualQuantity),
              const SizedBox(width: 8),
              _inspectionMetric(
                  'Số cua chết thực tế', report.actualDeadOnArrival),
              const SizedBox(width: 8),
              _inspectionMetric(
                  'Số cua sống thực tế', report.actualLiveQuantity),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: canReview ? _openStaffReview : null,
              icon: const Icon(Icons.fact_check_outlined, size: 18),
              label: const Text('Duyệt báo cáo kiểm tra'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 46),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _inspectionMetric(String label, int value) => Expanded(
        child: Container(
          constraints: const BoxConstraints(minHeight: 68),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: LotDetailTokens.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: LotDetailTokens.textSecondary,
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '$value con',
                style: TextStyle(
                  color: LotDetailTokens.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      );

  CrabLotInspectionAssignment? _staffAssignment(
    CrabLotInspectionState state,
  ) {
    final assignment =
        state.details?.assignment ?? state.confirmedStaffAssignment?.assignment;

    return assignment?.inspectionMode == 'StaffInspection' ? assignment : null;
  }

  Widget _staffAssignmentSummary(CrabLotInspectionState state) {
    final assignment = _staffAssignment(state);

    if (assignment == null) {
      return const SizedBox.shrink();
    }

    final report = state.details?.latestReport;

    final status = switch (report?.status) {
      'Submitted' => 'Nhân viên đã gửi báo cáo, đang chờ duyệt.',
      'Accepted' => 'Báo cáo kiểm tra đã được chấp nhận.',
      'ChangesRequested' => assignment.status == 'Completed'
          ? 'Báo cáo đã bị từ chối. Quản lý cần kiểm tra trực tiếp.'
          : 'Báo cáo cần được chỉnh sửa.',
      _ => 'Đang chờ nhân viên thực hiện kiểm tra.',
    };

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: LotDetailTokens.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: LotDetailTokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.assignment_ind_outlined,
                  color: LotDetailTokens.primary,
                  size: 19,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Đã phân công kiểm tra',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        color: LotDetailTokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(status, style: const TextStyle(fontSize: 12)),
                    const SizedBox(height: 5),
                    Text(
                      _personName(
                        assignment.inspectorUserId,
                        fallback: 'Nhân viên kiểm tra',
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        color: LotDetailTokens.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (assignment.notes?.trim().isNotEmpty == true) ...[
            const SizedBox(height: 10),
            Text(
              'Ghi chú: ${assignment.notes}',
              style: const TextStyle(fontSize: 12),
            ),
          ],
          if (state.error != null) ...[
            const SizedBox(height: 8),
            Text(
              'Chưa tải được thông tin kiểm tra mới nhất.',
              style: TextStyle(
                fontSize: 12,
                color: LotDetailTokens.danger,
              ),
            ),
          ],
        ],
      ),
    );
  }

  static const _uninspectedMessage = 'Lô cua chưa được kiểm tra.';

  String _statusMessage(
    CrabLotInspectionState state,
    bool eligible,
  ) {
    if (_synchronizing) {
      return 'Đang đồng bộ dữ liệu lô cua...';
    }

    if (state.isSubmitting || _executing) {
      return 'Đang gửi kết quả kiểm tra...';
    }

    if (_hasAcceptedInspection(state)) {
      return '';
    }

    switch (state.status) {
      case CrabLotInspectionLoadStatus.notLoaded:
      case CrabLotInspectionLoadStatus.loading:
        return 'Đang tải thông tin kiểm tra...';

      case CrabLotInspectionLoadStatus.unavailable:
        return 'Chưa tải được thông tin kiểm tra.';

      case CrabLotInspectionLoadStatus.uncertain:
        return 'Chưa xác minh được kết quả gửi kiểm tra.';

      case CrabLotInspectionLoadStatus.accepted:
        return '';

      case CrabLotInspectionLoadStatus.submitting:
        return 'Đang gửi kết quả kiểm tra...';

      case CrabLotInspectionLoadStatus.loaded:
        if (state.details?.hasAssignment == true ||
            state.details?.hasReports == true) {
          return '';
        }

        return eligible || _dialogOpen
            ? _uninspectedMessage
            : 'Lô không đủ điều kiện kiểm tra trực tiếp.';
    }
  }

  String _reportTimestamp(DateTime? value) {
    if (value == null) return '—';

    final local = value.toLocal();

    String two(int number) => number.toString().padLeft(2, '0');

    return '${two(local.day)}/${two(local.month)}/${local.year} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  String _inspectionModeLabel(String? mode) => switch (mode) {
        'SelfInspection' => 'Quản lý kiểm tra trực tiếp',
        'StaffInspection' => 'Nhân viên kiểm tra',
        null || '' => '—',
        _ => 'Hình thức khác',
      };

  String _reportStatusLabel(
    String status,
    String? assignmentStatus,
  ) =>
      switch (status) {
        'Submitted' => 'Đã gửi',
        'Accepted' => 'Đã phê duyệt',
        'ChangesRequested' => assignmentStatus == 'Completed'
            ? 'Đã từ chối'
            : 'Yêu cầu kiểm tra lại',
        'Rejected' => 'Không được chấp nhận',
        _ => 'Đang xử lý',
      };

  Widget _reportHeading(String label) {
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 16,
            decoration: BoxDecoration(
              color: LotDetailTokens.success,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              color: LotDetailTokens.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _reportValue(String label, String? value) {
    final display = value?.trim();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: LotDetailTokens.textSecondary,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 3),
          SelectableText(
            display == null || display.isEmpty ? '—' : display,
            style: TextStyle(
              color: LotDetailTokens.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _reportQuantities({
    required int declaredQuantity,
    required int actualQuantity,
    required int actualDoa,
    required int actualLiveQuantity,
  }) {
    Widget cell(String text, {bool numeric = false, bool emphasized = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Text(
            text,
            textAlign: numeric ? TextAlign.end : TextAlign.start,
            style: TextStyle(
              color: LotDetailTokens.textPrimary,
              fontSize: 13,
              fontWeight: emphasized ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        );

    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: LotDetailTokens.border),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Table(
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            columnWidths: const {0: FlexColumnWidth(1.25)},
            border: TableBorder(
              horizontalInside: BorderSide(color: LotDetailTokens.border),
            ),
            children: [
              TableRow(
                decoration: BoxDecoration(
                  color: LotDetailTokens.activeTab,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(10)),
                ),
                children: [
                  cell('Chỉ số', emphasized: true),
                  cell('Khi khai báo', numeric: true, emphasized: true),
                  cell('Sau kiểm tra', numeric: true, emphasized: true),
                ],
              ),
              for (final (label, declared, actual) in [
                ('Tổng số cua', declaredQuantity, actualQuantity),
                ('Cua chết', null, actualDoa),
                ('Cua sống', null, actualLiveQuantity),
              ])
                TableRow(children: [
                  cell(label),
                  cell(declared == null ? '' : '$declared con', numeric: true),
                  cell('$actual con', numeric: true, emphasized: true),
                ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _reportEvidence(
    FarmingBatchRecord lot,
    List<String> evidenceUrls,
  ) {
    if (evidenceUrls.isEmpty) {
      return Text(
        'Không có ảnh minh chứng.',
        style: TextStyle(
          color: LotDetailTokens.textSecondary,
          fontSize: 12,
        ),
      );
    }

    final items = <Widget>[];

    for (var i = 0; i < evidenceUrls.length; i++) {
      final url = evidenceUrls[i];

      // The report stores the exact registered evidence URL.
      // Resolve its current index without using crab fallbacks.
      final lotImageIndex = lot.imageUrls.indexOf(url);

      items.add(
        SizedBox(
          width: 112,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  height: 80,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: Theme.of(context).dividerColor,
                    ),
                  ),
                  child: lotImageIndex < 0
                      ? const Center(
                          child: Icon(
                            Icons.image_not_supported_outlined,
                          ),
                        )
                      : CrabAuthImage(
                          key: ValueKey(
                            '${lot.id}:$lotImageIndex:$url',
                          ),
                          crabId: '',
                          index: lotImageIndex,
                          token: _service.token,
                          proxyUrl: CrabAuthImage.lotProxyUrl(
                            lot.id,
                            lotImageIndex,
                          ),
                          fit: BoxFit.cover,
                          error: const Center(
                            child: Icon(
                              Icons.broken_image_outlined,
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Minh chứng ${i + 1}',
                style: TextStyle(
                  color: LotDetailTokens.textSecondary,
                  fontSize: 11,
                ),
              ),
              if (lotImageIndex < 0)
                const Text(
                  'Ảnh chưa khả dụng',
                  style: TextStyle(fontSize: 10),
                ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${evidenceUrls.length} ảnh đã ghi nhận',
          style: TextStyle(
            color: LotDetailTokens.textSecondary,
            fontSize: 11,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 10,
          children: items,
        ),
      ],
    );
  }

  Widget _inspectionMetrics(List<(String, int?, Color)> metrics) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 10.0;
        final columns = constraints.maxWidth >= 560
            ? metrics.length
            : constraints.maxWidth >= 300
                ? 2
                : 1;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final (label, quantity, color) in metrics)
              Container(
                width: width,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.05),
                  border: Border.all(color: color.withValues(alpha: 0.22)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: const TextStyle(fontSize: 14)),
                    const SizedBox(height: 4),
                    Text(
                      quantity == null ? '—' : '$quantity con',
                      semanticsLabel: quantity == null ? 'Chưa ghi nhận' : null,
                      style: TextStyle(
                        color: color,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _acceptedReport(
    FarmingBatchRecord lot,
    CrabLotInspectionState state,
  ) {
    final confirmed = state.confirmedResponse;
    final assignment = state.details?.assignment;

    // Prefer a reconciled report matching the confirmed POST.
    // Without a local POST, use the latest Accepted report.
    final latest = state.details?.latestReport;

    CrabLotInspectionReport? report;

    if (latest != null &&
        latest.isAccepted &&
        (confirmed == null || latest.id == confirmed.id)) {
      report = latest;
    }

    if (report == null && confirmed != null) {
      for (final item
          in state.details?.reports ?? const <CrabLotInspectionReport>[]) {
        if (item.id == confirmed.id && item.isAccepted) {
          report = item;
          break;
        }
      }
    }

    if (report == null && (confirmed == null || !confirmed.isAccepted)) {
      return const SizedBox.shrink();
    }

    // Choose one canonical report source for all snapshot fields.
    // Do not combine optional fields from different revisions.
    final result = report != null ? report.result : confirmed!.result;

    final declaredQuantity =
        report != null ? report.declaredQuantity : confirmed!.declaredQuantity;

    final actualQuantity =
        report != null ? report.actualQuantity : confirmed!.actualQuantity;

    final actualDoa = report != null
        ? report.actualDeadOnArrival
        : confirmed!.actualDeadOnArrival;

    final actualLive = report != null
        ? report.actualLiveQuantity
        : confirmed!.actualLiveQuantity;

    final conditionNotes =
        report != null ? report.conditionNotes : confirmed!.conditionNotes;

    final inspector =
        report != null ? report.inspectorUserId : confirmed!.inspectorUserId;

    final reviewer =
        report != null ? report.reviewedByUserId : confirmed!.reviewedByUserId;

    final assignmentMatchesReport =
        report != null && assignment?.id == report.inspectionAssignmentId;

    final mode = report != null
        ? (assignmentMatchesReport ? assignment?.inspectionMode : null)
        : confirmed!.inspectionMode;

    final manager = report != null
        ? (assignmentMatchesReport ? assignment?.responsibleManagerId : null)
        : confirmed!.responsibleManagerId;

    final inspectedAt =
        report != null ? report.inspectedAt : confirmed!.inspectedAt;

    final submittedAt =
        report != null ? report.submittedAt : confirmed!.submittedAt;

    final reviewedAt =
        report != null ? report.reviewedAt : confirmed!.reviewedAt;

    final evidenceUrls =
        report != null ? report.evidenceUrls : confirmed!.evidenceUrls;

    final reportStatus =
        report != null ? report.status : confirmed!.reportStatus;

    final directInspection = mode == 'SelfInspection';
    final good = result == CrabLotInspectionResult.good;
    final resultColor = good ? DashboardColors.healthy : DashboardColors.risk;
    final acceptedQuantity = (report != null
            ? report.acceptedQuantity
            : confirmed!.acceptedQuantity) ??
        (good ? actualLive : 0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Chip(
              avatar: Icon(
                good ? Icons.check_circle_outline : Icons.error_outline,
                color: resultColor,
                size: 18,
              ),
              backgroundColor: resultColor.withValues(alpha: 0.10),
              label: Text(
                good ? 'Đạt' : 'Không đạt',
                style: TextStyle(
                    color: resultColor,
                    fontSize: 16,
                    fontWeight: FontWeight.w700),
              ),
            ),
            Text(
              directInspection
                  ? 'Đã lưu kết quả'
                  : _reportStatusLabel(reportStatus, assignment?.status),
              style: TextStyle(color: LotDetailTokens.textSecondary),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (actualLive > acceptedQuantity)
          Text(
            'Cua sống không tiếp nhận: ${actualLive - acceptedQuantity} con',
            style: const TextStyle(color: LotDetailTokens.textSecondary),
          ),
        _reportHeading('Phân loại chất lượng'),
        _inspectionMetrics([
          ('Khỏe', report?.healthyQuantity, LotDetailTokens.primary),
          ('Yếu', report?.weakQuantity, const Color(0xFF8A5B08)),
          ('Bị thương', report?.injuredQuantity, const Color(0xFF9E441E)),
          ('Chết', actualDoa, DashboardColors.risk),
        ]),
        if (conditionNotes?.trim().isNotEmpty == true) ...[
          _reportHeading('Ghi chú kiểm tra'),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: LotDetailTokens.activeTab,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(conditionNotes!),
          ),
        ],
        const SizedBox(height: 12),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 12),
          title: const Text('So sánh số lượng khai báo và kiểm tra'),
          children: [
            _reportQuantities(
              declaredQuantity: declaredQuantity,
              actualQuantity: actualQuantity,
              actualDoa: actualDoa,
              actualLiveQuantity: actualLive,
            ),
          ],
        ),
        if (evidenceUrls.isNotEmpty) ...[
          _reportHeading('Ảnh minh chứng'),
          _reportEvidence(lot, evidenceUrls),
        ],
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 8),
          title: Text(
            directInspection
                ? 'Thông tin kiểm tra'
                : 'Thông tin kiểm tra và phê duyệt',
          ),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      const gap = 16.0;
                      final columns = constraints.maxWidth >= 360 ? 2 : 1;
                      final width =
                          (constraints.maxWidth - (columns - 1) * gap) /
                              columns;
                      return Wrap(
                        spacing: gap,
                        runSpacing: 8,
                        children: [
                          for (final (label, value) in [
                            if (directInspection) ...[
                              (
                                'Quản lý kiểm tra',
                                _personName(inspector,
                                    fallback: 'Quản lý kiểm tra')
                              ),
                              (
                                'Thời điểm kiểm tra',
                                _reportTimestamp(inspectedAt)
                              ),
                            ] else ...[
                              (
                                'Hình thức kiểm tra',
                                _inspectionModeLabel(mode)
                              ),
                              (
                                'Người kiểm tra',
                                _personName(inspector,
                                    fallback: 'Nhân viên kiểm tra')
                              ),
                              (
                                'Người phê duyệt',
                                _personName(reviewer,
                                    fallback: 'Người phê duyệt')
                              ),
                              (
                                'Thời điểm kiểm tra',
                                _reportTimestamp(inspectedAt)
                              ),
                              (
                                'Thời điểm gửi báo cáo',
                                _reportTimestamp(submittedAt)
                              ),
                              (
                                'Thời điểm phê duyệt',
                                _reportTimestamp(reviewedAt)
                              ),
                              if (manager != null &&
                                  manager != inspector &&
                                  manager != reviewer)
                                (
                                  'Quản lý phụ trách',
                                  _personName(manager,
                                      fallback: 'Quản lý phụ trách')
                                ),
                            ],
                          ])
                            SizedBox(
                                width: width,
                                child: _reportValue(label, value)),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
            if (report?.reviewNotes?.trim().isNotEmpty == true)
              _reportValue('Ghi chú phê duyệt', report?.reviewNotes),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final lot = _service.findById(widget.lotId);
    final content = _buildContent(context);
    if (lot != null &&
        lot.workflowStatus == CrabLotWorkflowStatus.pending &&
        !lot.plannedAreaQuantities.values.any((quantity) => quantity > 0)) {
      return content;
    }
    if (widget.compactTable &&
        lot != null &&
        _service.canManageLot(lot) &&
        lot.plannedAreaQuantities.isNotEmpty) {
      final pending = lot.workflowStatus == CrabLotWorkflowStatus.pending;
      return CrabLotAreaInspectionPanel(
        key: ValueKey('${_service.inspectionScopeGeneration}:${lot.id}:table'),
        service: _service,
        lot: lot,
        enabled: widget.enabled && pending,
        compactTable: true,
        emptyFallback: content,
        onReportsChanged: widget.onReportsChanged,
      );
    }
    if (lot == null ||
        !_service.canManageLot(lot) ||
        lot.workflowStatus == CrabLotWorkflowStatus.pending ||
        lot.plannedAreaQuantities.isEmpty) {
      return content;
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      content,
      CrabLotAreaInspectionPanel(
        key:
            ValueKey('${_service.inspectionScopeGeneration}:${lot.id}:history'),
        service: _service,
        lot: lot,
        enabled: false,
        hideWhenEmpty: true,
      ),
    ]);
  }

  Widget _buildContent(BuildContext context) {
    final lot = _service.findById(widget.lotId);

    if (lot == null || !_service.canManageLot(lot)) {
      return const SizedBox.shrink();
    }

    final state = _service.inspectionStateFor(lot.id);

    final busy = state.isLoading ||
        state.isSubmitting ||
        _dialogOpen ||
        _executing ||
        _synchronizing;

    final eligible =
        widget.enabled && !busy && _service.canDirectInspectLot(lot);

    final accepted = _hasAcceptedInspection(state);

    final pending = lot.workflowStatus == CrabLotWorkflowStatus.pending;

    final staffAssignment = _staffAssignment(state);
    final statusMessage = _statusMessage(state, eligible);
    final uninspected = statusMessage == _uninspectedMessage;
    final statusColor =
        uninspected ? DashboardColors.risk : LotDetailTokens.textSecondary;

    final canReview = widget.enabled &&
        !_dialogOpen &&
        !_executing &&
        !_synchronizing &&
        _service.canReviewStaffInspection(lot);

    final showInspectionAction = pending && !accepted;
    final inspectionAction = FilledButton.icon(
      onPressed: eligible ? _openInspection : null,
      style: FilledButton.styleFrom(
        backgroundColor: LotDetailTokens.primary,
        foregroundColor: Colors.white,
      ),
      icon: const Icon(Icons.fact_check_outlined, size: 18),
      label: const Text('Kiểm tra chất lượng lô cua'),
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: LotDetailTokens.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: LotDetailTokens.border),
        boxShadow: [
          BoxShadow(
            color: LotDetailTokens.primary.withValues(alpha: 0.05),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy && !_dialogOpen) const LinearProgressIndicator(),
          if (statusMessage.isNotEmpty) ...[
            if (busy && !_dialogOpen) const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final inlineAction = uninspected && showInspectionAction;
                final message = Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      uninspected
                          ? Icons.error_outline_rounded
                          : Icons.info_outline_rounded,
                      size: 20,
                      color:
                          uninspected ? statusColor : LotDetailTokens.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        statusMessage,
                        style: TextStyle(
                          color: statusColor,
                          fontSize: 14,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                );

                if (inlineAction && constraints.maxWidth >= 580) {
                  return Row(
                    children: [
                      Expanded(child: message),
                      const SizedBox(width: 16),
                      inspectionAction,
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    message,
                    if (inlineAction) ...[
                      const SizedBox(height: 12),
                      inspectionAction,
                    ],
                  ],
                );
              },
            ),
          ],
          if (staffAssignment != null) _staffAssignmentSummary(state),
          _staffReviewAction(state, canReview),
          if (accepted)
            Material(
              type: MaterialType.transparency,
              child: _acceptedReport(lot, state),
            ),
          if (accepted &&
              (state.error != null || _synchronizationRequired)) ...[
            const SizedBox(height: 6),
            const Text(
              'Kết quả đã được ghi nhận nhưng '
              'dữ liệu hiển thị cần được đồng bộ.',
              style: TextStyle(fontSize: 12),
            ),
          ],
          if (showInspectionAction && !uninspected) ...[
            const SizedBox(height: 12),
            inspectionAction,
          ],
        ],
      ),
    );
  }
}
