import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';
import '../../../authentication/data/datasources/auth_local_data_source.dart';
import '../../../authentication/domain/entities/user.dart';
import '../../../water_quality/data/repositories/scoped_history_service.dart';
import '../../data/crab_lot_stocking_repository.dart';
import '../../domain/models/crab_lot_stocking_models.dart';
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

  bool canStart(CrabLotStockingTask task) {
    final snapshot = details;
    return canOpenTask(task) &&
        !_loadingDetails &&
        !starting(task) &&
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
    if (_disposed || _loadingTasks || _loadingDetails || _startLocks.isNotEmpty)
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
      _sameId(task.assignedStaffUserId, _staffUserId!) &&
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
    if (!canOpenTask(task) || starting(task)) return null;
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
