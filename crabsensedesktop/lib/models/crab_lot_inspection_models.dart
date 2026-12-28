// WF-01 STEP 04: canonical direct inspection contracts.
//
// Declared lot data and actual inspection data remain independent.
// Workflow transitions and accepted reports are backend-authoritative.

enum CrabLotInspectionResult {
  good('Good'),
  bad('Bad');

  const CrabLotInspectionResult(this.wireValue);

  final String wireValue;

  static CrabLotInspectionResult fromWire(String value) {
    switch (value) {
      case 'Good':
        return CrabLotInspectionResult.good;
      case 'Bad':
        return CrabLotInspectionResult.bad;
      default:
        throw const FormatException(
          'Unknown inspection result.',
        );
    }
  }
}

/// Exact payload for POST /api/crab-lots/{id}/inspections/direct.
class CreateDirectCrabLotInspectionRequest {
  CreateDirectCrabLotInspectionRequest({
    required this.actualQuantity,
    required this.actualDeadOnArrival,
    required this.result,
    this.healthyQuantity,
    this.weakQuantity,
    this.injuredQuantity,
    this.acceptedQuantity,
    this.conditionNotes,
    this.rejectionReason,
    List<String> evidenceUrls = const [],
  }) : evidenceUrls = List.unmodifiable(evidenceUrls);

  final int actualQuantity;
  final int actualDeadOnArrival;
  final int? healthyQuantity;
  final int? weakQuantity;
  final int? injuredQuantity;
  final int? acceptedQuantity;
  final CrabLotInspectionResult result;
  final String? conditionNotes;
  final String? rejectionReason;
  final List<String> evidenceUrls;

  int get actualLiveQuantity => actualQuantity - actualDeadOnArrival;

  Map<String, dynamic> toJson() {
    final notes = conditionNotes?.trim();
    final reason = rejectionReason?.trim();

    return {
      'actualQuantity': actualQuantity,
      'actualDeadOnArrival': actualDeadOnArrival,
      'result': result.wireValue,
      if (acceptedQuantity != null) ...{
        'healthyQuantity': healthyQuantity,
        'weakQuantity': weakQuantity,
        'injuredQuantity': injuredQuantity,
        'acceptedQuantity': acceptedQuantity,
      },
      if (notes != null && notes.isNotEmpty) 'conditionNotes': notes,
      if (reason != null && reason.isNotEmpty) 'rejectionReason': reason,
      'evidenceUrls': evidenceUrls.toList(growable: false),
    };
  }
}

/// Assignment data returned by GET inspection details.
class CrabLotInspectionAssignment {
  const CrabLotInspectionAssignment({
    required this.id,
    required this.crabLotId,
    required this.farmingAreaId,
    required this.responsibleManagerId,
    required this.inspectorUserId,
    required this.inspectionMode,
    required this.status,
    required this.assignedAt,
    required this.notes,
    required this.concurrencyVersion,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String crabLotId;
  final String? farmingAreaId;
  final String responsibleManagerId;
  final String inspectorUserId;
  final String inspectionMode;
  final String status;
  final DateTime assignedAt;
  final String? notes;
  final int concurrencyVersion;
  final DateTime createdAt;
  final DateTime? updatedAt;

  factory CrabLotInspectionAssignment.fromJson(
    Map<String, dynamic> json,
  ) {
    return CrabLotInspectionAssignment(
      id: _requiredString(json, 'id'),
      crabLotId: _requiredString(json, 'crabLotId'),
      farmingAreaId: _optionalString(json, 'farmingAreaId'),
      responsibleManagerId: _requiredString(json, 'responsibleManagerId'),
      inspectorUserId: _requiredString(json, 'inspectorUserId'),
      inspectionMode: _requiredString(json, 'inspectionMode'),
      status: _requiredString(json, 'status'),
      assignedAt: _requiredDate(json, 'assignedAt'),
      notes: _optionalString(json, 'notes'),
      concurrencyVersion: _requiredInt(json, 'concurrencyVersion'),
      createdAt: _requiredDate(json, 'createdAt'),
      updatedAt: _optionalDate(json, 'updatedAt'),
    );
  }
}

/// Read-only inspection report, including historical revisions.
class CrabLotInspectionReport {
  CrabLotInspectionReport({
    required this.id,
    required this.inspectionAssignmentId,
    required this.inspectorUserId,
    required this.revisionNumber,
    required this.declaredQuantity,
    required this.declaredDeadOnArrival,
    required this.actualQuantity,
    required this.actualDeadOnArrival,
    required this.actualLiveQuantity,
    this.healthyQuantity,
    this.weakQuantity,
    this.injuredQuantity,
    this.acceptedQuantity,
    required this.result,
    required this.conditionNotes,
    required this.rejectionReason,
    required List<String> evidenceUrls,
    required this.status,
    required this.inspectedAt,
    required this.submittedAt,
    required this.reviewedByUserId,
    required this.reviewedAt,
    required this.reviewNotes,
    required this.concurrencyVersion,
    required this.createdAt,
    required this.updatedAt,
  }) : evidenceUrls = List.unmodifiable(evidenceUrls);

  final String id;
  final String inspectionAssignmentId;
  final String inspectorUserId;
  final int revisionNumber;
  final int declaredQuantity;
  final int declaredDeadOnArrival;
  final int actualQuantity;
  final int actualDeadOnArrival;
  final int actualLiveQuantity;
  final int? healthyQuantity;
  final int? weakQuantity;
  final int? injuredQuantity;
  final int? acceptedQuantity;
  int get stockingQuantity => acceptedQuantity ??
      (result == CrabLotInspectionResult.good ? actualLiveQuantity : 0);
  final CrabLotInspectionResult result;
  final String? conditionNotes;
  final String? rejectionReason;
  final List<String> evidenceUrls;
  final String status;
  final DateTime inspectedAt;
  final DateTime submittedAt;
  final String? reviewedByUserId;
  final DateTime? reviewedAt;
  final String? reviewNotes;
  final int concurrencyVersion;
  final DateTime createdAt;
  final DateTime? updatedAt;

  bool get isAccepted => status == 'Accepted';

  factory CrabLotInspectionReport.fromJson(
    Map<String, dynamic> json,
  ) {
    final report = CrabLotInspectionReport(
      id: _requiredString(json, 'id'),
      inspectionAssignmentId: _requiredString(json, 'inspectionAssignmentId'),
      inspectorUserId: _requiredString(json, 'inspectorUserId'),
      revisionNumber: _requiredInt(json, 'revisionNumber'),
      declaredQuantity: _requiredInt(json, 'declaredQuantity'),
      declaredDeadOnArrival: _requiredInt(json, 'declaredDeadOnArrival'),
      actualQuantity: _requiredInt(json, 'actualQuantity'),
      actualDeadOnArrival: _requiredInt(json, 'actualDeadOnArrival'),
      actualLiveQuantity: _requiredInt(json, 'actualLiveQuantity'),
      healthyQuantity: json['healthyQuantity'] as int?,
      weakQuantity: json['weakQuantity'] as int?,
      injuredQuantity: json['injuredQuantity'] as int?,
      acceptedQuantity: json['acceptedQuantity'] as int?,
      result: CrabLotInspectionResult.fromWire(
        _requiredString(json, 'result'),
      ),
      conditionNotes: _optionalString(json, 'conditionNotes'),
      rejectionReason: _optionalString(json, 'rejectionReason'),
      evidenceUrls: _requiredStrings(json, 'evidenceUrls'),
      status: _requiredString(json, 'status'),
      inspectedAt: _requiredDate(json, 'inspectedAt'),
      submittedAt: _requiredDate(json, 'submittedAt'),
      reviewedByUserId: _optionalString(json, 'reviewedByUserId'),
      reviewedAt: _optionalDate(json, 'reviewedAt'),
      reviewNotes: _optionalString(json, 'reviewNotes'),
      concurrencyVersion: _requiredInt(json, 'concurrencyVersion'),
      createdAt: _requiredDate(json, 'createdAt'),
      updatedAt: _optionalDate(json, 'updatedAt'),
    );

    _verifyActualQuantities(
      report.actualQuantity,
      report.actualDeadOnArrival,
      report.actualLiveQuantity,
    );

    if (report.revisionNumber < 1) {
      throw const FormatException(
        'Invalid inspection revision.',
      );
    }

    return report;
  }
}

/// POST direct inspection response.
///
/// This is not the same contract as GET inspection details.
class CrabLotDirectInspectionResponse {
  CrabLotDirectInspectionResponse({
    required this.id,
    required this.crabLotId,
    required this.inspectionAssignmentId,
    required this.inspectionMode,
    required this.assignmentStatus,
    required this.reportStatus,
    required this.inspectorUserId,
    required this.responsibleManagerId,
    required this.revisionNumber,
    required this.declaredQuantity,
    required this.declaredDeadOnArrival,
    required this.actualQuantity,
    required this.actualDeadOnArrival,
    required this.actualLiveQuantity,
    required this.result,
    required this.conditionNotes,
    required this.rejectionReason,
    required List<String> evidenceUrls,
    required this.inspectedAt,
    required this.submittedAt,
    required this.reviewedByUserId,
    required this.reviewedAt,
    required this.crabLotStatus,
    this.acceptedQuantity,
  }) : evidenceUrls = List.unmodifiable(evidenceUrls);

  final String id;
  final String crabLotId;
  final String inspectionAssignmentId;
  final String inspectionMode;
  final String assignmentStatus;
  final String reportStatus;
  final String inspectorUserId;
  final String responsibleManagerId;
  final int revisionNumber;
  final int declaredQuantity;
  final int declaredDeadOnArrival;
  final int actualQuantity;
  final int actualDeadOnArrival;
  final int actualLiveQuantity;
  final CrabLotInspectionResult result;
  final String? conditionNotes;
  final String? rejectionReason;
  final List<String> evidenceUrls;
  final DateTime inspectedAt;
  final DateTime submittedAt;
  final String? reviewedByUserId;
  final DateTime? reviewedAt;
  final String crabLotStatus;
  final int? acceptedQuantity;

  bool get isAccepted => reportStatus == 'Accepted';

  factory CrabLotDirectInspectionResponse.fromJson(
    Map<String, dynamic> json,
  ) {
    final response = CrabLotDirectInspectionResponse(
      id: _requiredString(json, 'id'),
      crabLotId: _requiredString(json, 'crabLotId'),
      inspectionAssignmentId: _requiredString(json, 'inspectionAssignmentId'),
      inspectionMode: _requiredString(json, 'inspectionMode'),
      assignmentStatus: _requiredString(json, 'assignmentStatus'),
      reportStatus: _requiredString(json, 'reportStatus'),
      inspectorUserId: _requiredString(json, 'inspectorUserId'),
      responsibleManagerId: _requiredString(json, 'responsibleManagerId'),
      revisionNumber: _requiredInt(json, 'revisionNumber'),
      declaredQuantity: _requiredInt(json, 'declaredQuantity'),
      declaredDeadOnArrival: _requiredInt(json, 'declaredDeadOnArrival'),
      actualQuantity: _requiredInt(json, 'actualQuantity'),
      actualDeadOnArrival: _requiredInt(json, 'actualDeadOnArrival'),
      actualLiveQuantity: _requiredInt(json, 'actualLiveQuantity'),
      result: CrabLotInspectionResult.fromWire(
        _requiredString(json, 'result'),
      ),
      conditionNotes: _optionalString(json, 'conditionNotes'),
      rejectionReason: _optionalString(json, 'rejectionReason'),
      evidenceUrls: _requiredStrings(json, 'evidenceUrls'),
      inspectedAt: _requiredDate(json, 'inspectedAt'),
      submittedAt: _requiredDate(json, 'submittedAt'),
      reviewedByUserId: _optionalString(json, 'reviewedByUserId'),
      reviewedAt: _optionalDate(json, 'reviewedAt'),
      crabLotStatus: _requiredString(json, 'crabLotStatus'),
      acceptedQuantity: json['acceptedQuantity'] as int?,
    );

    _verifyActualQuantities(
      response.actualQuantity,
      response.actualDeadOnArrival,
      response.actualLiveQuantity,
    );

    if (response.revisionNumber < 1) {
      throw const FormatException(
        'Invalid inspection revision.',
      );
    }

    return response;
  }
}

/// GET /api/crab-lots/{id}/inspections.
///
/// Missing nullable assignment/latestReport keys are permitted.
/// Missing required data must never imply an empty inspection.
class CrabLotInspectionDetails {
  CrabLotInspectionDetails({
    required this.crabLotId,
    required this.lotCode,
    required this.crabLotStatus,
    required this.declaredQuantity,
    required this.declaredDeadOnArrival,
    required this.assignment,
    required this.latestReport,
    required List<CrabLotInspectionReport> reports,
    required this.crabLotConcurrencyVersion,
  }) : reports = List.unmodifiable(reports);

  final String crabLotId;
  final String lotCode;
  final String crabLotStatus;
  final int declaredQuantity;
  final int declaredDeadOnArrival;
  final CrabLotInspectionAssignment? assignment;
  final CrabLotInspectionReport? latestReport;
  final List<CrabLotInspectionReport> reports;
  final int crabLotConcurrencyVersion;

  bool get hasAssignment => assignment != null;

  bool get hasReports => latestReport != null || reports.isNotEmpty;

  bool get isEmpty => !hasAssignment && !hasReports;

  factory CrabLotInspectionDetails.fromJson(
    Map<String, dynamic> json,
  ) {
    final assignmentJson = _optionalObject(json, 'assignment');
    final latestJson = _optionalObject(json, 'latestReport');
    final rawReports = json['reports'];

    if (rawReports is! List) {
      throw const FormatException(
        'Missing inspection reports list.',
      );
    }

    final reports = rawReports.map((item) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException(
          'Invalid inspection report object.',
        );
      }

      return CrabLotInspectionReport.fromJson(item);
    }).toList(growable: false);

    final details = CrabLotInspectionDetails(
      crabLotId: _requiredString(json, 'crabLotId'),
      lotCode: _requiredString(json, 'lotCode'),
      crabLotStatus: _requiredString(json, 'crabLotStatus'),
      declaredQuantity: _requiredInt(json, 'declaredQuantity'),
      declaredDeadOnArrival: _requiredInt(json, 'declaredDeadOnArrival'),
      assignment: assignmentJson == null
          ? null
          : CrabLotInspectionAssignment.fromJson(assignmentJson),
      latestReport: latestJson == null
          ? null
          : CrabLotInspectionReport.fromJson(latestJson),
      reports: reports,
      crabLotConcurrencyVersion:
          _requiredInt(json, 'crabLotConcurrencyVersion'),
    );

    final assignment = details.assignment;

    if (assignment != null && assignment.crabLotId != details.crabLotId) {
      throw const FormatException(
        'Inspection assignment lot mismatch.',
      );
    }

    if (assignment == null && details.hasReports) {
      throw const FormatException(
        'Inspection report without assignment.',
      );
    }

    if (assignment != null) {
      final latest = details.latestReport;

      if (latest != null && latest.inspectionAssignmentId != assignment.id) {
        throw const FormatException(
          'Latest report assignment mismatch.',
        );
      }

      if (details.reports.any(
        (report) => report.inspectionAssignmentId != assignment.id,
      )) {
        throw const FormatException(
          'Inspection report assignment mismatch.',
        );
      }
    }

    return details;
  }
}

String _requiredString(
  Map<String, dynamic> json,
  String key,
) {
  final value = json[key];

  if (value is! String || value.trim().isEmpty) {
    throw FormatException('Missing or invalid $key.');
  }

  return value;
}

String? _optionalString(
  Map<String, dynamic> json,
  String key,
) {
  final value = json[key];

  if (value == null) return null;

  if (value is! String) {
    throw FormatException('Invalid $key.');
  }

  return value;
}

int _requiredInt(
  Map<String, dynamic> json,
  String key,
) {
  final value = json[key];

  if (value is! int || value < 0) {
    throw FormatException('Missing or invalid $key.');
  }

  return value;
}

DateTime _requiredDate(
  Map<String, dynamic> json,
  String key,
) {
  final raw = _requiredString(json, key);
  final parsed = DateTime.tryParse(raw);

  if (parsed == null) {
    throw FormatException('Invalid $key.');
  }

  return parsed;
}

DateTime? _optionalDate(
  Map<String, dynamic> json,
  String key,
) {
  if (json[key] == null) return null;
  return _requiredDate(json, key);
}

List<String> _requiredStrings(
  Map<String, dynamic> json,
  String key,
) {
  final raw = json[key];

  if (raw is! List || raw.any((item) => item is! String)) {
    throw FormatException('Missing or invalid $key.');
  }

  return List<String>.unmodifiable(raw.cast<String>());
}

Map<String, dynamic>? _optionalObject(
  Map<String, dynamic> json,
  String key,
) {
  final raw = json[key];

  if (raw == null) return null;

  if (raw is! Map<String, dynamic>) {
    throw FormatException('Invalid $key.');
  }

  return raw;
}

void _verifyActualQuantities(
  int quantity,
  int deadOnArrival,
  int liveQuantity,
) {
  if (quantity < 1 ||
      quantity > 2147483647 ||
      deadOnArrival < 0 ||
      deadOnArrival > quantity ||
      liveQuantity != quantity - deadOnArrival) {
    throw const FormatException(
      'Inconsistent actual inspection quantities.',
    );
  }
}

/// Exact payload for POST /api/crab-lots/{id}/inspections/assign.
///
/// Manager identity and farming area are resolved by the backend.
class AssignCrabLotInspectionRequest {
  const AssignCrabLotInspectionRequest({
    required this.staffUserId,
    this.notes,
  });

  final String staffUserId;
  final String? notes;

  Map<String, dynamic> toJson() {
    final normalizedNotes = notes?.trim();

    return {
      'staffUserId': staffUserId,
      if (normalizedNotes != null && normalizedNotes.isNotEmpty)
        'notes': normalizedNotes,
    };
  }
}

enum CrabLotInspectionReviewAction {
  accept('Accept'),
  requestChanges('RequestChanges');

  const CrabLotInspectionReviewAction(this.wireValue);

  final String wireValue;
}

/// Exact payload for reviewing the latest submitted Staff report.
///
/// Lot ID and report ID belong to the route, not the request body.
/// The backend owns authorization and workflow transitions.
class ReviewCrabLotInspectionReportRequest {
  const ReviewCrabLotInspectionReportRequest({
    required this.expectedReportVersion,
    this.action = CrabLotInspectionReviewAction.accept,
    this.reviewNotes,
  });

  final CrabLotInspectionReviewAction action;
  final int expectedReportVersion;
  final String? reviewNotes;

  Map<String, dynamic> toJson() {
    final normalizedNotes = reviewNotes?.trim();

    return {
      'action': action.wireValue,
      'expectedReportVersion': expectedReportVersion,
      if (normalizedNotes != null && normalizedNotes.isNotEmpty)
        'reviewNotes': normalizedNotes,
    };
  }
}
