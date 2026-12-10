import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';
import '../../../authentication/data/datasources/auth_local_data_source.dart';
import '../../../authentication/domain/entities/user.dart';
import '../../../water_quality/data/repositories/scoped_history_service.dart';
import '../../data/crab_lot_inspection_repository.dart';
import '../../domain/models/crab_lot_inspection_models.dart';
import '../../domain/validators/crab_lot_inspection_validator.dart';

enum CrabLotInspectionSubmissionOutcome {
  confirmed,
  rejected,
  uncertain,
  scopeChanged,
  alreadySubmitting,
}

class CrabLotInspectionSubmissionResult {
  const CrabLotInspectionSubmissionResult({
    required this.outcome,
    required this.message,
    this.details,
  });

  final CrabLotInspectionSubmissionOutcome outcome;
  final String message;
  final CrabLotInspectionDetails? details;

  bool get isConfirmed =>
      outcome == CrabLotInspectionSubmissionOutcome.confirmed;

  bool get requiresRefresh =>
      outcome == CrabLotInspectionSubmissionOutcome.uncertain;
}

/// Screen-owned, online-only state for assigned Staff inspection tasks.
///
/// Session invalidation infrastructure is reused, not its history cache.
class CrabLotInspectionProvider extends ChangeNotifier {
  CrabLotInspectionProvider({
    required CrabLotInspectionRepository repository,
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

  factory CrabLotInspectionProvider.fromServices() => CrabLotInspectionProvider(
    repository: CrabLotInspectionRepository(sl<ApiClient>()),
    auth: sl<AuthLocalDataSource>(),
    session: sl<ScopedHistoryService>(),
  );

  final CrabLotInspectionRepository _repository;
  final AuthLocalDataSource _auth;
  final ScopedHistoryService _session;

  StreamSubscription<int>? _authChanges;

  bool _disposed = false;
  int _generation = 0;
  int _listVersion = 0;
  int _detailVersion = 0;

  int? _boundRevision;
  String? _staffUserId;

  List<CrabLotInspectionTask> _tasks = const [];
  CrabLotInspectionDetails? _details;

  bool _loadingTasks = false;
  bool _loadingDetails = false;

  Object? _submissionExecution;

  // A POST whose outcome is not yet reconciled must not be repeated.
  // The block is scoped to the Staff and assignment, never to UI state.
  final Set<String> _unresolvedSubmissions = <String>{};
  final Set<String> _confirmedSubmissions = <String>{};

  // Authoritative reports retained only within the current session.
  // This is not an offline or persistent inspection cache.
  final Map<String, CrabLotInspectionDetails> _confirmedDetails =
      <String, CrabLotInspectionDetails>{};

  bool _refreshingAfterSubmission = false;

  bool get refreshingAfterSubmission =>
      !_disposed && _refreshingAfterSubmission;

  String? _taskError;
  String? _detailError;

  bool get _sessionCurrent =>
      !_disposed &&
      _boundRevision != null &&
      _boundRevision == _session.revision &&
      _staffUserId != null &&
      _session.isBoundUser(_staffUserId!);

  List<CrabLotInspectionTask> get tasks => _sessionCurrent ? _tasks : const [];

  CrabLotInspectionDetails? get details => _sessionCurrent ? _details : null;

  bool get loadingTasks => _loadingTasks;
  bool get loadingDetails => _loadingDetails;
  bool get submitting => !_disposed && _submissionExecution != null;

  String? get taskError => _taskError;
  String? get detailError => _detailError;

  String? get staffUserId => _sessionCurrent ? _staffUserId : null;

  int get scopeGeneration => _generation;

  bool isScopeCurrent(int generation) =>
      _sessionCurrent && generation == _generation;

  void _emit() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void _invalidateSession() {
    if (_disposed) return;

    ++_generation;
    ++_listVersion;
    ++_detailVersion;

    _boundRevision = null;
    _staffUserId = null;

    _confirmedDetails.clear();
    _refreshingAfterSubmission = false;

    _tasks = const [];
    _details = null;

    _loadingTasks = false;
    _loadingDetails = false;

    _taskError = 'Phiên đăng nhập đã thay đổi. Hãy tải lại.';
    _detailError = _taskError;

    _emit();
  }

  bool _sameId(String first, String second) =>
      first.toLowerCase() == second.toLowerCase();

  bool _sameOptionalReportId(String? first, String? second) =>
      first == null || second == null
      ? first == second
      : _sameId(first, second);

  bool _operationCurrent(int generation, int revision) =>
      !_disposed && _generation == generation && _session.revision == revision;

  /// Resolve a locally consistent, session-bound credential.
  ///
  /// The JWT signature and authorization are verified by the backend,
  /// not by the client-side identity helper.
  Future<HistoryIdentity> _readBoundIdentity(
    int generation,
    int revision,
  ) async {
    if (!_operationCurrent(generation, revision)) {
      throw StateError('Inspection session changed.');
    }

    final identity = await readHistoryIdentity(_auth);

    if (!_operationCurrent(generation, revision) ||
        !_session.isBoundUser(identity.userId)) {
      throw StateError('Inspection session unavailable.');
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
      throw StateError('Inspection credentials changed.');
    }

    return identity;
  }

  /// Read the Staff identity from existing secure authentication state.
  Future<String> _readStaffIdentity(int generation, int revision) async {
    final identity = await _readBoundIdentity(generation, revision);

    return identity.userId;
  }

  /// Explicit online task refresh.
  Future<void> loadTasks() async {
    if (_disposed || _loadingTasks || submitting) {
      return;
    }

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
      final userId = await _readStaffIdentity(generation, revision);

      if (!current()) return;

      if (_staffUserId != null && !_sameId(_staffUserId!, userId)) {
        _invalidateSession();
        return;
      }

      _staffUserId = userId;
      _boundRevision = revision;

      final response = await _repository.fetchTasks(staffUserId: userId);

      if (!current()) return;

      final verifiedUser = await _readStaffIdentity(generation, revision);

      if (!current()) return;

      if (!_sameId(verifiedUser, userId)) {
        _invalidateSession();
        return;
      }

      // Do not publish a list that contradicts a known server report.
      // Task status remains authoritative; no local status is fabricated.
      for (final task in response) {
        final taskKey = _submissionKey(userId, task.inspectionAssignmentId);
        final known = _knownReport(task);
        final report = known?.latestReport;
        final assignment = known?.assignment;

        if (task.latestReportStatus == 'ChangesRequested') {
          // The server has explicitly reopened this assignment for a
          // corrected report, so the earlier confirmed-send guard expires.
          _confirmedSubmissions.remove(taskKey);
          _unresolvedSubmissions.remove(taskKey);
        }

        if (known == null || report == null || assignment == null) {
          continue;
        }

        final incomingRevision = task.latestRevisionNumber;
        final incomingReportVersion = task.latestReportConcurrencyVersion;
        final incomingReportId = task.latestReportId;

        if (incomingRevision == null ||
            incomingReportVersion == null ||
            incomingReportId == null ||
            incomingRevision < report.revisionNumber ||
            task.assignmentConcurrencyVersion < assignment.concurrencyVersion ||
            task.crabLotConcurrencyVersion < known.crabLotConcurrencyVersion) {
          throw StateError('Inspection task snapshot is outdated.');
        }

        if (incomingRevision == report.revisionNumber &&
            (!_sameId(incomingReportId, report.id) ||
                incomingReportVersion < report.concurrencyVersion ||
                (incomingReportVersion == report.concurrencyVersion &&
                    task.latestReportStatus != report.status))) {
          throw StateError('Inspection task report is outdated.');
        }

        if (report.isAccepted && task.latestReportStatus != 'Accepted') {
          throw StateError('Accepted inspection task was downgraded.');
        }
      }

      _tasks = List<CrabLotInspectionTask>.unmodifiable(response);
    } catch (_) {
      if (!current()) return;

      _tasks = const [];
      _taskError = 'Không thể tải nhiệm vụ kiểm tra. Hãy tải lại.';
    } finally {
      if (current()) {
        _loadingTasks = false;
        _emit();
      } else if (!_disposed &&
          generation == _generation &&
          version == _listVersion &&
          revision != _session.revision) {
        _invalidateSession();
      }
    }
  }

  /// A selected task must belong to the current verified Staff task list.
  bool canOpenTask(CrabLotInspectionTask task) {
    final userId = staffUserId;

    if (userId == null ||
        !task.isStaffInspection ||
        !_sameId(task.inspectorUserId, userId)) {
      return false;
    }

    return tasks.any(
      (item) =>
          _sameId(item.inspectionAssignmentId, task.inspectionAssignmentId) &&
          _sameId(item.crabLotId, task.crabLotId) &&
          _sameId(item.inspectorUserId, userId),
    );
  }

  /// Load authoritative inspection details without offline fallback.
  Future<CrabLotInspectionDetails?> loadDetails(
    CrabLotInspectionTask task,
  ) async {
    if (_disposed ||
        submitting ||
        _loadingDetails ||
        !canRefreshDetails(task)) {
      return null;
    }

    final generation = _generation;
    final revision = _session.revision;
    final version = ++_detailVersion;
    final expectedUser = staffUserId!;

    bool current() =>
        _operationCurrent(generation, revision) &&
        version == _detailVersion &&
        isScopeCurrent(generation);

    final retained = _knownReport(task);

    _details = retained;
    _detailError = null;
    _loadingDetails = true;

    _emit();

    try {
      final userId = await _readStaffIdentity(generation, revision);

      if (!current()) return null;

      if (!_sameId(expectedUser, userId)) {
        _invalidateSession();
        return null;
      }

      final identity = await _readBoundIdentity(generation, revision);

      if (!current() || !_sameId(identity.userId, userId)) {
        return null;
      }

      final response = await _repository.fetchDetails(
        lotId: task.crabLotId,
        staffUserId: userId,
        assignmentId: task.inspectionAssignmentId,
        identity: identity,
      );

      if (!current()) return null;

      final verifiedUser = await _readStaffIdentity(generation, revision);

      if (!current()) return null;

      if (!_sameId(verifiedUser, userId)) {
        _invalidateSession();
        return null;
      }

      final key = _submissionKey(userId, task.inspectionAssignmentId);

      final report = response.latestReport;
      final known = _knownReport(task);

      if (!_matchesSubmissionDetails(response, task, userId)) {
        throw StateError('Inspection assignment identity changed.');
      }

      if (known != null && !_canReplaceKnownReport(known, response)) {
        throw StateError('Inspection report snapshot is outdated.');
      }

      if (report != null) {
        if (report.isChangesRequested) {
          _unresolvedSubmissions.remove(key);
          _confirmedSubmissions.remove(key);
        } else {
          _unresolvedSubmissions.remove(key);
          _confirmedSubmissions.add(key);
        }
        _confirmedDetails[key] = response;
      } else if (_confirmedSubmissions.contains(key)) {
        throw StateError('Confirmed inspection report is unavailable.');
      }

      _details = response;

      return response;
    } catch (_) {
      if (!current()) return null;

      _details = _knownReport(task);
      _detailError = _details == null
          ? 'Không thể tải chi tiết kiểm tra. Hãy tải lại.'
          : 'Đang hiển thị báo cáo đã xác nhận trước đó. '
                'Chưa thể đồng bộ thông tin mới nhất.';

      // A failed refresh is not a successful fresh GET.
      return null;
    } finally {
      if (current()) {
        _loadingDetails = false;
        _emit();
      } else if (!_disposed &&
          generation == _generation &&
          version == _detailVersion &&
          revision != _session.revision) {
        _invalidateSession();
      }
    }
  }

  String _submissionKey(String staffId, String assignmentId) =>
      '${staffId.toLowerCase()}:${assignmentId.toLowerCase()}';

  bool _matchesSubmissionDetails(
    CrabLotInspectionDetails snapshot,
    CrabLotInspectionTask task,
    String staffId,
  ) {
    final assignment = snapshot.assignment;

    return assignment != null &&
        assignment.isStaffInspection &&
        _sameId(snapshot.crabLotId, task.crabLotId) &&
        _sameId(assignment.crabLotId, task.crabLotId) &&
        _sameId(assignment.id, task.inspectionAssignmentId) &&
        _sameId(assignment.inspectorUserId, task.inspectorUserId) &&
        _sameId(assignment.inspectorUserId, staffId);
  }

  CrabLotInspectionDetails? _knownReport(CrabLotInspectionTask task) {
    final staffId = staffUserId;

    if (staffId == null) {
      return null;
    }

    final snapshot =
        _confirmedDetails[_submissionKey(staffId, task.inspectionAssignmentId)];

    if (snapshot == null ||
        !_matchesSubmissionDetails(snapshot, task, staffId)) {
      return null;
    }

    return snapshot;
  }

  /// A verified report must not be replaced by an older server snapshot.
  bool _canReplaceKnownReport(
    CrabLotInspectionDetails known,
    CrabLotInspectionDetails incoming,
  ) {
    final previous = known.latestReport;
    final next = incoming.latestReport;
    final previousAssignment = known.assignment;
    final nextAssignment = incoming.assignment;

    if (previous == null ||
        next == null ||
        previousAssignment == null ||
        nextAssignment == null) {
      return false;
    }

    if (!_sameId(previousAssignment.id, nextAssignment.id) ||
        incoming.crabLotConcurrencyVersion < known.crabLotConcurrencyVersion ||
        nextAssignment.concurrencyVersion <
            previousAssignment.concurrencyVersion ||
        next.revisionNumber < previous.revisionNumber) {
      return false;
    }

    if (previous.isAccepted) {
      if (!next.isAccepted ||
          !nextAssignment.isCompleted ||
          !_sameId(previous.id, next.id)) {
        return false;
      }
    }

    if (next.revisionNumber == previous.revisionNumber) {
      if (!_sameId(previous.id, next.id) ||
          next.concurrencyVersion < previous.concurrencyVersion ||
          next.result != previous.result ||
          next.actualQuantity != previous.actualQuantity ||
          next.actualDeadOnArrival != previous.actualDeadOnArrival ||
          next.actualLiveQuantity != previous.actualLiveQuantity ||
          next.declaredQuantity != previous.declaredQuantity ||
          next.declaredDeadOnArrival != previous.declaredDeadOnArrival ||
          next.conditionNotes != previous.conditionNotes ||
          next.rejectionReason != previous.rejectionReason) {
        return false;
      }

      if (next.concurrencyVersion == previous.concurrencyVersion &&
          next.status != previous.status) {
        return false;
      }

      if (!previous.isSubmitted && next.status != previous.status) {
        return false;
      }
    } else if (previous.isAccepted) {
      return false;
    }

    return true;
  }

  /// Permit read-only refresh of the current verified assignment even
  /// when task-list reconciliation is temporarily unavailable.
  bool canRefreshDetails(CrabLotInspectionTask task) =>
      !submitting && (canOpenTask(task) || _knownReport(task) != null);

  /// Refresh task-list state after confirmed POST, independently of
  /// the submission outcome and confirmed detail snapshot.
  Future<void> refreshAfterSubmission(
    CrabLotInspectionTask task, {
    required int expectedScopeGeneration,
  }) async {
    if (!isScopeCurrent(expectedScopeGeneration) ||
        submitting ||
        _refreshingAfterSubmission ||
        _knownReport(task) == null) {
      return;
    }

    final revision = _session.revision;

    _refreshingAfterSubmission = true;
    _emit();

    try {
      await loadTasks();
    } finally {
      if (isScopeCurrent(expectedScopeGeneration) &&
          _session.revision == revision) {
        _refreshingAfterSubmission = false;
        _emit();
      }
    }
  }

  /// Eligibility is based on authoritative details, not task labels.
  bool canSubmitReport(CrabLotInspectionTask task) {
    final staffId = staffUserId;
    final snapshot = details;

    if (submitting ||
        _loadingTasks ||
        _loadingDetails ||
        staffId == null ||
        snapshot == null ||
        !canOpenTask(task) ||
        !_matchesSubmissionDetails(snapshot, task, staffId) ||
        !snapshot.canSubmitReport) {
      return false;
    }

    final key = _submissionKey(staffId, task.inspectionAssignmentId);

    return !_unresolvedSubmissions.contains(key) &&
        !_confirmedSubmissions.contains(key);
  }

  /// Submit an initial or corrected report under the verified Staff credential.
  ///
  /// Never replace the caller's expected version with a newer version.
  /// Never interpret a failed POST response as proof of rollback.
  Future<CrabLotInspectionSubmissionResult> submitReport(
    CrabLotInspectionTask task,
    SubmitCrabLotInspectionReportRequest request, {
    required int expectedScopeGeneration,
  }) async {
    const scopeChanged = CrabLotInspectionSubmissionResult(
      outcome: CrabLotInspectionSubmissionOutcome.scopeChanged,
      message: 'Phiên đăng nhập đã thay đổi.',
    );

    if (!isScopeCurrent(expectedScopeGeneration)) {
      return scopeChanged;
    }

    if (submitting) {
      return const CrabLotInspectionSubmissionResult(
        outcome: CrabLotInspectionSubmissionOutcome.alreadySubmitting,
        message: 'Đang gửi báo cáo kiểm tra.',
      );
    }

    final staffId = staffUserId!;
    final key = _submissionKey(staffId, task.inspectionAssignmentId);

    if (_unresolvedSubmissions.contains(key)) {
      return const CrabLotInspectionSubmissionResult(
        outcome: CrabLotInspectionSubmissionOutcome.uncertain,
        message:
            'Kết quả lần gửi trước chưa được xác minh. '
            'Không gửi lại báo cáo.',
      );
    }

    if (_confirmedSubmissions.contains(key) || !canSubmitReport(task)) {
      return const CrabLotInspectionSubmissionResult(
        outcome: CrabLotInspectionSubmissionOutcome.rejected,
        message: 'Nhiệm vụ không còn đủ điều kiện gửi báo cáo.',
      );
    }

    final validationError =
        CrabLotInspectionValidator.validateSubmissionRequest(request);

    if (validationError != null) {
      return CrabLotInspectionSubmissionResult(
        outcome: CrabLotInspectionSubmissionOutcome.rejected,
        message: validationError,
      );
    }

    final original = details!;
    final originalAssignment = original.assignment!;

    if (request.expectedAssignmentVersion !=
            originalAssignment.concurrencyVersion ||
        request.expectedAssignmentVersion >= 9007199254740991) {
      return const CrabLotInspectionSubmissionResult(
        outcome: CrabLotInspectionSubmissionOutcome.rejected,
        message: 'Phiên bản nhiệm vụ đã thay đổi. Hãy tải lại.',
      );
    }

    final generation = _generation;
    final revision = _session.revision;
    final execution = Object();

    _submissionExecution = execution;
    ++_listVersion;
    ++_detailVersion;

    _detailError = null;

    bool current() =>
        identical(_submissionExecution, execution) &&
        _operationCurrent(generation, revision) &&
        isScopeCurrent(expectedScopeGeneration) &&
        _session.isBoundUser(staffId) &&
        staffUserId == staffId;

    bool postStarted = false;

    try {
      _emit();

      if (!current()) {
        return scopeChanged;
      }

      final identity = await _readBoundIdentity(generation, revision);

      if (!current()) {
        return scopeChanged;
      }

      if (!_sameId(identity.userId, staffId)) {
        return scopeChanged;
      }

      // Authoritative GET using the same pinned credential as the POST.
      final fresh = await _repository.fetchDetails(
        lotId: task.crabLotId,
        staffUserId: staffId,
        assignmentId: task.inspectionAssignmentId,
        identity: identity,
      );

      if (!current()) {
        return scopeChanged;
      }

      if (!_matchesSubmissionDetails(fresh, task, staffId)) {
        throw StateError('Inspection assignment identity changed.');
      }

      final freshAssignment = fresh.assignment!;

      // Do not silently adopt new quantities, assignment metadata,
      // or versions while submitting the Staff's existing form.
      final freshReport = fresh.latestReport;
      final originalReport = original.latestReport;

      if (!fresh.canSubmitReport ||
          !_sameOptionalReportId(freshReport?.id, originalReport?.id) ||
          freshReport?.status != originalReport?.status ||
          freshAssignment.concurrencyVersion !=
              request.expectedAssignmentVersion ||
          fresh.crabLotConcurrencyVersion !=
              original.crabLotConcurrencyVersion ||
          fresh.declaredQuantity != original.declaredQuantity ||
          fresh.declaredDeadOnArrival != original.declaredDeadOnArrival ||
          !_sameId(
            freshAssignment.responsibleManagerId,
            originalAssignment.responsibleManagerId,
          ) ||
          freshAssignment.farmingAreaId?.toLowerCase() !=
              originalAssignment.farmingAreaId?.toLowerCase()) {
        if (fresh.latestReport != null) {
          _confirmedDetails[key] = fresh;
          _confirmedSubmissions.add(key);
          _unresolvedSubmissions.remove(key);
        }

        _details = fresh;

        return const CrabLotInspectionSubmissionResult(
          outcome: CrabLotInspectionSubmissionOutcome.rejected,
          message:
              'Thông tin nhiệm vụ đã thay đổi. '
              'Vui lòng kiểm tra lại trước khi gửi.',
        );
      }

      final verified = await _readBoundIdentity(generation, revision);

      if (!current()) {
        return scopeChanged;
      }

      if (!identity.matches(verified) ||
          !identical(_details, original) ||
          !canOpenTask(task) ||
          request.previousReportId != originalReport?.id) {
        return const CrabLotInspectionSubmissionResult(
          outcome: CrabLotInspectionSubmissionOutcome.rejected,
          message: 'Thông tin phiên hoặc nhiệm vụ đã thay đổi.',
        );
      }

      // No await between the final local session check and POST call.
      // Persist the in-memory duplicate guard before dispatch.
      _unresolvedSubmissions.add(key);
      postStarted = true;

      final confirmed = await _repository.submitReport(
        identity: verified,
        staffUserId: staffId,
        currentDetails: fresh,
        request: request,
      );

      // The repository has already verified the server response.
      // Maintain duplicate protection even when the old route is gone.
      if (!_disposed) {
        _confirmedSubmissions.add(key);
        _unresolvedSubmissions.remove(key);
      }

      if (!current()) {
        return scopeChanged;
      }

      // Publish confirmation without making it depend on another GET.
      _confirmedDetails[key] = confirmed;
      _details = confirmed;
      _detailError = null;

      // The previous task-list snapshot predates submission.
      // Refresh is performed separately from the POST result.
      _tasks = const [];
      _taskError = 'Hãy tải lại danh sách nhiệm vụ kiểm tra.';

      return CrabLotInspectionSubmissionResult(
        outcome: CrabLotInspectionSubmissionOutcome.confirmed,
        message: 'Đã gửi báo cáo kiểm tra. Đang chờ quản lý duyệt.',
        details: confirmed,
      );
    } on Object {
      if (!current()) {
        return scopeChanged;
      }

      if (postStarted) {
        _details = null;
        _detailError =
            'Chưa xác minh được kết quả gửi báo cáo. '
            'Hãy tải lại thông tin, không gửi lại báo cáo.';

        return CrabLotInspectionSubmissionResult(
          outcome: CrabLotInspectionSubmissionOutcome.uncertain,
          message: _detailError!,
        );
      }

      return const CrabLotInspectionSubmissionResult(
        outcome: CrabLotInspectionSubmissionOutcome.rejected,
        message:
            'Không thể xác minh điều kiện gửi báo cáo. '
            'Vui lòng tải lại thông tin kiểm tra.',
      );
    } finally {
      // The execution token is not cleared by session invalidation.
      // An obsolete operation must not release a newer operation's lock.
      if (identical(_submissionExecution, execution)) {
        _submissionExecution = null;
        _emit();
      }
    }
  }

  /// Invalidate detail responses when the detail screen is closed.
  void clearDetails() {
    if (_disposed || submitting) {
      return;
    }

    ++_detailVersion;

    _details = null;
    _detailError = null;
    _loadingDetails = false;

    _emit();
  }

  @override
  void dispose() {
    _disposed = true;
    _submissionExecution = null;
    _unresolvedSubmissions.clear();
    _confirmedSubmissions.clear();
    _confirmedDetails.clear();
    _refreshingAfterSubmission = false;

    ++_generation;
    ++_listVersion;
    ++_detailVersion;

    final subscription = _authChanges;
    _authChanges = null;

    if (subscription != null) {
      unawaited(subscription.cancel());
    }

    _tasks = const [];
    _details = null;
    _staffUserId = null;
    _boundRevision = null;

    super.dispose();
  }
}
