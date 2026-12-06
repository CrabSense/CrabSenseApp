// WF-01 STEP 06: Desktop stocking request validation.
//
// Structural validation does not grant authorization.
// The service and backend own eligibility, current versions,
// actor scope and physical capacity decisions.

import '../models/crab_lot_stocking_models.dart';

abstract final class CrabLotStockingValidator {
  static final RegExp _guidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{12}$',
  );

  static bool isValidGuid(String? value) {
    return value != null &&
        value.length == 36 &&
        value != '00000000-0000-0000-0000-000000000000' &&
        _guidPattern.hasMatch(value);
  }

  static String? validateLotId(String? value) {
    if (!isValidGuid(value)) {
      return 'Mã định danh lô cua không hợp lệ.';
    }

    return null;
  }

  static String? validateStaffUserId(String? value) {
    if (!isValidGuid(value)) {
      return 'Vui lòng chọn nhân viên thả cua hợp lệ.';
    }

    return null;
  }

  static String? validateFarmingAreaId(String? value) {
    if (!isValidGuid(value)) {
      return 'Vui lòng chọn khu vực thả cua hợp lệ.';
    }

    return null;
  }

  /// Validates a readable UInt32 lot concurrency version.
  static bool isValidLotVersion(int? version) {
    return version != null &&
        version >= 0 &&
        version <= CrabLotStockingLimits.maxLotVersion;
  }

  /// Validates a readable Web-safe assignment version.
  static bool isValidAssignmentVersion(int? version) {
    return version != null &&
        version >= 0 &&
        version <= CrabLotStockingLimits.maxSafeAssignmentVersion;
  }

  /// An effective mutation must leave room for incrementing
  /// the current persisted UInt32 lot version.
  static String? validateExpectedLotVersion(int? version) {
    if (version == null ||
        version < 0 ||
        version >= CrabLotStockingLimits.maxLotVersion) {
      return 'Phiên bản lô cua không hợp lệ.';
    }

    return null;
  }

  /// Shared compatibility guard for a mutation that increments
  /// the persisted stocking assignment version.
  ///
  /// Desktop STEP 06 does not execute Start or Reassign.
  static String? validateExpectedAssignmentVersion(
    int? version,
  ) {
    if (version == null ||
        version < 0 ||
        version >= CrabLotStockingLimits.maxSafeAssignmentVersion) {
      return 'Phiên bản phân công thả cua không hợp lệ.';
    }

    return null;
  }

  static String? validateTargetQuantity(int? value) {
    if (value == null ||
        value <= 0 ||
        value > CrabLotStockingLimits.maxQuantity) {
      return 'Số lượng cua cần thả không hợp lệ.';
    }

    return null;
  }

  /// Match backend raw-length validation before trimming.
  static String? validateNotes(String? notes) {
    if (notes != null && notes.length > CrabLotStockingLimits.maxNotesLength) {
      return 'Ghi chú không được vượt quá '
          '${CrabLotStockingLimits.maxNotesLength} ký tự.';
    }

    return null;
  }

  /// Validates only the exact request contract and route identity.
  ///
  /// No client-supplied target, Manager identity or timestamps
  /// are introduced into the assignment payload.
  static String? validateAssignRequest({
    required String lotId,
    required AssignCrabLotStockingRequest request,
  }) {
    return validateLotId(lotId) ??
        validateStaffUserId(request.staffUserId) ??
        validateFarmingAreaId(request.farmingAreaId) ??
        validateExpectedLotVersion(request.expectedLotVersion) ??
        validateNotes(request.notes);
  }
}
