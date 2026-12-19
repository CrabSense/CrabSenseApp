import '../models/crab_lot_inspection_models.dart';

abstract final class CrabLotInspectionValidator {
  static const int maxQuantity = 2147483647;
  static const int maxActualQuantity = 999;
  static const int maxNotesLength = 2000;

  static int? parseQuantity(String? input) {
    final value = input?.trim() ?? '';

    if (!RegExp(r'^[0-9]+$').hasMatch(value)) {
      return null;
    }

    final quantity = int.tryParse(value);

    if (quantity == null || quantity > maxQuantity) {
      return null;
    }

    return quantity;
  }

  static String? validateActualQuantity(String? input) {
    final quantity = parseQuantity(input);

    if (quantity == null || quantity <= 0 || quantity > maxActualQuantity) {
      return 'Tổng số cua phải từ 1 đến 999 con.';
    }

    return null;
  }

  static String? validateCountField(String? input, {required bool live}) {
    final raw = (input ?? '').trim();
    if (raw.isEmpty) return 'Vui lòng nhập số lượng.';
    if (raw.startsWith('-')) {
      return live
          ? 'Số lượng thực nhận không được âm.'
          : 'Số lượng cua chết phải lớn hơn hoặc bằng 0.';
    }
    final value = parseQuantity(raw);
    if (value == null) return 'Số lượng cua phải là số nguyên.';
    if (value > maxActualQuantity) return 'Tối đa 999 con.';
    return null;
  }

  static String? validateCountTotal(int? live, int? dead) {
    if (live == null || dead == null) return null;
    return validateActualQuantity((live + dead).toString());
  }

  static String? validateReceivedCounts(int? received, int? dead) {
    if (received == null || dead == null) return null;
    if (received < 1 || received > maxActualQuantity) {
      return 'Số lượng thực nhận phải từ 1 đến 999 con.';
    }
    if (dead < 0 || dead > received) {
      return 'Số cua chết không được vượt quá số thực nhận.';
    }
    return null;
  }

  static String? validateActualDeadOnArrival(
    String? input,
    int? actualQuantity,
  ) {
    final doa = parseQuantity(input);

    if (doa == null ||
        actualQuantity == null ||
        actualQuantity <= 0 ||
        actualQuantity > maxQuantity ||
        doa > actualQuantity) {
      return 'Số cua chết phải từ 0 đến số lượng thực tế.';
    }

    return null;
  }

  static String? validateResult(
    CrabLotInspectionResult? result,
    int? actualQuantity,
    int? actualDeadOnArrival,
  ) {
    if (result == null) {
      return 'Vui lòng chọn kết quả kiểm tra.';
    }

    if (actualQuantity == null ||
        actualDeadOnArrival == null ||
        actualQuantity <= 0 ||
        actualQuantity > maxQuantity ||
        actualDeadOnArrival < 0 ||
        actualDeadOnArrival > actualQuantity) {
      return 'Số lượng kiểm tra không hợp lệ.';
    }

    if (result == CrabLotInspectionResult.good &&
        actualQuantity == actualDeadOnArrival) {
      return 'Kết quả Tốt yêu cầu có ít nhất một cua còn sống.';
    }

    return null;
  }

  static String? validateConditionNotes(String? input) {
    if ((input ?? '').length > maxNotesLength) {
      return 'Ghi chú tình trạng không được vượt quá 2000 ký tự.';
    }

    return null;
  }

  static String? validateRejectionReason(
    String? input,
    CrabLotInspectionResult? result,
  ) {
    if ((input ?? '').length > maxNotesLength) {
      return 'Lý do đánh giá không được vượt quá 2000 ký tự.';
    }

    if (result == CrabLotInspectionResult.good &&
        (input ?? '').trim().isNotEmpty) {
      return 'Kết quả Tốt không được có lý do đánh giá Xấu.';
    }

    return null;
  }

  static String? validateExpectedAssignmentVersion(int? version) {
    if (version == null || version < 0) {
      return 'Phiên bản phân công kiểm tra không hợp lệ.';
    }

    return null;
  }

  static String? validateSubmissionRequest(
    SubmitCrabLotInspectionReportRequest request,
  ) {
    return validateActualQuantity(request.actualQuantity.toString()) ??
        validateActualDeadOnArrival(
          request.actualDeadOnArrival.toString(),
          request.actualQuantity,
        ) ??
        validateResult(
          request.result,
          request.actualQuantity,
          request.actualDeadOnArrival,
        ) ??
        validateConditionNotes(request.conditionNotes) ??
        validateRejectionReason(request.rejectionReason, request.result) ??
        validateExpectedAssignmentVersion(request.expectedAssignmentVersion);
  }
}
