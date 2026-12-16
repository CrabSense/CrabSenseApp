import '../models/crab_lot_inspection_models.dart';

/// STEP 04 validation is independent of declared lot creation.
///
/// This validator does not authorize inspection or verify media
/// ownership. The service and backend enforce those boundaries.
abstract final class CrabLotInspectionValidator {
  static const int maxQuantity = 2147483647;
  static const int maxActualQuantity = 999;

  /// Largest integer that remains exact on Native and Web.
  static const int maxSafeConcurrencyVersion = 9007199254740991;
  static const int maxNotesLength = 2000;
  static const int maxEvidenceCount = 10;
  static const int maxEvidenceUrlLength = 2048;

  /// Accept decimal integers only; blank input is not zero.
  static int? parseQuantity(String input) {
    final value = input.trim();

    if (!RegExp(r'^[0-9]+$').hasMatch(value)) {
      return null;
    }

    final parsed = int.tryParse(value);

    if (parsed == null || parsed > maxQuantity) {
      return null;
    }

    return parsed;
  }

  static String? validateActualQuantity(String input) {
    final value = parseQuantity(input);

    if (value == null || value < 1) {
      return 'Vui lòng nhập số lượng cua sống thực tế.';
    }

    return null;
  }

  static String? validateActualDeadOnArrival(
    String input, {
    required int? actualQuantity,
  }) {
    final value = parseQuantity(input);

    if (value == null) {
      return 'Vui lòng nhập số lượng cua chết thực tế.';
    }

    if (actualQuantity == null ||
        actualQuantity < 1 ||
        actualQuantity > maxQuantity) {
      return 'Vui lòng nhập số lượng thực tế hợp lệ trước.';
    }

    if (value > actualQuantity) {
      return 'Số cua chết không được vượt quá số lượng thực tế.';
    }

    return null;
  }

  static String? validateResult(
    CrabLotInspectionResult? result, {
    required int actualQuantity,
    required int actualDeadOnArrival,
  }) {
    if (result == null) {
      return 'Vui lòng chọn kết quả kiểm tra.';
    }

    if (result == CrabLotInspectionResult.good &&
        actualQuantity - actualDeadOnArrival <= 0) {
      return 'Kết quả Đạt yêu cầu ít nhất một cua sống.';
    }

    return null;
  }

  static String? validateConditionNotes(String? input) {
    if ((input ?? '').length > maxNotesLength) {
      return 'Ghi chú không được vượt quá 2000 ký tự.';
    }

    return null;
  }

  static String? validateRejectionReason(
    String? input, {
    required CrabLotInspectionResult? result,
  }) {
    final raw = input ?? '';

    if (raw.length > maxNotesLength) {
      return 'Lý do không được vượt quá 2000 ký tự.';
    }

    if (result == CrabLotInspectionResult.good && raw.trim().isNotEmpty) {
      return 'Kết quả Đạt không được chứa lý do từ chối.';
    }

    return null;
  }

  static bool isValidEvidenceUrl(String value) {
    if (value.isEmpty ||
        value.length > maxEvidenceUrlLength ||
        value != value.trim() ||
        RegExp(r'\s').hasMatch(value)) {
      return false;
    }

    final uri = Uri.tryParse(value);

    return uri != null &&
        uri.isAbsolute &&
        uri.scheme.toLowerCase() == 'https' &&
        uri.hasAuthority &&
        uri.host.isNotEmpty;
  }

  static String? validateEvidenceUrls(
    List<String> urls, {
    Iterable<String>? registeredLotImageUrls,
  }) {
    if (urls.length > maxEvidenceCount) {
      return 'Chỉ được chọn tối đa 10 ảnh minh chứng.';
    }

    if (urls.any((url) => !isValidEvidenceUrl(url))) {
      return 'Đường dẫn ảnh minh chứng không hợp lệ.';
    }

    // Exact string comparison: do not rewrite canonical URLs.
    final registered = registeredLotImageUrls?.toSet();

    if (registered != null && urls.any((url) => !registered.contains(url))) {
      return 'Ảnh minh chứng phải thuộc lô cua hiện tại.';
    }

    return null;
  }

  /// Preserve the canonical strings while removing duplicates.
  static List<String> distinctEvidenceUrls(
    Iterable<String> urls,
  ) {
    return List<String>.unmodifiable(urls.toSet());
  }

  /// Validate the typed request again before API execution.
  static String? validateRequest(
    CreateDirectCrabLotInspectionRequest request, {
    Iterable<String>? registeredLotImageUrls,
  }) {
    final quantity = request.actualQuantity;
    final doa = request.actualDeadOnArrival;

    if (quantity < 1 || quantity > maxQuantity) {
      return 'Số lượng thực tế không hợp lệ.';
    }
    if (quantity > maxActualQuantity) {
      return 'Tổng số cua thực tế phải nhỏ hơn 1.000 con.';
    }

    if (doa < 0 || doa > quantity) {
      return 'Số cua chết thực tế không hợp lệ.';
    }

    return validateResult(
          request.result,
          actualQuantity: quantity,
          actualDeadOnArrival: doa,
        ) ??
        validateConditionNotes(request.conditionNotes) ??
        validateRejectionReason(
          request.rejectionReason,
          result: request.result,
        ) ??
        validateEvidenceUrls(
          request.evidenceUrls,
          registeredLotImageUrls: registeredLotImageUrls,
        );
  }

  static const int maxAssignmentNotesLength = 1000;

  /// Input shape only. Staff eligibility remains backend-authoritative.
  static String? validateStaffUserId(String? input) {
    final value = input ?? '';

    final guid = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
      r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    );

    if (!guid.hasMatch(value) ||
        value == '00000000-0000-0000-0000-000000000000') {
      return 'Vui lòng chọn nhân viên kiểm tra hợp lệ.';
    }

    return null;
  }

  static String? validateAssignmentNotes(String? input) {
    if ((input ?? '').length > maxAssignmentNotesLength) {
      return 'Ghi chú phân công không được vượt quá 1000 ký tự.';
    }

    return null;
  }

  static String? validateAssignmentRequest(
    AssignCrabLotInspectionRequest request,
  ) {
    return validateStaffUserId(request.staffUserId) ??
        validateAssignmentNotes(request.notes);
  }

  static String? validateReviewNotes(String? input) {
    if ((input ?? '').length > maxNotesLength) {
      return 'Ghi chú duyệt không được vượt quá 2000 ký tự.';
    }

    return null;
  }

  /// Zero is a valid initial report concurrency version.
  static String? validateExpectedReportVersion(int? version) {
    if (version == null ||
        version < 0 ||
        version >= maxSafeConcurrencyVersion) {
      return 'Phiên bản báo cáo kiểm tra không hợp lệ.';
    }

    return null;
  }

  static String? validateReviewRequest(
    ReviewCrabLotInspectionReportRequest request,
  ) {
    return validateExpectedReportVersion(
          request.expectedReportVersion,
        ) ??
        validateReviewNotes(request.reviewNotes);
  }
}
