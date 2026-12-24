import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';
import '../../../authentication/data/datasources/auth_local_data_source.dart';
import '../../../authentication/domain/entities/user.dart';
import '../../../water_quality/data/repositories/scoped_history_service.dart';
import '../../data/crab_lot_stocking_repository.dart';
import '../../domain/models/crab_lot_stocking_models.dart';
import '../../domain/models/crab_lot_registration_models.dart';
import '../../domain/models/crab_lot_stocking_summary_models.dart';
import '../../domain/validators/crab_lot_stocking_validator.dart';

enum StockingStartOutcome { rejected, confirmed, uncertain }

/// Online-only, session-scoped Staff stocking reads.
class CrabLotStockingProvider extends ChangeNotifier {
  CrabLotStockingProvider({
    required CrabLotStockingRepository repository,
    required AuthLocalDataSource auth,
    required ScopedHistoryService session,
  }) : _repository = repository,
       _auth = auth,
       _session = session {
    _authChanges = _session.invalidations.listen(
      (_) => _invalidateSession(),
      onError: (Object _) => _invalidateSession(),
    );
  }

  factory CrabLotStockingProvider.fromServices() => CrabLotStockingProvider(
    repository: CrabLotStockingRepository(sl<ApiClient>()),
    auth: sl<AuthLocalDataSource>(),
    session: sl<ScopedHistoryService>(),
  );

  final CrabLotStockingRepository _repository;
  final AuthLocalDataSource _auth;
  final ScopedHistoryService _session;
  StreamSubscription<int>? _authChanges;
  bool _disposed = false;
  int _generation = 0;
  int _listVersion = 0;
  int _detailVersion = 0;
  int? _boundRevision;
  String? _staffUserId;
  List<CrabLotStockingTask> _tasks = const [];
  CrabLotStockingDetails? _details;
  bool _loadingTasks = false;
  bool _loadingDetails = false;
  String? _taskError;
  String? _detailError;
  final Set<String> _startLocks = {};
  final Set<String> _unresolvedStarts = {};
  final Set<String> _confirmedStarts = {};
  String _startKey(CrabLotStockingTask task) =>
      '${task.assignedStaffUserId.toLowerCase()}:${task.assignmentId.toLowerCase()}';
  bool starting(CrabLotStockingTask task) =>
      _startLocks.contains(_startKey(task));
  bool startUncertain(CrabLotStockingTask task) =>
      _unresolvedStarts.contains(_startKey(task));
  bool startConfirmed(CrabLotStockingTask task) =>
      _confirmedStarts.contains(_startKey(task));

  final Set<String> _registrationLocks = {};
  final Set<String> _uncertainRegistrations = {};
  final Map<String, String> _registrationErrors = {};
  String? registrationError(CrabLotStockingTask task) => _registrationErrors[_startKey(task)];
  final Map<String, RegistrationResult> _registrationFloors = {};
  bool registering(CrabLotStockingTask task) =>
      _registrationLocks.contains(_startKey(task));
  bool registrationUncertain(CrabLotStockingTask task) =>
      _uncertainRegistrations.contains(_startKey(task));
  bool _aboveRegistrationFloor(
    CrabLotStockingTask task,
    CrabLotStockingDetails d,
  ) {
    final floor = _registrationFloors[_startKey(task)];
    return floor == null ||
        (d.lotConcurrencyVersion >= floor.lotConcurrencyVersion &&
            d.assignment.concurrencyVersion >=
                floor.assignmentConcurrencyVersion &&
            d.registeredQuantity >= floor.registeredQuantity);
  }

  bool canRegister(CrabLotStockingTask task) {
    final d = details;
    return canOpenTask(task) &&
        !_loadingDetails &&
        !starting(task) &&
        _registrationLocks.isEmpty &&
        _summaryLocks.isEmpty &&
        !registrationUncertain(task) &&
        d != null &&
        _matchesTask(d, _currentTask(task)!) &&
        _aboveRegistrationFloor(task, d) &&
        d.assignment.isInProgress &&
        d.lotStatus == 'Allocating' &&
        d.closedAt == null &&
        d.assignment.startedAt != null &&
        d.stockedAt != null && !d.assignment.startedAt!.isBefore(d.stockedAt!) &&
        d.remainingQuantity > 0;
  }

  Future<List<RegistrationBoxCandidate>> registrationBoxes(
    CrabLotStockingTask task,
    CrabLotStockingDetails reviewed,
    int generation,
  ) async {
    if (!isScopeCurrent(generation) ||
        !canRegister(task) ||
        !identical(details, reviewed)) {
      throw StateError('Registration snapshot changed.');
    }
    final revision = _session.revision;
    final identity = await _readBoundIdentity(generation, revision);
    final boxes = await _repository.fetchRegistrationBoxes(
      identity: identity,
      staffUserId: identity.userId,
      currentDetails: reviewed,
    );
    final verified = await _readBoundIdentity(generation, revision);
    if (!identity.matches(verified) ||
        !isScopeCurrent(generation) ||
        !canRegister(task) ||
        !identical(details, reviewed)) {
      throw StateError('Registration snapshot changed.');
    }
    return boxes;
  }

  Future<List<String>> uploadRegistrationPhotos(List<XFile> files, int generation) async {
    final revision = _session.revision;
    final identity = await _readBoundIdentity(generation, revision);
    final urls = await _repository.uploadRegistrationPhotos(identity, files);
    final verified = await _readBoundIdentity(generation, revision);
    if (!identity.matches(verified)) throw StateError('Stocking session changed.');
    return urls;
  }

  Future<RegistrationResult?> register(
    CrabLotStockingTask task,
    CrabLotStockingDetails reviewed,
    RegistrationRequest request,
    int generation,
  ) async {
    if (!isScopeCurrent(generation) ||
        !canRegister(task) ||
        !identical(details, reviewed))
      return null;
    final key = _startKey(task);
    if (!_registrationLocks.add(key)) return null;
    _registrationErrors.remove(key);
    final revision = _session.revision;
    final version = ++_detailVersion;
    final listVersion = _listVersion;
    bool current() =>
        isScopeCurrent(generation) &&
        _session.revision == revision &&
        _detailVersion == version &&
        _listVersion == listVersion &&
        canOpenTask(task);
    RegistrationResult? result;
    var invoked = false;
    try {
      _emit();
      final identity = await _readBoundIdentity(generation, revision);
      if (!current()) return null;
      final fresh = await _repository.fetchDetails(
        identity: identity,
        staffUserId: identity.userId,
        lotId: task.crabLotId,
        assignmentId: task.assignmentId,
      );
      if (!current()) return null;
      if (!_matchesTask(fresh, _currentTask(task)!) ||
          !_aboveRegistrationFloor(task, fresh) ||
          fresh.stockedAt != reviewed.stockedAt)
        return null;
      if (request.items.length > fresh.remainingQuantity) {
        _registrationErrors[key] =
            'Khu chỉ còn ${fresh.remainingQuantity} con có thể đăng ký. Hãy giảm số cua trong form.';
        return null;
      }
      final updatedRequest = RegistrationRequest(
        expectedLotVersion: fresh.lotConcurrencyVersion,
        expectedAssignmentVersion: fresh.assignment.concurrencyVersion,
        mode: request.mode,
        farmingRowId: request.farmingRowId,
        items: request.items,
      );
      updatedRequest.validate(fresh);
      if (request.mode == RegistrationAllocationMode.manual) {
        final boxes = await _repository.fetchRegistrationBoxes(
          identity: identity,
          staffUserId: identity.userId,
          currentDetails: fresh,
          farmingRowId: request.farmingRowId,
        );
        final ids = boxes.map((b) => b.id.toLowerCase()).toSet();
        if (request.items.any((i) => !ids.contains(i.boxId!.toLowerCase()))) {
          _registrationErrors[key] = 'Một hoặc nhiều hộp đã được sử dụng. Hãy chọn hộp khác.';
          return null;
        }
      }
      final verified = await _readBoundIdentity(generation, revision);
      if (!current() || !identity.matches(verified)) return null;
      _uncertainRegistrations.add(key);
      invoked = true;
      result = await _repository.registerCrabs(
        identity: identity,
        staffUserId: identity.userId,
        currentDetails: fresh,
        request: updatedRequest,
      );
      _registrationFloors[key] = result;
      _uncertainRegistrations.remove(key);
      if (current()) _applyRegistrationResult(task, fresh, result);
      return current() ? result : null;
    } on RegistrationRejectedException catch (e) {
      if (isScopeCurrent(generation)) {
        _uncertainRegistrations.remove(key);
        _registrationErrors[key] = e.message;
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      if (isScopeCurrent(generation)) {
        if (result == null) {
          _details = null;
          _detailError = invoked && _uncertainRegistrations.contains(key)
              ? 'Chưa xác định kết quả đăng ký. Không gửi lại.'
              : null;
        } else {
          _detailError = null;
        }
      }
      _registrationLocks.remove(key);
      if (isScopeCurrent(generation) && result == null) {
        await loadTasks();
        if (isScopeCurrent(generation)) await loadDetails(task);
      }
      _emit();
    }
  }

  void _applyRegistrationResult(
    CrabLotStockingTask task,
    CrabLotStockingDetails snapshot,
    RegistrationResult result,
  ) {
    final oldAssignment = snapshot.assignment;
    final status = CrabLotStockingAssignmentStatus.fromWire(
      result.assignmentStatus,
    );
    final assignment = CrabLotStockingAssignment(
      id: oldAssignment.id,
      crabLotId: oldAssignment.crabLotId,
      inspectionReportId: oldAssignment.inspectionReportId,
      farmingAreaId: oldAssignment.farmingAreaId,
      assignedByUserId: oldAssignment.assignedByUserId,
      assignedStaffUserId: oldAssignment.assignedStaffUserId,
      activeStaffUserIds: oldAssignment.activeStaffUserIds,
      targetQuantity: result.targetQuantity,
      status: status,
      assignedAt: oldAssignment.assignedAt,
      startedAt: oldAssignment.startedAt,
      notes: oldAssignment.notes,
      concurrencyVersion: result.assignmentConcurrencyVersion,
      createdAt: oldAssignment.createdAt,
      updatedAt: oldAssignment.updatedAt,
    );
    _details = CrabLotStockingDetails(
      crabLotId: result.crabLotId,
      lotCode: snapshot.lotCode,
      lotStatus: result.lotStatus,
      stockedAt: result.stockedAt,
      closedAt: snapshot.closedAt,
      lotConcurrencyVersion: result.lotConcurrencyVersion,
      registeredQuantity: result.registeredQuantity,
      remainingQuantity: result.remainingQuantity,
      assignment: assignment,
      isResponsibleManager: snapshot.isResponsibleManager,
      isAssignedStaff: snapshot.isAssignedStaff,
    );

    _tasks = List.unmodifiable(
      _tasks.map((currentTask) {
        if (!_sameId(currentTask.assignmentId, task.assignmentId)) {
          return currentTask;
        }
        return CrabLotStockingTask(
          assignmentId: currentTask.assignmentId,
          crabLotId: currentTask.crabLotId,
          lotCode: currentTask.lotCode,
          lotStatus: result.lotStatus,
          inspectionReportId: currentTask.inspectionReportId,
          farmingAreaId: currentTask.farmingAreaId,
          responsibleManagerId: currentTask.responsibleManagerId,
          assignedStaffUserId: currentTask.assignedStaffUserId,
          activeStaffUserIds: currentTask.activeStaffUserIds,
          targetQuantity: result.targetQuantity,
          registeredQuantity: result.registeredQuantity,
          remainingQuantity: result.remainingQuantity,
          assignmentStatus: status,
          assignedAt: currentTask.assignedAt,
          startedAt: currentTask.startedAt,
          stockedAt: result.stockedAt,
          closedAt: currentTask.closedAt,
          lotConcurrencyVersion: result.lotConcurrencyVersion,
          assignmentConcurrencyVersion: result.assignmentConcurrencyVersion,
          updatedAt: currentTask.updatedAt,
          isResponsibleManager: currentTask.isResponsibleManager,
          isAssignedStaff: currentTask.isAssignedStaff,
        );
      }),
    );
  }

  // WF-01 STEP 08: summary operations share the existing session scope.
  final Set<String> _summaryLocks = {};
  final Set<String> _uncertainSummaries = {};
  final Map<String, CrabLotStockingSummaryDto> _summaryFloors = {};

  bool summaryBusy(CrabLotStockingTask task) => _summaryLocks.contains(_startKey(task));
  bool summaryUncertain(CrabLotStockingTask task) => _uncertainSummaries.contains(_startKey(task));

  bool canOpenSummary(CrabLotStockingTask task) =>
      _staffUserId != null && _sameId(task.assignedStaffUserId, _staffUserId!) && canOpenTask(task) && !_loadingDetails && !_loadingTasks &&
      _startLocks.isEmpty && _registrationLocks.isEmpty &&
      !registrationUncertain(task) && details != null &&
      _matchesTask(details!, _currentTask(task)!) &&
      _aboveRegistrationFloor(task, details!) &&
      !details!.assignment.isAssigned;

  Future<bool> reportShortfall(CrabLotStockingTask task, int missing, String reason) async {
    final current = details;
    if (current == null || !canRegister(task) ||
        missing <= 0 || missing > current.remainingQuantity) return false;
    final generation = scopeGeneration;
    final revision = _session.revision;
    final key = _startKey(task);
    if (!_summaryLocks.add(key)) return false;
    _emit();
    try {
      final identity = await _readBoundIdentity(generation, revision);
      if (!isScopeCurrent(generation) || _session.revision != revision ||
          !identical(current, details)) return false;
      await _repository.reportShortfall(identity, current, missing, reason);
      return isScopeCurrent(generation);
    } catch (_) {
      return false;
    } finally {
      _summaryLocks.remove(key);
      _emit();
    }
  }

  bool canCompleteArea(CrabLotStockingTask task) {
    final current = details;
    final listed = _currentTask(task);
    return current != null && listed != null && canOpenTask(task) &&
        current.isAssignedStaff && !current.isResponsibleManager &&
        !_loadingDetails && !_loadingTasks && _summaryLocks.isEmpty &&
        _startLocks.isEmpty && _registrationLocks.isEmpty &&
        !registrationUncertain(task) && _matchesTask(current, listed) &&
        _aboveRegistrationFloor(task, current) &&
        current.assignment.isInProgress && current.remainingQuantity == 0;
  }

  Future<bool> completeArea(CrabLotStockingTask task) async {
    if (!canCompleteArea(task)) return false;
    final currentDetails = details!;
    final key = _startKey(task);
    final generation = scopeGeneration;
    final revision = _session.revision;
    _summaryLocks.add(key);
    _emit();
    try {
      final identity = await _readBoundIdentity(generation, revision);
      if (!isScopeCurrent(generation) || _session.revision != revision ||
          !identical(details, currentDetails)) return false;
      await _repository.completeArea(identity, currentDetails);
      return isScopeCurrent(generation);
    } catch (_) {
      return false;
    } finally {
      _summaryLocks.remove(key);
      if (isScopeCurrent(generation)) {
        await loadTasks();
        if (isScopeCurrent(generation)) await loadDetails(task);
      }
      _emit();
    }
  }

  final Map<String, StockingSubmissionResult> _submissionFloors = {};

  bool canSubmitSummary(CrabLotStockingTask task, CrabLotStockingSummaryReviewDto r) {
    if (!canOpenSummary(task) || summaryUncertain(task) || _summaryLocks.isNotEmpty ||
        !_sameId(r.assignedStaffUserId, task.assignedStaffUserId) ||
        !_sameId(r.crabLotId, task.crabLotId) ||
        !_sameId(r.stockingAssignmentId, task.assignmentId) ||
        !_sameId(r.farmingAreaId, task.farmingAreaId) ||
        !_sameId(r.responsibleManagerId, task.responsibleManagerId) ||
        details!.lotConcurrencyVersion != r.lotConcurrencyVersion ||
        details!.assignment.concurrencyVersion != r.assignmentConcurrencyVersion) return false;
    try {
      SubmitStockingSummaryRequest.fromReview(r);
      _verifySummaryFloor(task, r);
      return true;
    } catch (_) { return false; }
  }

  Future<StockingSubmissionResult?> submitStockingSummary(CrabLotStockingTask task,
      CrabLotStockingSummaryReviewDto reviewed, int generation) async {
    if (!isScopeCurrent(generation) || !canSubmitSummary(task, reviewed)) return null;
    final key = _startKey(task);
    final revision = _session.revision;
    final lv = _listVersion;
    final dv = ++_detailVersion;
    _summaryLocks.add(key);
    bool current() => isScopeCurrent(generation) && _session.revision == revision &&
        lv == _listVersion && dv == _detailVersion && canOpenSummary(task);
    try {
      _emit();
      final identity = await _readBoundIdentity(generation, revision);
      if (!current()) return null;
      final fresh = await _repository.fetchDetails(identity: identity, staffUserId: identity.userId,
          lotId: task.crabLotId, assignmentId: task.assignmentId);
      if (!current() || !_matchesTask(fresh, _currentTask(task)!) ||
          !_aboveRegistrationFloor(task, fresh) || fresh.lotStatus != 'Allocating' ||
          !fresh.assignment.isInProgress || fresh.closedAt != null ||
          fresh.lotConcurrencyVersion != reviewed.lotConcurrencyVersion ||
          fresh.assignment.concurrencyVersion != reviewed.assignmentConcurrencyVersion ||
          fresh.stockedAt != reviewed.stockedAt || fresh.remainingQuantity != 0 ||
          fresh.registeredQuantity != reviewed.registeredQuantity) return null;
      final after = await _readBoundIdentity(generation, revision);
      if (!current() || !identity.matches(after)) return null;
      final result = await _repository.submitSummary(identity: identity, staffUserId: identity.userId,
          currentDetails: fresh, reviewed: reviewed, isSessionCurrent: current,
          onDispatch: () { _uncertainSummaries.add(key); });
      final verified = await _readBoundIdentity(generation, revision);
      if (!current() || !identity.matches(verified)) return null;
      _submissionFloors[key] = result;
      _uncertainSummaries.remove(key);
      return result;
    } catch (_) { return null; }
    finally {
      _summaryLocks.remove(key);
      if (isScopeCurrent(generation)) {
        _details = null;
        await loadTasks();
        if (isScopeCurrent(generation)) await loadDetails(task);
      }
      _emit();
    }
  }

  void _verifySummaryFloor(CrabLotStockingTask task, CrabLotStockingSummaryReviewDto review) {
    final submitted = _submissionFloors[_startKey(task)];
    final canonical = review.currentSummaryMetadata ?? review.latestRejectedSummaryMetadata;
    if (submitted != null && (review.lotConcurrencyVersion < submitted.lotVersion ||
        review.assignmentConcurrencyVersion < submitted.assignmentVersion || canonical == null ||
        canonical.revision < submitted.revision ||
        (canonical.revision == submitted.revision &&
          (!_sameId(canonical.summaryId, submitted.summaryId) ||
           canonical.concurrencyVersion < submitted.summaryVersion || canonical.status == 'Draft')))) {
      throw StateError('Stale submission response.');
    }
    final floor = _summaryFloors[_startKey(task)];
    final m = review.currentSummaryMetadata ?? review.latestRejectedSummaryMetadata;
    if (floor != null && (m == null || m.revision < floor.revision ||
        (m.revision == floor.revision && (!_sameId(m.summaryId, floor.id) ||
          m.concurrencyVersion < floor.summaryConcurrencyVersion)))) {
      throw StateError('Stale summary response.');
    }
  }

  Future<CrabLotStockingSummaryReviewDto> readSummary(CrabLotStockingTask task, int generation) async {
    if (!isScopeCurrent(generation) || !canOpenSummary(task) || _summaryLocks.isNotEmpty) {
      throw StateError('Summary context unavailable.');
    }
    final d = details!;
    final revision = _session.revision;
    final lv = _listVersion;
    final dv = _detailVersion;
    bool current() => isScopeCurrent(generation) && _session.revision == revision &&
        lv == _listVersion && dv == _detailVersion && canOpenSummary(task) && identical(d, details);
    final identity = await _readBoundIdentity(generation, revision);
    if (!current()) throw StateError('Summary context changed.');
    final review = await _repository.fetchSummary(identity: identity, staffUserId: identity.userId, currentDetails: d);
    final after = await _readBoundIdentity(generation, revision);
    if (!current() || !identity.matches(after) ||
        review.lotConcurrencyVersion < d.lotConcurrencyVersion ||
        review.assignmentConcurrencyVersion < d.assignment.concurrencyVersion) {
      throw StateError('Summary context changed.');
    }
    _verifySummaryFloor(task, review);
    return review;
  }

  Future<CrabLotStockingSummaryHistoryDto> readSummaryHistory(CrabLotStockingTask task, int generation) async {
    if (!isScopeCurrent(generation) || !canOpenSummary(task) || _summaryLocks.isNotEmpty) {
      throw StateError('History context unavailable.');
    }
    final d = details!;
    final revision = _session.revision;
    final lv = _listVersion;
    final dv = _detailVersion;
    final identity = await _readBoundIdentity(generation, revision);
    bool current() => isScopeCurrent(generation) && _session.revision == revision &&
        lv == _listVersion && dv == _detailVersion && canOpenSummary(task) && identical(d, details);
    if (!current()) throw StateError('History context changed.');
    final result = await _repository.fetchSummaryHistory(identity: identity, staffUserId: identity.userId, currentDetails: d);
    final after = await _readBoundIdentity(generation, revision);
    if (!current() || !identity.matches(after) || result.lotConcurrencyVersion < d.lotConcurrencyVersion ||
        result.assignmentConcurrencyVersion < d.assignment.concurrencyVersion) {
      throw StateError('History context changed.');
    }
    final submitted = _submissionFloors[_startKey(task)];
    if (submitted != null && !result.revisions.any((m) => _sameId(m.summaryId, submitted.summaryId) && m.concurrencyVersion >= submitted.summaryVersion && m.status != 'Draft')) {
      throw StateError('Stale submission history.');
    }
    final floor = _summaryFloors[_startKey(task)];
    if (floor != null && !result.revisions.any((m) => _sameId(m.summaryId, floor.id) && m.concurrencyVersion >= floor.summaryConcurrencyVersion)) {
      throw StateError('Stale history response.');
    }
    return result;
  }

  Future<CrabLotStockingSummaryDto?> generateStockingSummary(CrabLotStockingTask task,
      CrabLotStockingSummaryReviewDto reviewed, GenerateCrabLotStockingSummaryRequest request, int generation) async {
    if (!isScopeCurrent(generation) || !canOpenSummary(task) || summaryUncertain(task) || _summaryLocks.isNotEmpty) return null;
    final key = _startKey(task);
    final revision = _session.revision;
    final lv = _listVersion;
    final dv = ++_detailVersion;
    _summaryLocks.add(key);
    bool current() => isScopeCurrent(generation) && _session.revision == revision &&
        lv == _listVersion && dv == _detailVersion && canOpenSummary(task);
    CrabLotStockingSummaryDto? result;
    try {
      _emit();
      _verifySummaryFloor(task, reviewed);
      final identity = await _readBoundIdentity(generation, revision);
      if (!current()) return null;
      final fresh = await _repository.fetchDetails(identity: identity, staffUserId: identity.userId,
          lotId: task.crabLotId, assignmentId: task.assignmentId);
      if (!current() || !_matchesTask(fresh, _currentTask(task)!) ||
          !_aboveRegistrationFloor(task, fresh) || fresh.lotConcurrencyVersion != reviewed.lotConcurrencyVersion ||
          fresh.assignment.concurrencyVersion != reviewed.assignmentConcurrencyVersion ||
          fresh.registeredQuantity != reviewed.registeredQuantity || fresh.remainingQuantity != reviewed.remainingQuantity ||
          fresh.stockedAt != reviewed.stockedAt) return null;
      final after = await _readBoundIdentity(generation, revision);
      if (!current() || !identity.matches(after)) return null;
      // Conservative lock: repository may fail during its internal preflight or after dispatch.
      // Never retry automatically or clear this lock solely from an ambiguous response.
      _uncertainSummaries.add(key);
      result = await _repository.generateSummary(identity: identity, staffUserId: identity.userId,
          currentDetails: fresh, reviewed: reviewed, request: request, isSessionCurrent: current);
      _summaryFloors[key] = result;
      _uncertainSummaries.remove(key);
      return current() ? result : null;
    } catch (_) {
      return null;
    } finally {
      _summaryLocks.remove(key);
      if (isScopeCurrent(generation)) {
        _details = null;
        await loadTasks();
        if (isScopeCurrent(generation)) await loadDetails(task);
      }
      _emit();
    }
  }

  bool canStart(CrabLotStockingTask task) {
    final snapshot = details;
    return canOpenTask(task) &&
        !_loadingDetails &&
        !starting(task) &&
        _registrationLocks.isEmpty &&
        _summaryLocks.isEmpty &&
        !startUncertain(task) &&
        !startConfirmed(task) &&
        snapshot != null &&
        _matchesTask(snapshot, _currentTask(task)!) &&
        CrabLotStockingValidator.canStart(snapshot);
  }

  Future<StockingStartOutcome> startStocking(
    CrabLotStockingTask task,
    CrabLotStockingDetails reviewed, {
    required int expectedScopeGeneration,
  }) async {
    if (!isScopeCurrent(expectedScopeGeneration) ||
        !canStart(task) ||
        !identical(details, reviewed)) {
      return StockingStartOutcome.rejected;
    }
    final key = _startKey(task);
    if (!_startLocks.add(key)) return StockingStartOutcome.rejected;
    final revision = _session.revision;
    final generation = _generation;
    final detailVersion = ++_detailVersion;
    final listVersion = _listVersion;
    bool current() =>
        isScopeCurrent(generation) &&
        _session.revision == revision &&
        _detailVersion == detailVersion &&
        _listVersion == listVersion &&
        canOpenTask(task);
    var invoked = false;
    var confirmed = false;
    try {
      _emit();
      if (!current()) return StockingStartOutcome.rejected;
      final identity = await _readBoundIdentity(generation, revision);
      if (!current()) return StockingStartOutcome.rejected;
      final fresh = await _repository.fetchDetails(
        identity: identity,
        staffUserId: identity.userId,
        lotId: task.crabLotId,
        assignmentId: task.assignmentId,
      );
      if (!current()) return StockingStartOutcome.rejected;
      final a = fresh.assignment;
      if (!_matchesTask(fresh, _currentTask(task)!) ||
          !CrabLotStockingValidator.canStart(fresh) ||
          fresh.lotConcurrencyVersion != reviewed.lotConcurrencyVersion ||
          a.concurrencyVersion != reviewed.assignment.concurrencyVersion ||
          !_sameId(a.id, reviewed.assignment.id) ||
          !_sameId(
            a.inspectionReportId,
            reviewed.assignment.inspectionReportId,
          ) ||
          a.targetQuantity != reviewed.assignment.targetQuantity) {
        _details = _matchesTask(fresh, _currentTask(task)!) ? fresh : null;
        return StockingStartOutcome.rejected;
      }
      final request = StartCrabLotStockingRequest(
        expectedLotVersion: fresh.lotConcurrencyVersion,
        expectedAssignmentVersion: a.concurrencyVersion,
      );
      final verified = await _readBoundIdentity(generation, revision);
      if (!current() ||
          !identity.matches(verified) ||
          CrabLotStockingValidator.validateStartRequest(
                task.crabLotId,
                request,
              ) !=
              null) {
        return StockingStartOutcome.rejected;
      }
      _unresolvedStarts.add(key);
      invoked = true;
      final operation = await _repository.startStocking(
        identity: identity,
        staffUserId: identity.userId,
        currentDetails: fresh,
        request: request,
      );
      confirmed = true;
      _confirmedStarts.add(key);
      _unresolvedStarts.remove(key);
      if (current()) {
        _details = null;
        final refreshed = await _repository.fetchDetails(
          identity: identity,
          staffUserId: identity.userId,
          lotId: task.crabLotId,
          assignmentId: task.assignmentId,
        );
        final after = await _readBoundIdentity(generation, revision);
        if (current() &&
            identity.matches(after) &&
            _matchesTask(refreshed, _currentTask(task)!) &&
            refreshed.lotConcurrencyVersion >=
                operation.lotConcurrencyVersion &&
            refreshed.assignment.concurrencyVersion >=
                operation.assignment.concurrencyVersion &&
            !refreshed.assignment.isAssigned &&
            refreshed.stockedAt == operation.stockedAt &&
            refreshed.assignment.startedAt == operation.assignment.startedAt) {
          _details = refreshed;
          _detailError = null;
        } else if (current()) {
          _detailError = 'Đã bắt đầu. Cần tải lại chi tiết.';
        }
      }
      return StockingStartOutcome.confirmed;
    } catch (_) {
      if (current()) {
        _details = null;
        _detailError = confirmed
            ? 'Đã bắt đầu. Cần tải lại chi tiết.'
            : invoked
            ? 'Chưa xác định kết quả. Không gửi lại.'
            : 'Không thể xác minh điều kiện bắt đầu.';
      }
      return confirmed
          ? StockingStartOutcome.confirmed
          : invoked
          ? StockingStartOutcome.uncertain
          : StockingStartOutcome.rejected;
    } finally {
      _startLocks.remove(key);
      if (invoked && isScopeCurrent(generation)) {
        await loadTasks();
      }
      _emit();
    }
  }

  bool get _sessionCurrent =>
      !_disposed &&
      _boundRevision == _session.revision &&
      _staffUserId != null &&
      _session.isBoundUser(_staffUserId!);
  List<CrabLotStockingTask> get tasks => _sessionCurrent ? _tasks : const [];
  CrabLotStockingDetails? get details {
    final snapshot = _details;
    return _sessionCurrent &&
            !_loadingTasks &&
            snapshot != null &&
            _tasks.any((item) => _matchesTask(snapshot, item))
        ? snapshot
        : null;
  }

  bool get loadingTasks => _loadingTasks;
  bool get loadingDetails => _loadingDetails;
  String? get taskError => _taskError;
  String? get detailError => _detailError;
  int get scopeGeneration => _generation;
  bool isScopeCurrent(int generation) =>
      _sessionCurrent && generation == _generation;
  bool _sameId(String first, String second) =>
      first.toLowerCase() == second.toLowerCase();
  bool _operationCurrent(int generation, int revision) =>
      !_disposed && _generation == generation && _session.revision == revision;

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  void _invalidateSession() {
    if (_disposed) return;
    ++_generation;
    ++_listVersion;
    ++_detailVersion;
    _boundRevision = null;
    _staffUserId = null;
    _tasks = const [];
    _details = null;
    _loadingTasks = false;
    _loadingDetails = false;
    _taskError = 'Phiên đăng nhập đã thay đổi. Hãy tải lại.';
    _detailError = _taskError;
    _emit();
  }

  Future<HistoryIdentity> _readBoundIdentity(
    int generation,
    int revision,
  ) async {
    if (!_operationCurrent(generation, revision)) {
      throw StateError('Stocking session changed.');
    }

    final identity = await readHistoryIdentity(_auth);

    if (!_operationCurrent(generation, revision) ||
        !_session.isBoundUser(identity.userId)) {
      throw StateError('Stocking session unavailable.');
    }

    final user = await _auth.getCachedUser();

    if (!_operationCurrent(generation, revision) ||
        !_session.isBoundUser(identity.userId) ||
        user.role != UserRole.farmStaff ||
        !_sameId(user.id, identity.userId)) {
      throw StateError('Authenticated Farm Staff is required.');
    }

    final verified = await readHistoryIdentity(_auth);

    if (!_operationCurrent(generation, revision) ||
        !_session.isBoundUser(identity.userId) ||
        !identity.matches(verified)) {
      throw StateError('Stocking credentials changed.');
    }

    return identity;
  }

  Future<void> loadTasks() async {
    if (_disposed ||
        _loadingTasks ||
        _loadingDetails ||
        _startLocks.isNotEmpty ||
        _registrationLocks.isNotEmpty || _summaryLocks.isNotEmpty)
      return;
    final generation = _generation;
    final revision = _session.revision;
    final version = ++_listVersion;
    bool current() =>
        _operationCurrent(generation, revision) && _listVersion == version;
    _loadingTasks = true;
    _taskError = null;
    _tasks = const [];
    _emit();
    try {
      final identity = await _readBoundIdentity(generation, revision);
      if (!current()) return;
      if (_staffUserId != null && !_sameId(_staffUserId!, identity.userId)) {
        _invalidateSession();
        return;
      }
      final response = await _repository.fetchTasks(
        identity: identity,
        staffUserId: identity.userId,
      );
      if (!current()) return;
      final verified = await _readBoundIdentity(generation, revision);
      if (!current()) return;
      if (!identity.matches(verified))
        throw StateError('Stocking credentials changed.');
      _staffUserId = identity.userId;
      _boundRevision = revision;
      // Never replace a confirmed start with an Assigned task snapshot.
      if (response.any(
        (item) =>
            startConfirmed(item) &&
            item.assignmentStatus == CrabLotStockingAssignmentStatus.assigned,
      )) {
        throw StateError('Stale stocking task list.');
      }
      _tasks = List.unmodifiable(response);
      final known = _details;
      if (known != null && !_tasks.any((item) => _matchesTask(known, item))) {
        _details = null;
        _detailError = 'Dữ liệu nhiệm vụ đã thay đổi. Hãy tải lại chi tiết.';
      }
    } catch (_) {
      if (!current()) return;
      _tasks = const [];
      _details = null;
      _taskError = 'Không thể tải nhiệm vụ thả cua. Hãy tải lại.';
    } finally {
      if (current()) {
        _loadingTasks = false;
        _emit();
      } else if (!_disposed &&
          generation == _generation &&
          version == _listVersion) {
        _invalidateSession();
      }
    }
  }

  bool canOpenTask(CrabLotStockingTask task) =>
      _sessionCurrent &&
      !_loadingTasks &&
      task.isAssignedStaff &&
      !task.isResponsibleManager &&
      task.hasStaff(_staffUserId!) &&
      _currentTask(task) != null;

  CrabLotStockingTask? _currentTask(CrabLotStockingTask task) {
    for (final item in _tasks) {
      if (_sameId(item.assignmentId, task.assignmentId) &&
          _sameId(item.crabLotId, task.crabLotId) &&
          _sameId(item.assignedStaffUserId, task.assignedStaffUserId) &&
          _sameId(item.responsibleManagerId, task.responsibleManagerId) &&
          _sameId(item.farmingAreaId, task.farmingAreaId) &&
          _sameId(item.inspectionReportId, task.inspectionReportId) &&
          item.targetQuantity == task.targetQuantity &&
          item.lotCode == task.lotCode &&
          item.lotConcurrencyVersion >= task.lotConcurrencyVersion &&
          item.assignmentConcurrencyVersion >=
              task.assignmentConcurrencyVersion) {
        return item;
      }
    }
    return null;
  }

  bool _matchesTask(CrabLotStockingDetails details, CrabLotStockingTask task) {
    final a = details.assignment;
    return _sameId(details.crabLotId, task.crabLotId) &&
        _sameId(a.id, task.assignmentId) &&
        _sameId(a.assignedStaffUserId, task.assignedStaffUserId) &&
        _sameId(a.assignedByUserId, task.responsibleManagerId) &&
        _sameId(a.farmingAreaId, task.farmingAreaId) &&
        _sameId(a.inspectionReportId, task.inspectionReportId) &&
        details.lotCode == task.lotCode &&
        a.targetQuantity == task.targetQuantity &&
        details.lotConcurrencyVersion >= task.lotConcurrencyVersion &&
        a.concurrencyVersion >= task.assignmentConcurrencyVersion &&
        (a.concurrencyVersion != task.assignmentConcurrencyVersion ||
            a.status == task.assignmentStatus) &&
        (details.lotConcurrencyVersion != task.lotConcurrencyVersion ||
            (details.lotStatus == task.lotStatus &&
                details.stockedAt == task.stockedAt &&
                details.closedAt == task.closedAt &&
                details.registeredQuantity == task.registeredQuantity));
  }

  Future<CrabLotStockingDetails?> loadDetails(CrabLotStockingTask task) async {
    if (!canOpenTask(task) || starting(task) || _registrationLocks.isNotEmpty || _summaryLocks.isNotEmpty)
      return null;
    final generation = _generation;
    final revision = _session.revision;
    final version = ++_detailVersion;
    final listVersion = _listVersion;
    bool current() =>
        _operationCurrent(generation, revision) &&
        _detailVersion == version &&
        _listVersion == listVersion;
    _loadingDetails = true;
    _detailError = null;
    _details = null;
    _emit();
    try {
      final identity = await _readBoundIdentity(generation, revision);
      if (!current() || !canOpenTask(task)) return null;
      final response = await _repository.fetchDetails(
        identity: identity,
        staffUserId: identity.userId,
        lotId: task.crabLotId,
        assignmentId: task.assignmentId,
      );
      if (!current()) return null;
      final verified = await _readBoundIdentity(generation, revision);
      if (!current()) return null;
      if (!identity.matches(verified) ||
          !canOpenTask(task) ||
          !_matchesTask(response, _currentTask(task)!)) {
        throw StateError('Stocking snapshot changed.');
      }
      if (!_aboveRegistrationFloor(task, response)) {
        throw StateError('Stale registration response.');
      }
      if (startConfirmed(task) && response.assignment.isAssigned) {
        throw StateError('Stale stocking response.');
      }
      if (!response.assignment.isAssigned && startUncertain(task)) {
        _unresolvedStarts.remove(_startKey(task));
        _confirmedStarts.add(_startKey(task));
      }
      _details = response;
      return response;
    } catch (_) {
      if (current())
        _detailError = 'Không thể tải chi tiết thả cua. Hãy tải lại.';
      return null;
    } finally {
      if (current()) {
        _loadingDetails = false;
        _emit();
      } else if (!_disposed &&
          generation == _generation &&
          version == _detailVersion) {
        _invalidateSession();
      }
    }
  }

  void clearDetails() {
    if (_disposed) return;
    ++_detailVersion;
    _details = null;
    _detailError = null;
    _loadingDetails = false;
    _emit();
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    unawaited(_authChanges?.cancel());
    _tasks = const [];
    _details = null;
    super.dispose();
  }
}
