import '../models/crab_lot_stocking_models.dart';

abstract final class CrabLotStockingValidator {
  static final _guid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static bool isValidGuid(String value) =>
      value.length == 36 &&
      value != '00000000-0000-0000-0000-000000000000' &&
      _guid.hasMatch(value);

  static String? validateStartRequest(
    String lotId,
    StartCrabLotStockingRequest request,
  ) {
    if (!isValidGuid(lotId)) {
      return 'Mã lô cua không hợp lệ.';
    }
    if (request.expectedLotVersion < 0 ||
        request.expectedLotVersion >= CrabLotStockingLimits.maxLotVersion) {
      return 'Phiên bản lô cua không hợp lệ.';
    }
    if (request.expectedAssignmentVersion < 0 ||
        request.expectedAssignmentVersion >=
            CrabLotStockingLimits.maxSafeAssignmentVersion) {
      return 'Phiên bản phân công không hợp lệ.';
    }
    return null;
  }

  static bool canStart(CrabLotStockingDetails details) =>
      details.isAssignedStaff &&
      !details.isResponsibleManager &&
      details.assignment.isAssigned &&
      details.lotStatus == 'Allocating' &&
      details.closedAt == null &&
      details.stockedAt == null &&
      details.assignment.startedAt == null &&
      details.registeredQuantity == 0 &&
      details.assignment.targetQuantity > 0 &&
      details.remainingQuantity == details.assignment.targetQuantity &&
      validateStartRequest(
            details.crabLotId,
            StartCrabLotStockingRequest(
              expectedLotVersion: details.lotConcurrencyVersion,
              expectedAssignmentVersion: details.assignment.concurrencyVersion,
            ),
          ) ==
          null;
}
