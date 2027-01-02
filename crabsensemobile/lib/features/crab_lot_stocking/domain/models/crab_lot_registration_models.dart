import 'crab_lot_stocking_models.dart';

enum RegistrationAllocationMode {
  manual('Manual'),
  automatic('Automatic');

  const RegistrationAllocationMode(this.wire);
  final String wire;
}

bool registrationGuid(String s) =>
    RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    ).hasMatch(s) &&
    s != '00000000-0000-0000-0000-000000000000';
bool registrationSame(String a, String b) => a.toLowerCase() == b.toLowerCase();
String _string(Map<String, dynamic> j, String k) {
  final v = j[k];
  if (v is! String || v.trim().isEmpty) throw FormatException('Invalid $k');
  return v;
}

String _id(Map<String, dynamic> j, String k) {
  final v = _string(j, k);
  if (!registrationGuid(v)) throw FormatException('Invalid $k');
  return v;
}

int _integer(Map<String, dynamic> j, String k, int max) {
  final v = j[k];
  if (v is! int || v < 0 || v > max) throw FormatException('Invalid $k');
  return v;
}

Map<String, dynamic> _map(Object? v) {
  if (v is! Map<String, dynamic>) throw const FormatException('Invalid object');
  return v;
}

DateTime _date(Map<String, dynamic> j, String k) {
  final v = DateTime.tryParse(_string(j, k));
  if (v == null || !v.isUtc) throw FormatException('Invalid UTC $k');
  return v;
}

class RegistrationItem {
  static const maxWeightGram = 1000.0;

  const RegistrationItem({
    this.boxId,
    required this.weightGram,
    required this.carapaceWidthMm,
    required this.carapaceLengthMm,
    this.gender,
    this.crabType,
    this.initialCondition,
    this.notes,
    this.imageUrls = const [],
  });
  final List<String> imageUrls;
  final String? boxId, gender, crabType, initialCondition, notes;
  final double weightGram, carapaceWidthMm, carapaceLengthMm;
  Map<String, dynamic> toJson() => {
    'imageUrls': imageUrls,
    if (boxId != null) 'boxId': boxId,
    'weightGram': weightGram,
    'carapaceWidthMm': carapaceWidthMm,
    'carapaceLengthMm': carapaceLengthMm,
    if (gender != null) 'gender': gender,
    if (crabType != null) 'crabType': crabType,
    if (initialCondition != null) 'initialCondition': initialCondition,
    if (notes != null) 'notes': notes,
  };
  void validate() {
    bool measurement(double v, double max) =>
        v.isFinite &&
        v > 0 &&
        v <= max &&
        double.parse(v.toStringAsFixed(2)) == v;
    if (imageUrls.isEmpty ||
        imageUrls.length > 5 ||
        imageUrls.toSet().length != imageUrls.length ||
        !measurement(weightGram, maxWeightGram) ||
        !measurement(carapaceWidthMm, 500) ||
        !measurement(carapaceLengthMm, 500) ||
        (crabType?.length ?? 0) > 100 ||
        (initialCondition?.length ?? 0) > 100 ||
        (notes?.length ?? 0) > 1000)
      throw ArgumentError('Invalid registration measurements or text.');
  }
}

class RegistrationRequest {
  RegistrationRequest({
    required this.expectedLotVersion,
    required this.expectedAssignmentVersion,
    required this.mode,
    this.farmingRowId,
    this.stockingHoldId,
    required List<RegistrationItem> items,
  }) : items = List.unmodifiable(items);
  final int expectedLotVersion, expectedAssignmentVersion;
  final RegistrationAllocationMode mode;
  final String? farmingRowId, stockingHoldId;
  final List<RegistrationItem> items;
  Map<String, dynamic> toJson() => {
    'expectedLotVersion': expectedLotVersion,
    'expectedAssignmentVersion': expectedAssignmentVersion,
    'allocationMode': mode.wire,
    if (stockingHoldId != null) 'stockingHoldId': stockingHoldId,
    if (farmingRowId != null) 'farmingRowId': farmingRowId,
    'items': items.map((i) => i.toJson()).toList(growable: false),
  };
  void validate(CrabLotStockingDetails d) {
    final a = d.assignment;
    if (!d.isAssignedStaff ||
        d.isResponsibleManager ||
        !a.isInProgress ||
        d.lotStatus != 'Allocating' ||
        d.closedAt != null ||
        a.startedAt == null ||
        d.stockedAt == null ||
        a.startedAt!.isBefore(d.stockedAt!) ||
        expectedLotVersion != d.lotConcurrencyVersion ||
        expectedAssignmentVersion != a.concurrencyVersion ||
        expectedLotVersion < 0 ||
        expectedLotVersion >= CrabLotStockingLimits.maxLotVersion ||
        expectedAssignmentVersion < 0 ||
        expectedAssignmentVersion >=
            CrabLotStockingLimits.maxSafeAssignmentVersion ||
        items.isEmpty ||
        items.length > 80 ||
        items.length > d.remainingQuantity ||
        (farmingRowId != null && !registrationGuid(farmingRowId!)))
      throw StateError('Registration snapshot is not eligible.');
    final ids = <String>{};
    for (final item in items) {
      item.validate();
      final id = item.boxId;
      if (mode == RegistrationAllocationMode.manual) {
        if (id == null || !registrationGuid(id) || !ids.add(id.toLowerCase()))
          throw ArgumentError('Manual registration requires distinct boxes.');
      } else if (id != null) {
        throw ArgumentError('Automatic registration cannot specify boxes.');
      }
    }
  }
}

/// Availability API candidates; final WF-01 eligibility is server-authoritative.
class RegistrationBoxCandidate {
  const RegistrationBoxCandidate({
    required this.id,
    required this.code,
    required this.farmingAreaId,
    required this.farmingRowId,
    this.rowName,
    this.isProcessing = false,
  });
  final String id, code, farmingAreaId, farmingRowId;
  final String? rowName;
  final bool isProcessing;
  factory RegistrationBoxCandidate.fromJson(
    Map<String, dynamic> j, {
    bool isProcessing = false,
  }) {
    if (_string(j, 'status').trim().toLowerCase() != 'empty')
      throw const FormatException('Box is not empty');
    return RegistrationBoxCandidate(
      id: _id(j, 'id'),
      code: _string(j, 'code'),
      farmingAreaId: _id(j, 'farmingAreaId'),
      farmingRowId: _id(j, 'farmingRowId'),
      rowName: j['rowName'] as String?,
      isProcessing: isProcessing,
    );
  }
}

class StockingBoxHold {
  const StockingBoxHold(this.id, this.expiresAt, this.boxes);

  final String id;
  final DateTime expiresAt;
  final List<RegistrationBoxCandidate> boxes;

  factory StockingBoxHold.fromJson(Map<String, dynamic> json) =>
      StockingBoxHold(
        _id(json, 'id'),
        DateTime.parse(_string(json, 'expiresAt')),
        List.unmodifiable(
          (json['boxes'] as List).map(
            (box) => RegistrationBoxCandidate.fromJson(
              Map<String, dynamic>.from(box as Map),
            ),
          ),
        ),
      );
}

class RegisteredCrab {
  const RegisteredCrab({
    required this.crabId,
    required this.crabCode,
    required this.qrCode,
    required this.boxId,
    required this.boxCode,
    required this.registeredAt,
  });
  final String crabId, crabCode, qrCode, boxId, boxCode;
  final DateTime registeredAt;
  factory RegisteredCrab.fromJson(Map<String, dynamic> j) {
    final code = _string(j, 'crabCode');
    final qr = _string(j, 'qrCode');
    final number = int.tryParse(
      code.startsWith('CRAB-') ? code.substring(5) : '',
    );
    if (number == null ||
        number <= 0 ||
        number > 2147483647 ||
        code != 'CRAB-${number.toString().padLeft(4, '0')}' ||
        qr != 'QR-$code')
      throw const FormatException('Invalid registration identity');
    return RegisteredCrab(
      crabId: _id(j, 'crabId'),
      crabCode: code,
      qrCode: qr,
      boxId: _id(j, 'boxId'),
      boxCode: _string(j, 'boxCode'),
      registeredAt: _date(j, 'registeredAt'),
    );
  }
}

class RegistrationResult {
  RegistrationResult._({
    required this.crabLotId,
    required this.assignmentId,
    required this.farmingAreaId,
    required this.targetQuantity,
    required this.registeredQuantity,
    required this.remainingQuantity,
    required this.registeredInOperation,
    required this.lotStatus,
    required this.assignmentStatus,
    required this.stockedAt,
    required this.lotConcurrencyVersion,
    required this.assignmentConcurrencyVersion,
    required List<RegisteredCrab> crabs,
  }) : crabs = List.unmodifiable(crabs);
  final String crabLotId,
      assignmentId,
      farmingAreaId,
      lotStatus,
      assignmentStatus;
  final int targetQuantity,
      registeredQuantity,
      remainingQuantity,
      registeredInOperation,
      lotConcurrencyVersion,
      assignmentConcurrencyVersion;
  final DateTime stockedAt;
  final List<RegisteredCrab> crabs;
  factory RegistrationResult.fromJson(
    Map<String, dynamic> j,
    CrabLotStockingDetails d,
    RegistrationRequest request,
  ) {
    final raw = j['crabs'];
    if (raw is! List) throw const FormatException('Invalid registered crabs');
    final result = RegistrationResult._(
      crabLotId: _id(j, 'crabLotId'),
      assignmentId: _id(j, 'assignmentId'),
      farmingAreaId: _id(j, 'farmingAreaId'),
      targetQuantity: _integer(
        j,
        'targetQuantity',
        CrabLotStockingLimits.maxQuantity,
      ),
      registeredQuantity: _integer(
        j,
        'registeredQuantity',
        CrabLotStockingLimits.maxQuantity,
      ),
      remainingQuantity: _integer(
        j,
        'remainingQuantity',
        CrabLotStockingLimits.maxQuantity,
      ),
      registeredInOperation: _integer(j, 'registeredInOperation', 80),
      lotStatus: _string(j, 'lotStatus'),
      assignmentStatus: _string(j, 'assignmentStatus'),
      stockedAt: _date(j, 'stockedAt'),
      lotConcurrencyVersion: _integer(
        j,
        'lotConcurrencyVersion',
        CrabLotStockingLimits.maxLotVersion,
      ),
      assignmentConcurrencyVersion: _integer(
        j,
        'assignmentConcurrencyVersion',
        CrabLotStockingLimits.maxSafeAssignmentVersion,
      ),
      crabs: raw.map((v) => RegisteredCrab.fromJson(_map(v))).toList(),
    );
    final a = d.assignment;
    final n = request.items.length;
    if (!registrationSame(result.crabLotId, d.crabLotId) ||
        !registrationSame(result.assignmentId, a.id) ||
        !registrationSame(result.farmingAreaId, a.farmingAreaId) ||
        result.targetQuantity != a.targetQuantity ||
        result.registeredQuantity != d.registeredQuantity + n ||
        result.remainingQuantity != d.remainingQuantity - n ||
        result.registeredInOperation != n ||
        result.crabs.length != n ||
        result.lotStatus != 'Allocating' ||
        result.assignmentStatus != 'InProgress' ||
        !result.stockedAt.isAtSameMomentAs(d.stockedAt!) ||
        result.lotConcurrencyVersion != request.expectedLotVersion + 1 ||
        result.assignmentConcurrencyVersion !=
            request.expectedAssignmentVersion + 1)
      throw const FormatException('Unverified registration response');
    final ids = <String>{}, codes = <String>{}, boxes = <String>{};
    for (var i = 0; i < n; i++) {
      final c = result.crabs[i];
      if (!ids.add(c.crabId.toLowerCase()) ||
          !codes.add(c.crabCode) ||
          !boxes.add(c.boxId.toLowerCase()) ||
          (request.mode == RegistrationAllocationMode.manual &&
              !registrationSame(c.boxId, request.items[i].boxId!)))
        throw const FormatException('Invalid registration result identities');
    }
    return result;
  }
}

class RegistrationPhotoUploadException implements Exception {
  const RegistrationPhotoUploadException(this.message);
  final String message;
}
