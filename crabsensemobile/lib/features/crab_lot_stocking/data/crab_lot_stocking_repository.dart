import 'package:dio/dio.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_client.dart';
import '../../water_quality/data/repositories/scoped_history_service.dart';
import '../domain/models/crab_lot_stocking_models.dart';
import '../domain/models/crab_lot_registration_models.dart';
import '../domain/validators/crab_lot_stocking_validator.dart';

/// Online-only Staff transport. The provider owns session generation,
/// fresh preflight reads, single execution and uncertain outcomes.
class CrabLotStockingRepository {
  const CrabLotStockingRepository(this._apiClient);

  final ApiClient _apiClient;

  Future<List<CrabLotStockingTask>> fetchTasks({
    required HistoryIdentity identity,
    required String staffUserId,
  }) async {
    _requireIdentity(identity, staffUserId);
    final response = await _apiClient.get<dynamic>(
      ApiConstants.crabLotStockingTasks,
      options: _options(identity),
    );
    final data = _data(response);
    if (data is! List) {
      throw const FormatException('Invalid stocking task collection.');
    }
    final tasks = <CrabLotStockingTask>[];
    final lots = <String>{};
    final assignments = <String>{};
    for (final item in data) {
      final task = CrabLotStockingTask.fromJson(_object(item));
      if (!task.isAssignedStaff ||
          task.isResponsibleManager ||
          !_same(task.assignedStaffUserId, staffUserId) ||
          !lots.add(task.crabLotId.toLowerCase()) ||
          !assignments.add(task.assignmentId.toLowerCase())) {
        throw const FormatException('Invalid or duplicate stocking task.');
      }
      tasks.add(task);
    }
    return List.unmodifiable(tasks);
  }

  Future<CrabLotStockingDetails> fetchDetails({
    required HistoryIdentity identity,
    required String staffUserId,
    required String lotId,
    required String assignmentId,
  }) async {
    _requireIdentity(identity, staffUserId);
    _requireGuid(lotId);
    _requireGuid(assignmentId);
    final response = await _apiClient.get<dynamic>(
      ApiConstants.crabLotStockingDetails(lotId),
      options: _options(identity),
    );
    final details = CrabLotStockingDetails.fromJson(_object(_data(response)));
    _verifyDetails(details, staffUserId, lotId, assignmentId);
    return details;
  }

  /// Never retry a mutation on transport or parsing failure.
  Future<CrabLotStockingOperation> startStocking({
    required HistoryIdentity identity,
    required String staffUserId,
    required CrabLotStockingDetails currentDetails,
    required StartCrabLotStockingRequest request,
  }) async {
    _requireIdentity(identity, staffUserId);
    final lotId = currentDetails.crabLotId;
    final previous = currentDetails.assignment;
    _verifyDetails(currentDetails, staffUserId, lotId, previous.id);
    final error = CrabLotStockingValidator.validateStartRequest(lotId, request);
    if (error != null) {
      throw ArgumentError(error);
    }
    if (!CrabLotStockingValidator.canStart(currentDetails) ||
        request.expectedLotVersion != currentDetails.lotConcurrencyVersion ||
        request.expectedAssignmentVersion != previous.concurrencyVersion) {
      throw StateError('Stocking snapshot is not eligible for start.');
    }
    final response = await _apiClient.post<dynamic>(
      ApiConstants.crabLotStockingStart(lotId),
      data: request.toJson(),
      options: _options(identity),
    );
    final result = CrabLotStockingOperation.fromJson(_object(_data(response)));
    final assignment = result.assignment;
    final startedAt = assignment.startedAt;
    if (!_same(result.crabLotId, lotId) ||
        result.lotCode != currentDetails.lotCode ||
        !_same(assignment.id, previous.id) ||
        !_same(assignment.crabLotId, lotId) ||
        !_same(assignment.inspectionReportId, previous.inspectionReportId) ||
        !_same(assignment.assignedByUserId, previous.assignedByUserId) ||
        !_same(assignment.assignedStaffUserId, staffUserId) ||
        !_same(assignment.farmingAreaId, previous.farmingAreaId) ||
        assignment.targetQuantity != previous.targetQuantity ||
        assignment.notes != previous.notes ||
        !assignment.createdAt.isAtSameMomentAs(previous.createdAt) ||
        !assignment.assignedAt.isAtSameMomentAs(previous.assignedAt) ||
        !assignment.isInProgress ||
        result.lotStatus != 'Allocating' ||
        result.closedAt != null ||
        startedAt == null ||
        result.stockedAt?.isAtSameMomentAs(startedAt) != true ||
        assignment.updatedAt?.isAtSameMomentAs(startedAt) != true ||
        result.lotConcurrencyVersion != request.expectedLotVersion + 1 ||
        assignment.concurrencyVersion !=
            request.expectedAssignmentVersion + 1 ||
        !result.changed) {
      throw const FormatException('Unverified stocking start response.');
    }
    return result;
  }

  /// Candidate read only; the atomic registration endpoint revalidates eligibility.
  Future<List<RegistrationBoxCandidate>> fetchRegistrationBoxes({
    required HistoryIdentity identity,
    required String staffUserId,
    required CrabLotStockingDetails currentDetails,
    String? farmingRowId,
  }) async {
    _requireIdentity(identity, staffUserId);
    final a = currentDetails.assignment;
    _verifyDetails(currentDetails, staffUserId, currentDetails.crabLotId, a.id);
    if (!a.isInProgress || currentDetails.lotStatus != 'Allocating' || currentDetails.closedAt != null) throw StateError('Inactive registration.');
    if (farmingRowId != null) _requireGuid(farmingRowId);
    final response = await _apiClient.get<dynamic>(ApiConstants.availableBoxes,
      queryParameters: {'farmingAreaId': a.farmingAreaId, if (farmingRowId != null) 'farmingRowId': farmingRowId}, options: _options(identity));
    final data = _object(_data(response));
    final raw = data['emptyBoxes'];
    if (raw is! List || data['emptyBoxCount'] is! int || data['emptyBoxCount'] != raw.length) throw const FormatException('Invalid availability snapshot.');
    final ids = <String>{};
    final boxes = <RegistrationBoxCandidate>[];
    for (final item in raw) {
      final box = RegistrationBoxCandidate.fromJson(_object(item));
      if (!_same(box.farmingAreaId, a.farmingAreaId) || (farmingRowId != null && !_same(box.farmingRowId, farmingRowId)) || !ids.add(box.id.toLowerCase())) throw const FormatException('Invalid availability scope.');
      boxes.add(box);
    }
    return List.unmodifiable(boxes);
  }

  /// Caller must enforce a fresh reviewed snapshot and uncertain-outcome lock.
  Future<RegistrationResult> registerCrabs({
    required HistoryIdentity identity,
    required String staffUserId,
    required CrabLotStockingDetails currentDetails,
    required RegistrationRequest request,
  }) async {
    _requireIdentity(identity, staffUserId);
    final lotId = currentDetails.crabLotId;
    _verifyDetails(currentDetails, staffUserId, lotId, currentDetails.assignment.id);
    request.validate(currentDetails);
    final response = await _apiClient.post<dynamic>(ApiConstants.crabLotStockingRegister(lotId), data: request.toJson(), options: _options(identity));
    return RegistrationResult.fromJson(_object(_data(response)), currentDetails, request);
  }

  static void _verifyDetails(
    CrabLotStockingDetails details,
    String staffUserId,
    String lotId,
    String assignmentId,
  ) {
    final assignment = details.assignment;
    _requireGuid(lotId);
    _requireGuid(assignmentId);
    if (!_same(details.crabLotId, lotId) ||
        !_same(assignment.crabLotId, lotId) ||
        !_same(assignment.id, assignmentId) ||
        !_same(assignment.assignedStaffUserId, staffUserId) ||
        !details.isAssignedStaff ||
        details.isResponsibleManager) {
      throw const FormatException('Stocking detail identity mismatch.');
    }
  }

  static void _requireIdentity(HistoryIdentity identity, String staffUserId) {
    _requireGuid(staffUserId);
    if (!_same(identity.userId, staffUserId) ||
        identity.accessToken.trim().isEmpty ||
        identity.accessToken != identity.accessToken.trim()) {
      throw StateError('Invalid stocking identity.');
    }
  }

  static void _requireGuid(String value) {
    if (!CrabLotStockingValidator.isValidGuid(value)) {
      throw ArgumentError('Invalid stocking identifier.');
    }
  }

  static bool _same(String a, String b) => a.toLowerCase() == b.toLowerCase();

  static Options _options(HistoryIdentity identity) => Options(
    followRedirects: false,
    validateStatus: (status) => status == 200,
    headers: {'Authorization': 'Bearer ${identity.accessToken}'},
    extra: const {
      'skipAuthInterceptor': true,
      'skipTokenRefresh': true,
      'skipSensitiveLogging': true,
    },
  );

  static Object _data(Response<dynamic> response) {
    final envelope = response.data;
    if (response.statusCode != 200 ||
        envelope is! Map<String, dynamic> ||
        envelope['success'] != true ||
        envelope['data'] == null) {
      throw const FormatException('Invalid stocking response envelope.');
    }
    return envelope['data'] as Object;
  }

  static Map<String, dynamic> _object(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Invalid stocking response object.');
    }
    return value;
  }
}
