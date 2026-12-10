import 'package:dio/dio.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_client.dart';
import '../../water_quality/data/repositories/scoped_history_service.dart';
import '../domain/models/crab_lot_inspection_models.dart';
import '../domain/validators/crab_lot_inspection_validator.dart';

/// Online-only repository for WF-01 Staff inspection.
///
/// Authentication is supplied by the existing ApiClient.
/// The caller owns authenticated session isolation and UI state.
class CrabLotInspectionRepository {
  const CrabLotInspectionRepository(this._apiClient);

  final ApiClient _apiClient;

  Future<List<CrabLotInspectionTask>> fetchTasks({
    required String staffUserId,
  }) async {
    _requireGuid(staffUserId, 'staffUserId');

    final response = await _apiClient.get<dynamic>(
      ApiConstants.crabLotInspectionTasks,
      options: _readOptions(),
    );

    final data = _requireSuccessfulData(response);

    if (data is! List) {
      throw const FormatException('Invalid Staff inspection task collection.');
    }

    final tasks = <CrabLotInspectionTask>[];
    final assignmentIds = <String>{};
    final lotIds = <String>{};

    for (final item in data) {
      final task = CrabLotInspectionTask.fromJson(_requireObject(item));

      if (!task.isStaffInspection ||
          !_sameId(task.inspectorUserId, staffUserId)) {
        throw const FormatException('Staff inspection task identity mismatch.');
      }

      if (!assignmentIds.add(task.inspectionAssignmentId.toLowerCase()) ||
          !lotIds.add(task.crabLotId.toLowerCase())) {
        throw const FormatException('Duplicate Staff inspection task.');
      }

      tasks.add(task);
    }

    return List<CrabLotInspectionTask>.unmodifiable(tasks);
  }

  Future<CrabLotInspectionDetails> fetchDetails({
    required String lotId,
    required String staffUserId,
    required String assignmentId,
    HistoryIdentity? identity,
  }) async {
    _requireGuid(lotId, 'lotId');
    _requireGuid(staffUserId, 'staffUserId');
    _requireGuid(assignmentId, 'assignmentId');

    if (identity != null &&
        (!_sameId(identity.userId, staffUserId) ||
            identity.accessToken.trim().isEmpty)) {
      throw StateError('Invalid inspection read identity.');
    }

    final response = await _apiClient.get<dynamic>(
      ApiConstants.crabLotInspectionDetails(lotId),
      options: identity == null ? _readOptions() : _pinnedOptions(identity),
    );

    final details = CrabLotInspectionDetails.fromJson(
      _requireObject(_requireSuccessfulData(response)),
    );

    _verifyStaffDetails(
      details,
      lotId: lotId,
      staffUserId: staffUserId,
      assignmentId: assignmentId,
    );

    return details;
  }

  /// Submits an initial or corrected report using an authoritative snapshot.
  ///
  /// A successful submission leaves the lot Pending and report Submitted.
  /// The caller must refresh the details and task list after confirmation.
  /// A transport/parsing failure must not be treated as proof of rollback.
  Future<CrabLotInspectionDetails> submitReport({
    required HistoryIdentity identity,
    required String staffUserId,
    required CrabLotInspectionDetails currentDetails,
    required SubmitCrabLotInspectionReportRequest request,
  }) async {
    _requireGuid(staffUserId, 'staffUserId');

    if (!_sameId(identity.userId, staffUserId) ||
        identity.accessToken.trim().isEmpty) {
      throw StateError('Invalid inspection submission identity.');
    }
    _requireGuid(currentDetails.crabLotId, 'lotId');

    final currentAssignment = currentDetails.assignment;
    final previousReport = currentDetails.latestReport;
    final isCorrection = currentDetails.canSubmitCorrection;

    if (currentAssignment == null) {
      throw StateError('Inspection assignment is required.');
    }

    _verifyStaffDetails(
      currentDetails,
      lotId: currentDetails.crabLotId,
      staffUserId: staffUserId,
      assignmentId: currentAssignment.id,
    );

    if (!currentDetails.canSubmitReport ||
        (isCorrection && request.previousReportId != previousReport?.id) ||
        (!isCorrection && request.previousReportId != null) ||
        request.expectedAssignmentVersion !=
            currentAssignment.concurrencyVersion) {
      throw StateError('Inspection submission snapshot is not eligible.');
    }

    final validationError =
        CrabLotInspectionValidator.validateSubmissionRequest(request);

    if (validationError != null) {
      throw ArgumentError(validationError);
    }

    // Keep version arithmetic within the exact JSON integer range
    // supported by both native and hosted Web previews.
    if (request.expectedAssignmentVersion >= 9007199254740991) {
      throw ArgumentError('Unsupported assignment version.');
    }

    final response = await _apiClient.post<dynamic>(
      ApiConstants.crabLotInspectionReports(currentDetails.crabLotId),
      data: request.toJson(),
      options: _pinnedOptions(identity),
    );

    final details = CrabLotInspectionDetails.fromJson(
      _requireObject(_requireSuccessfulData(response)),
    );

    final assignment = _verifyStaffDetails(
      details,
      lotId: currentDetails.crabLotId,
      staffUserId: staffUserId,
      assignmentId: currentAssignment.id,
    );

    final report = details.latestReport;

    if (!assignment.isAssigned ||
        details.crabLotStatus != 'Pending' ||
        assignment.concurrencyVersion !=
            request.expectedAssignmentVersion + 1 ||
        !_sameId(
          assignment.responsibleManagerId,
          currentAssignment.responsibleManagerId,
        ) ||
        assignment.farmingAreaId?.toLowerCase() !=
            currentAssignment.farmingAreaId?.toLowerCase() ||
        details.declaredQuantity != currentDetails.declaredQuantity ||
        details.declaredDeadOnArrival != currentDetails.declaredDeadOnArrival ||
        report == null ||
        !report.isSubmitted ||
        report.revisionNumber !=
            (isCorrection ? previousReport!.revisionNumber + 1 : 1) ||
        report.concurrencyVersion != 0 ||
        report.declaredQuantity != currentDetails.declaredQuantity ||
        report.declaredDeadOnArrival != currentDetails.declaredDeadOnArrival ||
        report.actualQuantity != request.actualQuantity ||
        report.actualDeadOnArrival != request.actualDeadOnArrival ||
        report.actualLiveQuantity != request.actualLiveQuantity ||
        report.result != request.result ||
        report.reviewedByUserId != null ||
        report.reviewedAt != null ||
        report.evidenceUrls.isNotEmpty ||
        details.reports.where((item) => item.id == report.id).length != 1) {
      throw const FormatException(
        'Unverified Staff inspection submission response.',
      );
    }

    return details;
  }

  /// Preserve the verified bearer across asynchronous interceptor dispatch.
  ///
  /// Backend authorization remains authoritative.
  static Options _pinnedOptions(HistoryIdentity identity) => Options(
    followRedirects: false,
    validateStatus: (status) => status == 200,
    headers: {'Authorization': 'Bearer ${identity.accessToken}'},
    extra: const {
      'skipAuthInterceptor': true,
      'skipTokenRefresh': true,
      'skipSensitiveLogging': true,
    },
  );

  static Options _readOptions() => Options(
    followRedirects: false,
    extra: const {'skipSensitiveLogging': true},
  );

  static Object _requireSuccessfulData(Response<dynamic> response) {
    if (response.statusCode != 200) {
      throw const FormatException('Unexpected Staff inspection HTTP status.');
    }

    final envelope = response.data;

    if (envelope is! Map<String, dynamic> ||
        envelope['success'] != true ||
        envelope['data'] == null) {
      throw const FormatException(
        'Invalid Staff inspection response envelope.',
      );
    }

    return envelope['data'] as Object;
  }

  static Map<String, dynamic> _requireObject(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Invalid Staff inspection response object.');
    }

    return value;
  }

  static CrabLotInspectionAssignment _verifyStaffDetails(
    CrabLotInspectionDetails details, {
    required String lotId,
    required String staffUserId,
    required String assignmentId,
  }) {
    final assignment = details.assignment;

    if (!_sameId(details.crabLotId, lotId) ||
        assignment == null ||
        !assignment.isStaffInspection ||
        !_sameId(assignment.id, assignmentId) ||
        !_sameId(assignment.crabLotId, lotId) ||
        !_sameId(assignment.inspectorUserId, staffUserId)) {
      throw const FormatException('Staff inspection detail identity mismatch.');
    }

    // Staff responses expose the latest report only.
    final latest = details.latestReport;

    if (latest == null) {
      if (details.reports.isNotEmpty) {
        throw const FormatException(
          'Unexpected Staff inspection report history.',
        );
      }
    } else {
      if (details.reports.length != 1 ||
          !_sameId(latest.inspectorUserId, staffUserId) ||
          latest.evidenceUrls.isNotEmpty ||
          details.reports.any((report) => report.evidenceUrls.isNotEmpty)) {
        throw const FormatException(
          'Unexpected Staff inspection report scope.',
        );
      }
    }

    return assignment;
  }

  static bool _sameId(String first, String second) =>
      first.toLowerCase() == second.toLowerCase();

  static void _requireGuid(String value, String name) {
    final guid = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
      r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    );

    if (!guid.hasMatch(value) ||
        value == '00000000-0000-0000-0000-000000000000') {
      throw ArgumentError('Invalid $name.');
    }
  }
}
