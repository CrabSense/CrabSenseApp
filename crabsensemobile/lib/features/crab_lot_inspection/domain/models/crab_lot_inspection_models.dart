/// WF-01 STEP 05: online Staff inspection contracts.
///
/// These models are independent of recurring scheduled tasks
/// and the existing per-crab Manual Inspection workflow.

enum CrabLotInspectionResult {
  good('Good'),
  bad('Bad');

  const CrabLotInspectionResult(this.wireValue);

  final String wireValue;

  static CrabLotInspectionResult fromWire(String value) {
    return switch (value) {
      'Good' => CrabLotInspectionResult.good,
      'Bad' => CrabLotInspectionResult.bad,
      _ => throw const FormatException('Invalid inspection result.'),
    };
  }
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String || value.trim().isEmpty) {
    throw FormatException('Invalid $key.');
  }
  return value;
}

String? _optionalString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) {
    return null;
  }
  if (value is! String) {
    throw FormatException('Invalid $key.');
  }
  return value;
}

String _requiredId(Map<String, dynamic> json, String key) {
  final value = _requiredString(json, key);
  final guid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );
  if (!guid.hasMatch(value) ||
      value == '00000000-0000-0000-0000-000000000000') {
    throw FormatException('Invalid $key.');
  }
  return value;
}

String? _optionalId(Map<String, dynamic> json, String key) {
  return json[key] == null ? null : _requiredId(json, key);
}

int _requiredInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! int || value < 0) {
    throw FormatException('Invalid $key.');
  }
  return value;
}

int? _optionalInt(Map<String, dynamic> json, String key) {
  return json[key] == null ? null : _requiredInt(json, key);
}

DateTime _requiredDate(Map<String, dynamic> json, String key) {
  final value = DateTime.tryParse(_requiredString(json, key));
  if (value == null) {
    throw FormatException('Invalid $key.');
  }
  return value;
}

DateTime? _optionalDate(Map<String, dynamic> json, String key) {
  return json[key] == null ? null : _requiredDate(json, key);
}

Map<String, dynamic> _object(Object? value, String key) {
  if (value is! Map<String, dynamic>) {
    throw FormatException('Invalid $key.');
  }
  return value;
}

String _knownValue(Map<String, dynamic> json, String key, Set<String> allowed) {
  final value = _requiredString(json, key);
  if (!allowed.contains(value)) {
    throw FormatException('Unsupported $key.');
  }
  return value;
}

const _inspectionModes = {'SelfInspection', 'StaffInspection'};
const _assignmentStatuses = {'Assigned', 'Completed'};
const _reportStatuses = {'Submitted', 'Accepted', 'ChangesRequested'};
const _lotStatuses = {
  'Pending',
    'PendingInspection',
    'Inspecting',
    'PendingStocking',
  'Allocating',
  'PendingApproval',
  'Completed',
  'Cancelled',
  'InProgress',
};

void _verifyQuantities(int quantity, int doa) {
  if (quantity <= 0 || quantity > 2147483647 || doa > quantity) {
    throw const FormatException('Invalid inspection quantities.');
  }
}

bool _sameId(String first, String second) =>
    first.toLowerCase() == second.toLowerCase();

class CrabLotInspectionTask {
  CrabLotInspectionTask.fromJson(Map<String, dynamic> json)
    : inspectionAssignmentId = _requiredId(json, 'inspectionAssignmentId'),
      crabLotId = _requiredId(json, 'crabLotId'),
      lotCode = _requiredString(json, 'lotCode'),
      crabLotStatus = _knownValue(json, 'crabLotStatus', _lotStatuses),
      farmingAreaId = _optionalId(json, 'farmingAreaId'),
      responsibleManagerId = _requiredId(json, 'responsibleManagerId'),
      inspectorUserId = _requiredId(json, 'inspectorUserId'),
      inspectionMode = _knownValue(json, 'inspectionMode', _inspectionModes),
      assignmentStatus = _knownValue(
        json,
        'assignmentStatus',
        _assignmentStatuses,
      ),
      assignedAt = _requiredDate(json, 'assignedAt'),
      declaredQuantity = _requiredInt(json, 'declaredQuantity'),
      declaredDeadOnArrival = _requiredInt(json, 'declaredDeadOnArrival'),
      latestReportId = _optionalId(json, 'latestReportId'),
      latestRevisionNumber = _optionalInt(json, 'latestRevisionNumber'),
      latestReportStatus = json['latestReportStatus'] == null
          ? null
          : _knownValue(json, 'latestReportStatus', _reportStatuses),
      assignmentConcurrencyVersion = _requiredInt(
        json,
        'assignmentConcurrencyVersion',
      ),
      latestReportConcurrencyVersion = _optionalInt(
        json,
        'latestReportConcurrencyVersion',
      ),
      crabLotConcurrencyVersion = _requiredInt(
        json,
        'crabLotConcurrencyVersion',
      ) {
    _verifyQuantities(declaredQuantity, declaredDeadOnArrival);

    final reportFields = [
      latestReportId,
      latestRevisionNumber,
      latestReportStatus,
      latestReportConcurrencyVersion,
    ];

    final present = reportFields.where((value) => value != null).length;

    if ((present != 0 && present != reportFields.length) ||
        (latestRevisionNumber != null && latestRevisionNumber! < 1)) {
      throw const FormatException('Inconsistent latest report metadata.');
    }
  }

  final String inspectionAssignmentId;
  final String crabLotId;
  final String lotCode;
  final String crabLotStatus;
  final String? farmingAreaId;
  final String responsibleManagerId;
  final String inspectorUserId;
  final String inspectionMode;
  final String assignmentStatus;
  final DateTime assignedAt;
  final int declaredQuantity;
  final int declaredDeadOnArrival;
  final String? latestReportId;
  final int? latestRevisionNumber;
  final String? latestReportStatus;
  final int assignmentConcurrencyVersion;
  final int? latestReportConcurrencyVersion;
  final int crabLotConcurrencyVersion;

  bool get isStaffInspection => inspectionMode == 'StaffInspection';

  bool get canSubmitInitialReport =>
      isStaffInspection &&
      assignmentStatus == 'Assigned' &&
      const {'Pending', 'PendingInspection', 'Inspecting'}.contains(crabLotStatus) &&
      latestReportId == null;

  bool get canSubmitCorrection =>
      isStaffInspection &&
      assignmentStatus == 'Assigned' &&
      const {'Pending', 'PendingInspection', 'Inspecting'}.contains(crabLotStatus) &&
      latestReportId != null &&
      latestReportStatus == 'ChangesRequested';

  bool get canSubmitReport => canSubmitInitialReport || canSubmitCorrection;
}

class CrabLotInspectionAssignment {
  CrabLotInspectionAssignment.fromJson(Map<String, dynamic> json)
    : id = _requiredId(json, 'id'),
      crabLotId = _requiredId(json, 'crabLotId'),
      farmingAreaId = _optionalId(json, 'farmingAreaId'),
      responsibleManagerId = _requiredId(json, 'responsibleManagerId'),
      inspectorUserId = _requiredId(json, 'inspectorUserId'),
      inspectionMode = _knownValue(json, 'inspectionMode', _inspectionModes),
      status = _knownValue(json, 'status', _assignmentStatuses),
      assignedAt = _requiredDate(json, 'assignedAt'),
      notes = _optionalString(json, 'notes'),
      concurrencyVersion = _requiredInt(json, 'concurrencyVersion'),
      createdAt = _requiredDate(json, 'createdAt'),
      updatedAt = _optionalDate(json, 'updatedAt');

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

  bool get isStaffInspection => inspectionMode == 'StaffInspection';
  bool get isAssigned => status == 'Assigned';
  bool get isCompleted => status == 'Completed';
}

class CrabLotInspectionReport {
  CrabLotInspectionReport.fromJson(Map<String, dynamic> json)
    : id = _requiredId(json, 'id'),
      inspectionAssignmentId = _requiredId(json, 'inspectionAssignmentId'),
      inspectorUserId = _requiredId(json, 'inspectorUserId'),
      revisionNumber = _requiredInt(json, 'revisionNumber'),
      declaredQuantity = _requiredInt(json, 'declaredQuantity'),
      declaredDeadOnArrival = _requiredInt(json, 'declaredDeadOnArrival'),
      actualQuantity = _requiredInt(json, 'actualQuantity'),
      actualDeadOnArrival = _requiredInt(json, 'actualDeadOnArrival'),
      actualLiveQuantity = _requiredInt(json, 'actualLiveQuantity'),
      result = CrabLotInspectionResult.fromWire(
        _requiredString(json, 'result'),
      ),
      conditionNotes = _optionalString(json, 'conditionNotes'),
      rejectionReason = _optionalString(json, 'rejectionReason'),
      evidenceUrls = _readEvidence(json['evidenceUrls']),
      status = _knownValue(json, 'status', _reportStatuses),
      inspectedAt = _requiredDate(json, 'inspectedAt'),
      submittedAt = _requiredDate(json, 'submittedAt'),
      reviewedByUserId = _optionalId(json, 'reviewedByUserId'),
      reviewedAt = _optionalDate(json, 'reviewedAt'),
      reviewNotes = _optionalString(json, 'reviewNotes'),
      concurrencyVersion = _requiredInt(json, 'concurrencyVersion'),
      createdAt = _requiredDate(json, 'createdAt'),
      updatedAt = _optionalDate(json, 'updatedAt') {
    _verifyQuantities(declaredQuantity, declaredDeadOnArrival);
    _verifyQuantities(actualQuantity, actualDeadOnArrival);

    if (revisionNumber < 1 ||
        actualLiveQuantity != actualQuantity - actualDeadOnArrival ||
        (result == CrabLotInspectionResult.good && actualLiveQuantity == 0)) {
      throw const FormatException('Inconsistent inspection report.');
    }
  }

  static List<String> _readEvidence(Object? value) {
    if (value is! List || value.any((item) => item is! String)) {
      throw const FormatException('Invalid evidence URLs.');
    }
    return List<String>.unmodifiable(value.cast<String>());
  }

  final String id;
  final String inspectionAssignmentId;
  final String inspectorUserId;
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
  final String status;
  final DateTime inspectedAt;
  final DateTime submittedAt;
  final String? reviewedByUserId;
  final DateTime? reviewedAt;
  final String? reviewNotes;
  final int concurrencyVersion;
  final DateTime createdAt;
  final DateTime? updatedAt;

  bool get isSubmitted => status == 'Submitted';
  bool get isAccepted => status == 'Accepted';
  bool get isChangesRequested => status == 'ChangesRequested';
}

class CrabLotInspectionDetails {
  CrabLotInspectionDetails.fromJson(Map<String, dynamic> json)
    : crabLotId = _requiredId(json, 'crabLotId'),
      lotCode = _requiredString(json, 'lotCode'),
      crabLotStatus = _knownValue(json, 'crabLotStatus', _lotStatuses),
      declaredQuantity = _requiredInt(json, 'declaredQuantity'),
      declaredDeadOnArrival = _requiredInt(json, 'declaredDeadOnArrival'),
      assignment = json['assignment'] == null
          ? null
          : CrabLotInspectionAssignment.fromJson(
              _object(json['assignment'], 'assignment'),
            ),
      latestReport = json['latestReport'] == null
          ? null
          : CrabLotInspectionReport.fromJson(
              _object(json['latestReport'], 'latestReport'),
            ),
      reports = _readReports(json['reports']),
      crabLotConcurrencyVersion = _requiredInt(
        json,
        'crabLotConcurrencyVersion',
      ) {
    _verifyQuantities(declaredQuantity, declaredDeadOnArrival);

    final currentAssignment = assignment;
    final latest = latestReport;

    if (currentAssignment == null) {
      if (latest != null || reports.isNotEmpty) {
        throw const FormatException('Reports without assignment.');
      }
      return;
    }

    if (!_sameId(currentAssignment.crabLotId, crabLotId)) {
      throw const FormatException('Assignment lot mismatch.');
    }

    final reportIds = <String>{};

    for (final report in reports) {
      if (!_sameId(report.inspectionAssignmentId, currentAssignment.id) ||
          !reportIds.add(report.id.toLowerCase())) {
        throw const FormatException('Inconsistent report collection.');
      }
    }

    if (latest == null && reports.isNotEmpty) {
      throw const FormatException('Missing latest report.');
    }

    if (latest != null) {
      if (!_sameId(latest.inspectionAssignmentId, currentAssignment.id) ||
          !_sameId(latest.inspectorUserId, currentAssignment.inspectorUserId)) {
        throw const FormatException('Latest report identity mismatch.');
      }

      final matching = reports
          .where((report) => _sameId(report.id, latest.id))
          .toList(growable: false);

      if (matching.length != 1 ||
          matching.single.revisionNumber != latest.revisionNumber ||
          matching.single.concurrencyVersion != latest.concurrencyVersion ||
          matching.single.status != latest.status ||
          matching.single.result != latest.result) {
        throw const FormatException('Inconsistent latest report.');
      }
    }
  }

  static List<CrabLotInspectionReport> _readReports(Object? value) {
    if (value is! List) {
      throw const FormatException('Invalid inspection report list.');
    }

    return List<CrabLotInspectionReport>.unmodifiable(
      value.map(
        (item) => CrabLotInspectionReport.fromJson(_object(item, 'report')),
      ),
    );
  }

  final String crabLotId;
  final String lotCode;
  final String crabLotStatus;
  final int declaredQuantity;
  final int declaredDeadOnArrival;
  final CrabLotInspectionAssignment? assignment;
  final CrabLotInspectionReport? latestReport;
  final List<CrabLotInspectionReport> reports;
  final int crabLotConcurrencyVersion;

  bool get canSubmitInitialReport =>
      assignment?.isStaffInspection == true &&
      assignment?.isAssigned == true &&
      const {'Pending', 'PendingInspection', 'Inspecting'}.contains(crabLotStatus) &&
      latestReport == null &&
      reports.isEmpty;

  bool get canSubmitCorrection =>
      assignment?.isStaffInspection == true &&
      assignment?.isAssigned == true &&
      const {'Pending', 'PendingInspection', 'Inspecting'}.contains(crabLotStatus) &&
      latestReport?.isChangesRequested == true;

  bool get canSubmitReport => canSubmitInitialReport || canSubmitCorrection;
}

class SubmitCrabLotInspectionReportRequest {
  const SubmitCrabLotInspectionReportRequest({
    required this.actualQuantity,
    required this.actualDeadOnArrival,
    required this.result,
    required this.expectedAssignmentVersion,
    this.previousReportId,
    this.conditionNotes,
    this.rejectionReason,
  });

  final int actualQuantity;
  final int actualDeadOnArrival;
  final CrabLotInspectionResult result;
  final int expectedAssignmentVersion;
  final String? previousReportId;
  final String? conditionNotes;
  final String? rejectionReason;

  int get actualLiveQuantity => actualQuantity - actualDeadOnArrival;

  Map<String, dynamic> toJson() {
    final notes = conditionNotes?.trim();
    final reason = rejectionReason?.trim();

    return {
      'actualQuantity': actualQuantity,
      'actualDeadOnArrival': actualDeadOnArrival,
      'result': result.wireValue,
      'expectedAssignmentVersion': expectedAssignmentVersion,
      if (previousReportId != null) 'previousReportId': previousReportId,
      if (notes != null && notes.isNotEmpty) 'conditionNotes': notes,
      if (reason != null && reason.isNotEmpty) 'rejectionReason': reason,
      'evidenceUrls': const <String>[],
    };
  }
}
