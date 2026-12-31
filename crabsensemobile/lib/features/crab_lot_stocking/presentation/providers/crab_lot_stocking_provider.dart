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
  bool _refreshingProgress = false;
  String? _taskError;
  String? _detailError;
  final Map<String, CrabLotStockingDetails> _startLocks = {};
  final Set<String> _unresolvedStarts = {};
  final Set<String> _confirmedStarts = {};
  String _startKey(CrabLotStockingTask task) =>
      '${task.assignedStaffUserId.toLowerCase()}:${task.assignmentId.toLowerCase()}';
  bool starting(CrabLotStockingTask task) =>
      _startLocks.containsKey(_startKey(task));
  CrabLotStockingDetails? startingDetails(CrabLotStockingTask task) =>
      _startLocks[_startKey(task)];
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
        _areaActionLocks.isEmpty &&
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

  Future<StockingBoxHold> lockRegistrationBoxes(
    CrabLotStockingTask task, int generation, List<String> boxIds, String? sessionId,
  ) async {
    final revision = _session.revision;
    final identity = await _readBoundIdentity(generation, revision);
    final fresh = await _repository.fetchDetails(
      identity: identity,
      staffUserId: identity.userId,
      lotId: task.crabLotId,
      assignmentId: task.assignmentId,
      areaId: task.farmingAreaId,
    );
    await _readBoundIdentity(generation, revision);
    return _repository.lockRegistrationBoxes(identity, fresh, boxIds, sessionId);
  }

  Future<void> releaseRegistrationBoxes(String sessionId, int generation) async {
    final identity = await _readBoundIdentity(generation, _session.revision);
    await _repository.releaseRegistrationBoxes(identity, sessionId);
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
        areaId: task.farmingAreaId,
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
        stockingHoldId: request.stockingHoldId,
        items: request.items,
      );
      updatedRequest.validate(fresh);
      if (request.mode == RegistrationAllocationMode.manual &&
          request.stockingHoldId == null) {
        final boxes = await _repository.fetchRegistrationBoxes(
          identity: identity,
          staffUserId: identity.userId,
          currentDetails: fresh,
          farmingRowId: request.farmingRowId,
        );
        final ids = boxes.where((box) => !box.isProcessing).map((box) => box.id.toLowerCase()).toSet();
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
    final updated = CrabLotStockingDetails(
      crabLotId: result.crabLotId,
      lotCode: snapshot.lotCode,
      lotStatus: result.lotStatus,
      inboundStage: result.lotStatus == 'Completed'
          ? 'COMPLETED'
          : result.stockedAt != null
              ? 'STOCKING_IN_PROGRESS'
              : snapshot.inboundStage,
      stockedAt: result.stockedAt,
      closedAt: snapshot.closedAt,
      lotConcurrencyVersion: result.lotConcurrencyVersion,
      registeredQuantity: result.registeredQuantity,
      remainingQuantity: result.remainingQuantity,
      assignment: assignment,
      isResponsibleManager: snapshot.isResponsibleManager,
      isAssignedStaff: snapshot.isAssignedStaff,
    );

    _publishStockingProgress(task, updated);
  }

  void _publishStockingProgress(CrabLotStockingTask task, CrabLotStockingDetails updated) {
    _details = updated;
    _tasks = List.unmodifiable(
      _tasks.map((currentTask) {
        if (!_sameId(currentTask.assignmentId, task.assignmentId)) {
          return currentTask;
        }
        return CrabLotStockingTask(
          assignmentId: currentTask.assignmentId,
          crabLotId: currentTask.crabLotId,
          lotCode: currentTask.lotCode,
          lotStatus: updated.lotStatus,
          inboundStage: updated.inboundStage,
          inspectionReportId: currentTask.inspectionReportId,
          farmingAreaId: currentTask.farmingAreaId,
          responsibleManagerId: currentTask.responsibleManagerId,
          assignedStaffUserId: currentTask.assignedStaffUserId,
          activeStaffUserIds: currentTask.activeStaffUserIds,
          targetQuantity: updated.assignment.targetQuantity,
          registeredQuantity: updated.registeredQuantity,
          remainingQuantity: updated.remainingQuantity,
          assignmentStatus: updated.assignment.status,
          assignedAt: currentTask.assignedAt,
          startedAt: updated.assignment.startedAt,
          stockedAt: updated.stockedAt,
          closedAt: updated.closedAt,
          lotConcurrencyVersion: updated.lotConcurrencyVersion,
          assignmentConcurrencyVersion: updated.assignment.concurrencyVersion,
          updatedAt: updated.assignment.updatedAt,
          isResponsibleManager: currentTask.isResponsibleManager,
          isAssignedStaff: currentTask.isAssignedStaff,
        );
      }),
    );
  }

  final Set<String> _areaActionLocks = {};
  final Map<String, int> _recentShortfallTargets = {};

  bool shortfallPending(CrabLotStockingTask task) {
    final current = details;
    return current != null && current.assignment.id == task.assignmentId &&
        (current.hasPendingShortfall ||
         _recentShortfallTargets[_startKey(task)] == current.assignment.targetQuantity);
  }
  bool areaActionBusy(CrabLotStockingTask task) =>
      _areaActionLocks.contains(_startKey(task));

  Future<bool> reportShortfall(CrabLotStockingTask task, int missing, String reason) async {
    final current = details;
    if (current == null || !canRegister(task) || shortfallPending(task) ||
        missing <= 0 || missing > current.remainingQuantity) return false;
    final generation = scopeGeneration;
    final revision = _session.revision;
    final key = _startKey(task);
    if (!_areaActionLocks.add(key)) return false;
    _emit();
    try {
      final identity = await _readBoundIdentity(generation, revision);
      if (!isScopeCurrent(generation) || _session.revision != revision ||
          !identical(current, details)) return false;
      await _repository.reportShortfall(identity, current, missing, reason);
      if (!isScopeCurrent(generation)) return false;
      _recentShortfallTargets[key] = current.assignment.targetQuantity;
      return true;
    } catch (_) {
      return false;
    } finally {
      _areaActionLocks.remove(key);
      _emit();
    }
  }

  final Set<String> _confirmedAreaCompletions = {};
  bool areaCompletionConfirmed(CrabLotStockingTask task) =>
      _confirmedAreaCompletions.contains(_startKey(task)) ||
      (details?.assignment.id == task.assignmentId && details!.assignment.isCompleted);

  bool canCompleteArea(CrabLotStockingTask task) {
    final current = details;
    final listed = _currentTask(task);
    return current != null && listed != null && canOpenTask(task) &&
        !areaCompletionConfirmed(task) &&
        current.isAssignedStaff && !current.isResponsibleManager &&
        !_loadingDetails && !_loadingTasks && _areaActionLocks.isEmpty &&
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
    final version = ++_detailVersion;
    _areaActionLocks.add(key);
    bool current() => isScopeCurrent(generation) && _session.revision == revision &&
        _detailVersion == version && identical(details, currentDetails);
    _emit();
    try {
      final identity = await _readBoundIdentity(generation, revision);
      if (!current()) return false;
      try {
        await _repository.completeArea(identity, currentDetails);
        if (current()) _confirmedAreaCompletions.add(key);
      } catch (_) {
        // A teammate may have completed the area before this request.
      }
      if (!current()) return false;

      final fresh = await _repository.fetchDetails(
        identity: identity,
        staffUserId: identity.userId,
        lotId: task.crabLotId,
        assignmentId: task.assignmentId,
        areaId: task.farmingAreaId,
      );
      final verified = await _readBoundIdentity(generation, revision);
      if (current() && identity.matches(verified) &&
          fresh.assignment.isCompleted &&
          fresh.assignment.concurrencyVersion >= currentDetails.assignment.concurrencyVersion &&
          fresh.lotConcurrencyVersion >= currentDetails.lotConcurrencyVersion &&
          _matchesTask(fresh, _currentTask(task)!) && _aboveRegistrationFloor(task, fresh)) {
        _confirmedAreaCompletions.add(key);
        _publishStockingProgress(task, fresh);
      }
      return isScopeCurrent(generation) && areaCompletionConfirmed(task);
    } catch (_) {
      return isScopeCurrent(generation) && areaCompletionConfirmed(task);
    } finally {
      _areaActionLocks.remove(key);
      _emit();
    }
  }

  bool canStart(CrabLotStockingTask task) {
    final snapshot = details;
    return canOpenTask(task) &&
        !_loadingDetails &&
        !starting(task) &&
        _registrationLocks.isEmpty &&
        _areaActionLocks.isEmpty &&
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
    if (_startLocks.containsKey(key)) return StockingStartOutcome.rejected;
    _startLocks[key] = reviewed;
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
        areaId: task.farmingAreaId,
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
          areaId: task.farmingAreaId,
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
      try {
        if (invoked && isScopeCurrent(generation)) await loadTasks();
      } finally {
        _startLocks.remove(key);
        _emit();
      }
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
    _confirmedAreaCompletions.clear();
    _recentShortfallTargets.clear();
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
        _registrationLocks.isNotEmpty || _areaActionLocks.isNotEmpty)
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
          _matchesTarget(item.targetQuantity, item.lotConcurrencyVersion, task) &&
          item.lotCode == task.lotCode &&
          item.lotConcurrencyVersion >= task.lotConcurrencyVersion &&
          item.assignmentConcurrencyVersion >=
              task.assignmentConcurrencyVersion) {
        return item;
      }
    }
    return null;
  }

  bool _matchesTarget(int quantity, int lotVersion, CrabLotStockingTask task) =>
      quantity == task.targetQuantity ||
      (quantity < task.targetQuantity && lotVersion > task.lotConcurrencyVersion);

  bool _matchesTask(CrabLotStockingDetails details, CrabLotStockingTask task) {
    final a = details.assignment;
    return _sameId(details.crabLotId, task.crabLotId) &&
        _sameId(a.id, task.assignmentId) &&
        _sameId(a.assignedStaffUserId, task.assignedStaffUserId) &&
        _sameId(a.assignedByUserId, task.responsibleManagerId) &&
        _sameId(a.farmingAreaId, task.farmingAreaId) &&
        _sameId(a.inspectionReportId, task.inspectionReportId) &&
        details.lotCode == task.lotCode &&
        _matchesTarget(a.targetQuantity, details.lotConcurrencyVersion, task) &&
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

  Future<void> refreshProgress(CrabLotStockingTask task) async {
    final previous = details;
    if (_refreshingProgress || _loadingDetails || _loadingTasks ||
        previous == null ||
        !(previous.assignment.isAssigned || previous.assignment.isInProgress) ||
        !canOpenTask(task) || !_matchesTask(previous, _currentTask(task)!) ||
        _startLocks.isNotEmpty || _registrationLocks.isNotEmpty || _areaActionLocks.isNotEmpty) {
      return;
    }
    final generation = _generation;
    final revision = _session.revision;
    final detailVersion = _detailVersion;
    final listVersion = _listVersion;
    bool current() => _operationCurrent(generation, revision) &&
        _detailVersion == detailVersion && _listVersion == listVersion &&
        identical(_details, previous) && canOpenTask(task) &&
        _startLocks.isEmpty && _registrationLocks.isEmpty && _areaActionLocks.isEmpty;

    _refreshingProgress = true;
    try {
      final identity = await _readBoundIdentity(generation, revision);
      if (!current()) return;
      final fresh = await _repository.fetchDetails(
        identity: identity,
        staffUserId: identity.userId,
        lotId: task.crabLotId,
        assignmentId: task.assignmentId,
        areaId: task.farmingAreaId,
      );
      if (!current()) return;
      final verified = await _readBoundIdentity(generation, revision);
      if (!current() || !identity.matches(verified) ||
          !_matchesTask(fresh, _currentTask(task)!) ||
          !_aboveRegistrationFloor(task, fresh) ||
          fresh.lotConcurrencyVersion < previous.lotConcurrencyVersion ||
          fresh.assignment.concurrencyVersion < previous.assignment.concurrencyVersion ||
          fresh.registeredQuantity < previous.registeredQuantity) {
        return;
      }
      final hadRecentShortfall = _recentShortfallTargets.remove(_startKey(task)) != null;
      if (!hadRecentShortfall &&
          fresh.hasPendingShortfall == previous.hasPendingShortfall &&
          fresh.lotConcurrencyVersion == previous.lotConcurrencyVersion &&
          fresh.assignment.concurrencyVersion == previous.assignment.concurrencyVersion &&
          fresh.registeredQuantity == previous.registeredQuantity &&
          fresh.remainingQuantity == previous.remainingQuantity &&
          fresh.assignment.targetQuantity == previous.assignment.targetQuantity &&
          fresh.assignment.status == previous.assignment.status) {
        return;
      }
      _publishStockingProgress(task, fresh);
      _emit();
    } catch (_) {
      // Keep the last confirmed progress until the next refresh.
    } finally {
      _refreshingProgress = false;
    }
  }

  Future<CrabLotStockingDetails?> loadDetails(CrabLotStockingTask task) async {
    if (!canOpenTask(task) || starting(task) || _registrationLocks.isNotEmpty || _areaActionLocks.isNotEmpty)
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
        areaId: task.farmingAreaId,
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
