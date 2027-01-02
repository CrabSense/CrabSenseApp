// WF-01 STEP 06: Canonical stocking contracts.
//
// Stocking assignment is independent of inspection assignment.
// All persisted identities, versions and lifecycle timestamps
// are backend-authoritative.
//
// Capacity is a point-in-time observation, never a reservation.

import 'dart:typed_data';

class StockingRegistrationPhoto {
  StockingRegistrationPhoto(String name, this.bytes) {
    if (bytes.length > 10 * 1024 * 1024) {
      throw const FormatException('Ảnh vượt quá 10 MB.');
    }
    subtype = _detectSubtype(bytes);
    final stem = name.replaceFirst(RegExp(r'\.[^.]*$'), '');
    filename = '${stem.isEmpty ? 'image' : stem}.$subtype';
  }

  final Uint8List bytes;
  late final String subtype;
  late final String filename;

  static String _detectSubtype(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff) {
      return 'jpeg';
    }
    const png = [137, 80, 78, 71, 13, 10, 26, 10];
    if (bytes.length >= png.length &&
        List.generate(png.length, (index) => bytes[index] == png[index]).every((matches) => matches)) {
      return 'png';
    }
    if (bytes.length >= 12 &&
        String.fromCharCodes(bytes.take(4)) == 'RIFF' &&
        String.fromCharCodes(bytes.skip(8).take(4)) == 'WEBP') {
      return 'webp';
    }
    throw const FormatException('Chỉ hỗ trợ ảnh JPG, PNG hoặc WebP.');
  }
}

abstract final class CrabLotStockingLimits {
  static const int maxQuantity = 2147483647;
  static const int maxLotVersion = 4294967295;
  static const int maxSafeAssignmentVersion = 9007199254740991;
  static const int maxNotesLength = 1000;
}

enum CrabLotStockingAssignmentStatus {
  assigned('Assigned'),
  inProgress('InProgress'),
  summarySubmitted('SummarySubmitted'),
  completed('Completed');

  const CrabLotStockingAssignmentStatus(this.wireValue);

  final String wireValue;

  static CrabLotStockingAssignmentStatus fromWire(String value) {
    for (final status in values) {
      if (status.wireValue == value) {
        return status;
      }
    }

    throw const FormatException(
      'Unknown stocking assignment status.',
    );
  }
}

/// Exact request for POST /api/crab-lots/{id}/stocking/assign.
///
/// Target quantity, Manager identity and timestamps are not
/// supplied by the client.
class AssignCrabLotStockingRequest {
  const AssignCrabLotStockingRequest({
    required this.staffUserId,
    this.staffUserIds,
    required this.farmingAreaId,
    required this.expectedLotVersion,
    this.notes,
  });

  final String staffUserId;
  final List<String>? staffUserIds;
  final String farmingAreaId;
  final int expectedLotVersion;
  final String? notes;

  Map<String, dynamic> toJson() {
    final normalizedNotes = notes?.trim();

    return {
      'staffUserId': staffUserId,
      if (staffUserIds != null) 'staffUserIds': staffUserIds,
      'farmingAreaId': farmingAreaId,
      'expectedLotVersion': expectedLotVersion,
      if (normalizedNotes != null && normalizedNotes.isNotEmpty)
        'notes': normalizedNotes,
    };
  }
}

/// Canonical persisted stocking assignment.
class CrabLotStockingAssignment {
  const CrabLotStockingAssignment({
    required this.id,
    required this.crabLotId,
    required this.inspectionReportId,
    required this.farmingAreaId,
    required this.assignedByUserId,
    required this.assignedStaffUserId,
    this.activeStaffUserIds = const [],
    required this.targetQuantity,
    required this.status,
    required this.assignedAt,
    required this.startedAt,
    required this.notes,
    required this.concurrencyVersion,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String crabLotId;
  final String inspectionReportId;
  final String farmingAreaId;
  final String assignedByUserId;
  final String assignedStaffUserId;
  final List<String> activeStaffUserIds;
  final int targetQuantity;
  final CrabLotStockingAssignmentStatus status;
  final DateTime assignedAt;
  final DateTime? startedAt;
  final String? notes;
  final int concurrencyVersion;
  final DateTime createdAt;
  final DateTime? updatedAt;

  bool get isAssigned => status == CrabLotStockingAssignmentStatus.assigned;

  bool get isInProgress => status == CrabLotStockingAssignmentStatus.inProgress;

  factory CrabLotStockingAssignment.fromJson(
    Map<String, dynamic> json,
  ) {
    final assignment = CrabLotStockingAssignment(
      id: _requiredGuid(json, 'id'),
      crabLotId: _requiredGuid(json, 'crabLotId'),
      inspectionReportId: _requiredGuid(json, 'inspectionReportId'),
      farmingAreaId: _requiredGuid(json, 'farmingAreaId'),
      assignedByUserId: _requiredGuid(json, 'assignedByUserId'),
      assignedStaffUserId: _requiredGuid(json, 'assignedStaffUserId'),
      activeStaffUserIds: _staffIds(json),
      targetQuantity: _quantity(
        json,
        'targetQuantity',
      ),
      status: CrabLotStockingAssignmentStatus.fromWire(
        _requiredString(json, 'status'),
      ),
      assignedAt: _requiredDate(json, 'assignedAt'),
      startedAt: _optionalDate(json, 'startedAt'),
      notes: _optionalString(json, 'notes'),
      concurrencyVersion: _assignmentVersion(
        json,
        'concurrencyVersion',
      ),
      createdAt: _requiredDate(json, 'createdAt'),
      updatedAt: _optionalDate(json, 'updatedAt'),
    );


    if (assignment.assignedAt.isBefore(
      assignment.createdAt,
    )) {
      throw const FormatException(
        'Invalid stocking assignment chronology.',
      );
    }

    _validateAssignmentStart(
      status: assignment.status,
      assignedAt: assignment.assignedAt,
      startedAt: assignment.startedAt,
      updatedAt: assignment.updatedAt,
    );

    return assignment;
  }
}

/// Server-authoritative capacity observation.
///
/// Remaining capacity is not remaining registration quantity.
/// No physical box reservation is represented by this model.
class CrabLotStockingCapacity {
  const CrabLotStockingCapacity({
    required this.farmingAreaId,
    required this.targetQuantity,
    required this.availableBoxCount,
    required this.remainingCapacity,
    required this.shortageQuantity,
    required this.hasSufficientCapacity,
    required this.isReservation,
  });

  final String farmingAreaId;
  final int targetQuantity;
  final int availableBoxCount;
  final int remainingCapacity;
  final int shortageQuantity;
  final bool hasSufficientCapacity;
  final bool isReservation;

  factory CrabLotStockingCapacity.fromJson(
    Map<String, dynamic> json,
  ) {
    final capacity = CrabLotStockingCapacity(
      farmingAreaId: _requiredGuid(
        json,
        'farmingAreaId',
      ),
      targetQuantity: _positiveQuantity(
        json,
        'targetQuantity',
      ),
      availableBoxCount: _quantity(
        json,
        'availableBoxCount',
      ),
      remainingCapacity: _quantity(
        json,
        'remainingCapacity',
      ),
      shortageQuantity: _quantity(
        json,
        'shortageQuantity',
      ),
      hasSufficientCapacity: _requiredBool(
        json,
        'hasSufficientCapacity',
      ),
      isReservation: _requiredBool(
        json,
        'isReservation',
      ),
    );

    final difference = capacity.availableBoxCount - capacity.targetQuantity;

    final expectedRemaining = difference > 0 ? difference : 0;
    final expectedShortage = difference < 0 ? -difference : 0;

    if (capacity.isReservation ||
        capacity.remainingCapacity != expectedRemaining ||
        capacity.shortageQuantity != expectedShortage ||
        capacity.hasSufficientCapacity != (difference >= 0)) {
      throw const FormatException(
        'Inconsistent stocking capacity observation.',
      );
    }

    return capacity;
  }
}

/// Successful stocking mutation response.
///
/// This is not the same contract as GET stocking details.
class CrabLotStockingOperation {
  const CrabLotStockingOperation({
    required this.crabLotId,
    required this.lotCode,
    required this.lotStatus,
    required this.stockedAt,
    required this.closedAt,
    required this.lotConcurrencyVersion,
    required this.assignment,
    required this.capacity,
    required this.changed,
  });

  final String crabLotId;
  final String lotCode;
  final String lotStatus;
  final DateTime? stockedAt;
  final DateTime? closedAt;
  final int lotConcurrencyVersion;
  final CrabLotStockingAssignment assignment;
  final CrabLotStockingCapacity capacity;
  final bool changed;

  factory CrabLotStockingOperation.fromJson(
    Map<String, dynamic> json,
  ) {
    final operation = CrabLotStockingOperation(
      crabLotId: _requiredGuid(json, 'crabLotId'),
      lotCode: _requiredString(json, 'lotCode'),
      lotStatus: _requiredLotStatus(json),
      stockedAt: _optionalDate(json, 'stockedAt'),
      closedAt: _optionalDate(json, 'closedAt'),
      lotConcurrencyVersion: _lotVersion(
        json,
        'lotConcurrencyVersion',
      ),
      assignment: CrabLotStockingAssignment.fromJson(
        _requiredObject(json, 'assignment'),
      ),
      capacity: CrabLotStockingCapacity.fromJson(
        _requiredObject(json, 'capacity'),
      ),
      changed: _requiredBool(json, 'changed'),
    );

    if (!_sameId(
          operation.crabLotId,
          operation.assignment.crabLotId,
        ) ||
        !_sameId(
          operation.capacity.farmingAreaId,
          operation.assignment.farmingAreaId,
        ) ||
        operation.capacity.targetQuantity !=
            operation.assignment.targetQuantity ||
        operation.capacity.availableBoxCount <= 0) {
      throw const FormatException(
        'Stocking operation identity or capacity mismatch.',
      );
    }

    _validateLotLifecycle(
      enforceMutationLifecycle: true,
      lotStatus: operation.lotStatus,
      assignmentStatus: operation.assignment.status,
      startedAt: operation.assignment.startedAt,
      stockedAt: operation.stockedAt,
      closedAt: operation.closedAt,
    );

    return operation;
  }
}

/// GET /api/crab-lots/{id}/stocking.
///
/// The assignment is required in a successful response.
/// Missing assignments must be handled by the API/service layer,
/// not represented by fabricated empty assignment models.
class CrabLotStockingDetails {
  const CrabLotStockingDetails({
    required this.crabLotId,
    required this.lotCode,
    required this.lotStatus,
    required this.stockedAt,
    required this.closedAt,
    required this.lotConcurrencyVersion,
    required this.registeredQuantity,
    required this.remainingQuantity,
    required this.assignment,
    required this.isResponsibleManager,
    required this.isAssignedStaff,
  });

  final String crabLotId;
  final String lotCode;
  final String lotStatus;
  final DateTime? stockedAt;
  final DateTime? closedAt;
  final int lotConcurrencyVersion;
  final int registeredQuantity;
  final int remainingQuantity;
  final CrabLotStockingAssignment assignment;
  final bool isResponsibleManager;
  final bool isAssignedStaff;

  factory CrabLotStockingDetails.fromJson(
    Map<String, dynamic> json,
  ) {
    final details = CrabLotStockingDetails(
      crabLotId: _requiredGuid(json, 'crabLotId'),
      lotCode: _requiredString(json, 'lotCode'),
      lotStatus: _requiredLotStatus(json),
      stockedAt: _optionalDate(json, 'stockedAt'),
      closedAt: _optionalDate(json, 'closedAt'),
      lotConcurrencyVersion: _lotVersion(
        json,
        'lotConcurrencyVersion',
      ),
      registeredQuantity: _quantity(
        json,
        'registeredQuantity',
      ),
      remainingQuantity: _quantity(
        json,
        'remainingQuantity',
      ),
      assignment: CrabLotStockingAssignment.fromJson(
        _requiredObject(json, 'assignment'),
      ),
      isResponsibleManager: _requiredBool(
        json,
        'isResponsibleManager',
      ),
      isAssignedStaff: _requiredBool(
        json,
        'isAssignedStaff',
      ),
    );

    if (!_sameId(
      details.crabLotId,
      details.assignment.crabLotId,
    )) {
      throw const FormatException(
        'Stocking detail lot identity mismatch.',
      );
    }

    _validateRegistrationProgress(
      target: details.assignment.targetQuantity,
      registered: details.registeredQuantity,
      remaining: details.remainingQuantity,
    );

    _validateActorFlags(
      details.isResponsibleManager,
      details.isAssignedStaff,
    );

    _validateLotLifecycle(
      lotStatus: details.lotStatus,
      assignmentStatus: details.assignment.status,
      startedAt: details.assignment.startedAt,
      stockedAt: details.stockedAt,
      closedAt: details.closedAt,
    );

    return details;
  }
}

/// GET /api/crab-lots/stocking-tasks item.
///
/// Task summaries are not detailed inspection or assignment
/// responses and do not carry available box capacity.
class CrabLotStockingTask {
  const CrabLotStockingTask({
    required this.assignmentId,
    required this.crabLotId,
    required this.lotCode,
    required this.lotStatus,
    required this.inspectionReportId,
    required this.farmingAreaId,
    required this.responsibleManagerId,
    required this.assignedStaffUserId,
    this.activeStaffUserIds = const [],
    required this.targetQuantity,
    required this.registeredQuantity,
    required this.remainingQuantity,
    required this.assignmentStatus,
    required this.assignedAt,
    required this.startedAt,
    required this.stockedAt,
    required this.closedAt,
    required this.lotConcurrencyVersion,
    required this.assignmentConcurrencyVersion,
    required this.updatedAt,
    required this.isResponsibleManager,
    required this.isAssignedStaff,
  });

  final String assignmentId;
  final String crabLotId;
  final String lotCode;
  final String lotStatus;
  final String inspectionReportId;
  final String farmingAreaId;
  final String responsibleManagerId;
  final String assignedStaffUserId;
  final List<String> activeStaffUserIds;
  final int targetQuantity;
  final int registeredQuantity;
  final int remainingQuantity;
  final CrabLotStockingAssignmentStatus assignmentStatus;
  final DateTime assignedAt;
  final DateTime? startedAt;
  final DateTime? stockedAt;
  final DateTime? closedAt;
  final int lotConcurrencyVersion;
  final int assignmentConcurrencyVersion;
  final DateTime? updatedAt;
  final bool isResponsibleManager;
  final bool isAssignedStaff;

  factory CrabLotStockingTask.fromAssignedOperation(
    CrabLotStockingOperation operation,
  ) {
    final assignment = operation.assignment;
    return CrabLotStockingTask(
      assignmentId: assignment.id,
      crabLotId: operation.crabLotId,
      lotCode: operation.lotCode,
      lotStatus: operation.lotStatus,
      inspectionReportId: assignment.inspectionReportId,
      farmingAreaId: assignment.farmingAreaId,
      responsibleManagerId: assignment.assignedByUserId,
      assignedStaffUserId: assignment.assignedStaffUserId,
      activeStaffUserIds: assignment.activeStaffUserIds,
      targetQuantity: assignment.targetQuantity,
      registeredQuantity: 0,
      remainingQuantity: assignment.targetQuantity,
      assignmentStatus: assignment.status,
      assignedAt: assignment.assignedAt,
      startedAt: assignment.startedAt,
      stockedAt: operation.stockedAt,
      closedAt: operation.closedAt,
      lotConcurrencyVersion: operation.lotConcurrencyVersion,
      assignmentConcurrencyVersion: assignment.concurrencyVersion,
      updatedAt: assignment.updatedAt,
      isResponsibleManager: true,
      isAssignedStaff: false,
    );
  }

  factory CrabLotStockingTask.fromJson(
    Map<String, dynamic> json,
  ) {
    final task = CrabLotStockingTask(
      assignmentId: _requiredGuid(json, 'assignmentId'),
      crabLotId: _requiredGuid(json, 'crabLotId'),
      lotCode: _requiredString(json, 'lotCode'),
      lotStatus: _requiredLotStatus(json),
      inspectionReportId: _requiredGuid(
        json,
        'inspectionReportId',
      ),
      farmingAreaId: _requiredGuid(json, 'farmingAreaId'),
      responsibleManagerId: _requiredGuid(
        json,
        'responsibleManagerId',
      ),
      assignedStaffUserId: _requiredGuid(json, 'assignedStaffUserId'),
      activeStaffUserIds: _staffIds(json),
      targetQuantity: _quantity(
        json,
        'targetQuantity',
      ),
      registeredQuantity: _quantity(
        json,
        'registeredQuantity',
      ),
      remainingQuantity: _quantity(
        json,
        'remainingQuantity',
      ),
      assignmentStatus: CrabLotStockingAssignmentStatus.fromWire(
        _requiredString(json, 'assignmentStatus'),
      ),
      assignedAt: _requiredDate(json, 'assignedAt'),
      startedAt: _optionalDate(json, 'startedAt'),
      stockedAt: _optionalDate(json, 'stockedAt'),
      closedAt: _optionalDate(json, 'closedAt'),
      lotConcurrencyVersion: _lotVersion(
        json,
        'lotConcurrencyVersion',
      ),
      assignmentConcurrencyVersion: _assignmentVersion(
        json,
        'assignmentConcurrencyVersion',
      ),
      updatedAt: _optionalDate(json, 'updatedAt'),
      isResponsibleManager: _requiredBool(
        json,
        'isResponsibleManager',
      ),
      isAssignedStaff: _requiredBool(
        json,
        'isAssignedStaff',
      ),
    );

    _validateRegistrationProgress(
      target: task.targetQuantity,
      registered: task.registeredQuantity,
      remaining: task.remainingQuantity,
    );

    _validateActorFlags(
      task.isResponsibleManager,
      task.isAssignedStaff,
    );

    _validateAssignmentStart(
      status: task.assignmentStatus,
      assignedAt: task.assignedAt,
      startedAt: task.startedAt,
      updatedAt: task.updatedAt,
    );

    _validateLotLifecycle(
      lotStatus: task.lotStatus,
      assignmentStatus: task.assignmentStatus,
      startedAt: task.startedAt,
      stockedAt: task.stockedAt,
      closedAt: task.closedAt,
    );

    return task;
  }
}

// Strict JSON contract helpers.

final RegExp _guidPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-'
  r'[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
  r'[0-9a-fA-F]{12}$',
);

bool _sameId(String first, String second) =>
    first.toLowerCase() == second.toLowerCase();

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

String _requiredGuid(
  Map<String, dynamic> json,
  String key,
) {
  final value = _requiredString(json, key);

  if (!_guidPattern.hasMatch(value) ||
      value == '00000000-0000-0000-0000-000000000000') {
    throw FormatException('Invalid identifier: $key.');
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

int _boundedInteger(
  Map<String, dynamic> json,
  String key,
  int maximum,
) {
  final value = json[key];

  if (value is! int || value < 0 || value > maximum) {
    throw FormatException('Missing or invalid integer: $key.');
  }

  return value;
}

int _quantity(
  Map<String, dynamic> json,
  String key,
) =>
    _boundedInteger(
      json,
      key,
      CrabLotStockingLimits.maxQuantity,
    );

int _positiveQuantity(
  Map<String, dynamic> json,
  String key,
) {
  final value = _quantity(json, key);

  if (value == 0) {
    throw FormatException('$key must be positive.');
  }

  return value;
}

int _lotVersion(
  Map<String, dynamic> json,
  String key,
) =>
    _boundedInteger(
      json,
      key,
      CrabLotStockingLimits.maxLotVersion,
    );

int _assignmentVersion(
  Map<String, dynamic> json,
  String key,
) =>
    _boundedInteger(
      json,
      key,
      CrabLotStockingLimits.maxSafeAssignmentVersion,
    );

bool _requiredBool(
  Map<String, dynamic> json,
  String key,
) {
  final value = json[key];

  if (value is! bool) {
    throw FormatException('Missing or invalid $key.');
  }

  return value;
}

Map<String, dynamic> _requiredObject(
  Map<String, dynamic> json,
  String key,
) {
  final value = json[key];

  if (value is! Map<String, dynamic>) {
    throw FormatException('Missing or invalid object: $key.');
  }

  return value;
}

DateTime _requiredDate(
  Map<String, dynamic> json,
  String key,
) {
  final raw = _requiredString(json, key);
  final parsed = DateTime.tryParse(raw);

  if (parsed == null ||
      !parsed.isUtc ||
      parsed.year < 1 ||
      parsed.year > 9999) {
    throw FormatException('Invalid UTC timestamp: $key.');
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

String _requiredLotStatus(
  Map<String, dynamic> json,
) {
  final status = _requiredString(json, 'lotStatus');

  const canonicalStatuses = {
    'Pending',
    'PendingInspection',
    'Inspecting',
    'PendingStocking',
    'Allocating',
    'PendingApproval',
    'Completed',
    'Cancelled',
  };

  if (!canonicalStatuses.contains(status)) {
    throw const FormatException(
      'Unknown canonical crab lot status.',
    );
  }

  return status;
}

void _validateRegistrationProgress({
  required int target,
  required int registered,
  required int remaining,
}) {
  if (registered > target || remaining != target - registered) {
    throw const FormatException(
      'Inconsistent stocking registration progress.',
    );
  }
}

void _validateActorFlags(
  bool isResponsibleManager,
  bool isAssignedStaff,
) {
  if (!isResponsibleManager && !isAssignedStaff) {
    throw const FormatException(
      'Invalid stocking actor authorization flags.',
    );
  }
}

void _validateAssignmentStart({
  required CrabLotStockingAssignmentStatus status,
  required DateTime assignedAt,
  required DateTime? startedAt,
  required DateTime? updatedAt,
}) {
  if (updatedAt != null && updatedAt.isBefore(assignedAt)) {
    throw const FormatException(
      'Invalid stocking modification timestamp.',
    );
  }

  if (status == CrabLotStockingAssignmentStatus.assigned) {
    if (startedAt != null) {
      throw const FormatException(
        'Assigned stocking must not have started.',
      );
    }

    return;
  }

  if (startedAt == null ||
      startedAt.isBefore(assignedAt) ||
      updatedAt == null ||
      updatedAt.isBefore(startedAt)) {
    throw const FormatException(
      'Invalid stocking execution timestamps.',
    );
  }
}

void _validateLotLifecycle({
  bool enforceMutationLifecycle = false,
  required String lotStatus,
  required CrabLotStockingAssignmentStatus assignmentStatus,
  required DateTime? startedAt,
  required DateTime? stockedAt,
  required DateTime? closedAt,
}) {
  if (assignmentStatus == CrabLotStockingAssignmentStatus.assigned) {
    // A different area can start stocking before this area is assigned.
    if (startedAt != null) {
      throw const FormatException(
        'Unstarted stocking assignment has a start timestamp.',
      );
    }
  } else {
    if (startedAt == null ||
        stockedAt == null ||
        startedAt.isBefore(stockedAt)) {
      throw const FormatException(
        'Stocking assignment and lot timestamps differ.',
      );
    }
  }

  // Read access does not establish mutation eligibility.
  if (!enforceMutationLifecycle) return;

  final expectedLotStatus = switch (assignmentStatus) {
    CrabLotStockingAssignmentStatus.assigned => 'Allocating',
    CrabLotStockingAssignmentStatus.inProgress => 'Allocating',
    CrabLotStockingAssignmentStatus.summarySubmitted => 'Allocating',
    CrabLotStockingAssignmentStatus.completed => 'Completed',
  };

  if (lotStatus != expectedLotStatus &&
      !(assignmentStatus == CrabLotStockingAssignmentStatus.completed &&
          lotStatus == 'Allocating')) {
    throw const FormatException(
      'Stocking assignment and lot statuses differ.',
    );
  }

  if (closedAt != null &&
      assignmentStatus != CrabLotStockingAssignmentStatus.completed) {
    throw const FormatException(
      'Unfinished stocking cannot belong to a closed lot.',
    );
  }
}

List<String> _staffIds(Map<String, dynamic> json) {
  final ids = json['activeStaffUserIds'];
  if (ids == null) return [_requiredGuid(json, 'assignedStaffUserId')];
  if (ids is! List || ids.any((e) => e is! String)) {
    throw const FormatException('Invalid stocking staff list.');
  }
  return ids.cast<String>().toList(growable: false);
}
