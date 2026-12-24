import 'package:dio/dio.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_client.dart';
import '../../water_quality/data/repositories/scoped_history_service.dart';
import '../domain/models/crab_lot_stocking_models.dart';
import '../domain/models/crab_lot_registration_models.dart';
import '../domain/models/crab_lot_stocking_summary_models.dart';
import '../domain/validators/crab_lot_stocking_validator.dart';

/// Online-only Staff transport. The provider owns session generation,
/// fresh preflight reads, single execution and uncertain outcomes.
class CrabLotStockingRepository {
  const CrabLotStockingRepository(this._apiClient);

  final ApiClient _apiClient;

  Future<List<String>> uploadRegistrationPhotos(
    HistoryIdentity identity,
    List<XFile> files,
  ) async {
    _requireIdentity(identity, identity.userId);
    final urls = <String>[];
    for (final file in files) {
      final bytes = await file.readAsBytes();
      if (bytes.length > 10 * 1024 * 1024) {
        throw const RegistrationPhotoUploadException('Ảnh vượt quá 10 MB.');
      }
      final subtype = _imageSubtype(bytes);
      if (subtype == null) {
        throw const RegistrationPhotoUploadException(
          'Chỉ hỗ trợ ảnh JPG, PNG hoặc WebP.',
        );
      }
      final stem = file.name.replaceFirst(RegExp(r'\.[^.]*$'), '');
      final form = FormData();
      form.files.add(
        MapEntry(
          'files',
          MultipartFile.fromBytes(
            bytes,
            filename: '${stem.isEmpty ? 'image' : stem}.$subtype',
            contentType: DioMediaType('image', subtype),
          ),
        ),
      );
      final options = _options(identity)
        ..contentType = Headers.multipartFormDataContentType;
      final Response<dynamic> response;
      try {
        response = await _apiClient.post<dynamic>(
          '/crabs/images',
          data: form,
          options: options,
        );
      } on DioException catch (e) {
        final message = switch (e.response?.statusCode) {
          400 => _uploadBadRequestMessage(e.response?.data),
          401 => 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
          403 => 'Bạn không có quyền tải ảnh này.',
          413 => 'Ảnh quá lớn để tải lên.',
          final code? => 'Máy chủ tải ảnh trả lỗi $code.',
          _ => 'Không kết nối được máy chủ tải ảnh.',
        };
        throw RegistrationPhotoUploadException(message);
      }
      final data = _data(response);
      if (data is! List || data.length != 1)
        throw const FormatException('Invalid photo upload response.');
      final url = _object(data.single)['url'];
      if (url is! String ||
          !RegExp(r'^/api/media/[0-9a-fA-F-]{36}/content$').hasMatch(url)) {
        throw const FormatException('Invalid photo URL.');
      }
      urls.add(url);
    }
    return urls;
  }

  static String? _imageSubtype(List<int> bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff)
      return 'jpeg';
    const png = [137, 80, 78, 71, 13, 10, 26, 10];
    if (bytes.length >= 8 &&
        List.generate(8, (i) => bytes[i] == png[i]).every((v) => v))
      return 'png';
    if (bytes.length >= 12 &&
        String.fromCharCodes(bytes.take(4)) == 'RIFF' &&
        String.fromCharCodes(bytes.skip(8).take(4)) == 'WEBP')
      return 'webp';
    return null;
  }

  static String _uploadBadRequestMessage(Object? data) {
    final message = data is Map ? data['message']?.toString().toLowerCase() : null;
    if (message == null) {
      return 'Máy chủ từ chối ảnh. Vui lòng kiểm tra định dạng và dung lượng.';
    }
    if (message.contains('googledrive:privatefolderid')) {
      return 'Máy chủ chưa cấu hình thư mục Google Drive riêng để lưu ảnh.';
    }
    if (message.contains('10 mb') || message.contains('kích thước')) {
      return 'Ảnh vượt giới hạn dung lượng cho phép.';
    }
    if (message.contains('at least one image')) {
      return 'Máy chủ chưa nhận được file ảnh.';
    }
    if (message.contains('signature') || message.contains('content-type') ||
        message.contains('unsupported')) {
      return 'Định dạng ảnh không khớp. Vui lòng chọn ảnh JPG, PNG hoặc WebP.';
    }
    return 'Máy chủ từ chối ảnh. Vui lòng kiểm tra định dạng và dung lượng.';
  }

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
          !task.hasStaff(staffUserId) ||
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
        !assignment.hasStaff(staffUserId) ||
        !_same(assignment.farmingAreaId, previous.farmingAreaId) ||
        assignment.targetQuantity != previous.targetQuantity ||
        assignment.notes != previous.notes ||
        !assignment.createdAt.isAtSameMomentAs(previous.createdAt) ||
        !assignment.assignedAt.isAtSameMomentAs(previous.assignedAt) ||
        !assignment.isInProgress ||
        result.lotStatus != 'Allocating' ||
        result.closedAt != null ||
        startedAt == null ||
        result.stockedAt == null || startedAt.isBefore(result.stockedAt!) ||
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
  Future<void> reportShortfall(HistoryIdentity identity, CrabLotStockingDetails details,
      int missingQuantity, String reason) async {
    _requireIdentity(identity, identity.userId);
    final lotId = details.crabLotId;
    _verifyDetails(details, identity.userId, lotId, details.assignment.id);
    await _apiClient.post<dynamic>(
      '${ApiConstants.crabLotStockingDetails(lotId)}/shortfall',
      data: {'missingQuantity': missingQuantity, 'reason': reason},
      options: _options(identity),
    );
  }

  Future<void> completeArea(HistoryIdentity identity, CrabLotStockingDetails details) async {
    final lotId = details.crabLotId;
    _requireIdentity(identity, identity.userId);
    _verifyDetails(details, identity.userId, lotId, details.assignment.id);
    await _apiClient.post<dynamic>(
      '${ApiConstants.crabLotStockingDetails(lotId)}/complete-area',
      data: {
        'expectedLotVersion': details.lotConcurrencyVersion,
        'expectedAssignmentVersion': details.assignment.concurrencyVersion,
      },
      options: _options(identity),
    );
  }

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
    final Response<dynamic> response;
    try {
      response = await _apiClient.post<dynamic>(ApiConstants.crabLotStockingRegister(lotId), data: request.toJson(), options: _options(identity));
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 409 || status == 400 || status == 401 ||
          status == 403 || status == 404 || status == 422) {
        throw RegistrationRejectedException(status!);
      }
      rethrow;
    }
    return RegistrationResult.fromJson(_object(_data(response)), currentDetails, request);
  }

  /// Read-only canonical summary. Session sequencing is owned by the provider.
  Future<CrabLotStockingSummaryReviewDto> fetchSummary({
    required HistoryIdentity identity,
    required String staffUserId,
    required CrabLotStockingDetails currentDetails,
  }) async {
    _requireIdentity(identity, staffUserId);
    final a = currentDetails.assignment;
    final lotId = currentDetails.crabLotId;
    _verifyDetails(currentDetails, staffUserId, lotId, a.id);
    final response = await _apiClient.get<dynamic>(
      ApiConstants.crabLotStockingSummary(lotId), options: _options(identity));
    final r = CrabLotStockingSummaryReviewDto.fromJson(_object(_data(response)));
    if (!_same(r.crabLotId, lotId) || !_same(r.stockingAssignmentId, a.id) ||
        !_same(r.inspectionReportId, a.inspectionReportId) ||
        !_same(r.farmingAreaId, a.farmingAreaId) ||
        !_same(r.responsibleManagerId, a.assignedByUserId) ||
        !_same(r.assignedStaffUserId, staffUserId) ||
        r.targetQuantity != a.targetQuantity) {
      throw const FormatException('Summary review identity mismatch.');
    }
    final s = r.summary;
    final m = r.currentSummaryMetadata;
    if ((s != null && (!r.hasSummary || m == null || !_same(s.id, m.summaryId) ||
        s.revision != m.revision || s.status != m.status ||
        s.summaryConcurrencyVersion != m.concurrencyVersion ||
        !_same(s.crabLotId, lotId) || !_same(s.stockingAssignmentId, a.id) ||
        !_same(s.inspectionReportId, a.inspectionReportId) ||
        !_same(s.farmingAreaId, a.farmingAreaId) ||
        !_same(s.responsibleManagerId, a.assignedByUserId) ||
        s.lotConcurrencyVersion != r.lotConcurrencyVersion ||
        s.assignmentConcurrencyVersion != r.assignmentConcurrencyVersion ||
        s.lotStatus != r.lotStatus || s.assignmentStatus != r.assignmentStatus)) ||
        (r.validity.isValid && s == null) || (!r.hasSummary && m != null)) {
      throw const FormatException('Inconsistent summary review.');
    }
    return r;
  }

  Future<CrabLotStockingSummaryHistoryDto> fetchSummaryHistory({
    required HistoryIdentity identity,
    required String staffUserId,
    required CrabLotStockingDetails currentDetails,
  }) async {
    _requireIdentity(identity, staffUserId);
    final a = currentDetails.assignment;
    final lotId = currentDetails.crabLotId;
    _verifyDetails(currentDetails, staffUserId, lotId, a.id);
    final response = await _apiClient.get<dynamic>(
      ApiConstants.crabLotStockingSummaryHistory(lotId), options: _options(identity));
    final h = CrabLotStockingSummaryHistoryDto.fromJson(_object(_data(response)));
    if (!_same(h.crabLotId, lotId) || !_same(h.stockingAssignmentId, a.id) ||
        !_same(h.farmingAreaId, a.farmingAreaId) ||
        !_same(h.responsibleManagerId, a.assignedByUserId) ||
        !_same(h.assignedStaffUserId, staffUserId) || h.historyCount != h.revisions.length) {
      throw const FormatException('Summary history identity mismatch.');
    }
    final ids = <String>{};
    final revisions = <int>{};
    for (final r in h.revisions) {
      if (r.revision < 1 || !ids.add(r.summaryId.toLowerCase()) || !revisions.add(r.revision)) {
        throw const FormatException('Duplicate or invalid revision.');
      }
    }
    if (h.currentSummaryId != null && !ids.contains(h.currentSummaryId!.toLowerCase())) {
      throw const FormatException('Current revision missing from history.');
    }
    return h;
  }

  /// Single invocation, no mutation retries. Provider must enforce fresh
  /// session, duplicate guard, and authoritative refresh/uncertain outcome.
  Future<CrabLotStockingSummaryDto> generateSummary({
    required HistoryIdentity identity,
    required String staffUserId,
    required CrabLotStockingDetails currentDetails,
    required CrabLotStockingSummaryReviewDto reviewed,
    required GenerateCrabLotStockingSummaryRequest request,
    required bool Function() isSessionCurrent,
  }) async {
    _requireIdentity(identity, staffUserId);
    final a = currentDetails.assignment;
    final lotId = currentDetails.crabLotId;
    _verifyDetails(currentDetails, staffUserId, lotId, a.id);
    if (!isSessionCurrent()) throw StateError('Stocking session changed.');
    final fresh = await fetchSummary(identity: identity, staffUserId: staffUserId,
        currentDetails: currentDetails);
    final expected = GenerateCrabLotStockingSummaryRequest.fromReview(fresh, notes: request.notes);
    final old = reviewed.currentSummaryMetadata;
    final now = fresh.currentSummaryMetadata;
    if (!_same(reviewed.crabLotId, lotId) || !_same(reviewed.stockingAssignmentId, a.id) ||
        !_same(reviewed.farmingAreaId, a.farmingAreaId) ||
        !_same(reviewed.assignedStaffUserId, staffUserId) ||
        reviewed.lotConcurrencyVersion != fresh.lotConcurrencyVersion ||
        reviewed.assignmentConcurrencyVersion != fresh.assignmentConcurrencyVersion ||
        reviewed.historyCount != fresh.historyCount ||
        old?.summaryId.toLowerCase() != now?.summaryId.toLowerCase() ||
        old?.revision != now?.revision || old?.status != now?.status ||
        old?.concurrencyVersion != now?.concurrencyVersion ||
        request.expectedLotVersion != expected.expectedLotVersion ||
        request.expectedAssignmentVersion != expected.expectedAssignmentVersion ||
        request.expectedSummaryVersion != expected.expectedSummaryVersion) {
      throw StateError('Summary changed. Reload and confirm again.');
    }
    if (now != null && now.concurrencyVersion >= 9007199254740991) {
      throw StateError('Summary version cannot safely advance on Web.');
    }
    if (!isSessionCurrent()) throw StateError('Stocking session changed.');
    final response = await _apiClient.post<dynamic>(
      ApiConstants.crabLotStockingSummary(lotId), data: request.toJson(), options: _options(identity));
    final s = CrabLotStockingSummaryDto.fromJson(_object(_data(response)));
    if (!_same(s.crabLotId, lotId) || !_same(s.stockingAssignmentId, a.id) ||
        !_same(s.inspectionReportId, a.inspectionReportId) ||
        !_same(s.farmingAreaId, a.farmingAreaId) ||
        !_same(s.responsibleManagerId, a.assignedByUserId) ||
        !_same(s.generatedByUserId, staffUserId) ||
        s.status != 'Draft' || s.lotStatus != 'Allocating' ||
        s.assignmentStatus != 'InProgress' || s.closedAt != null ||
        s.submittedAt != null || s.submittedByUserId != null || s.invalidatedAt != null || s.isStale ||
        s.stockedAt?.isAtSameMomentAs(fresh.stockedAt!) != true ||
        s.targetQuantity != fresh.targetQuantity || s.registeredCount != fresh.targetQuantity ||
        s.remainingQuantity != 0 ||
        s.lotConcurrencyVersion != fresh.lotConcurrencyVersion ||
        s.assignmentConcurrencyVersion != fresh.assignmentConcurrencyVersion ||
        s.summaryConcurrencyVersion != (now == null ? 0 : now.concurrencyVersion + 1) ||
        (now != null && (!_same(s.id, now.summaryId) || s.revision != now.revision)) ||
        (now == null && s.revision != (fresh.latestRejectedSummaryMetadata?.revision ?? 0) + 1)) {
      throw const FormatException('Unverified summary mutation response.');
    }
    final source = s.snapshot['source'] as Map<String, dynamic>;
    if (!_same(source['crabLotId'] as String, lotId) ||
        !_same(source['stockingAssignmentId'] as String, a.id) ||
        !_same(source['inspectionReportId'] as String, a.inspectionReportId) ||
        !_same(source['farmingAreaId'] as String, a.farmingAreaId) ||
        !_same(source['responsibleManagerId'] as String, a.assignedByUserId) ||
        !_same(source['assignedStaffUserId'] as String, staffUserId) ||
        source['targetQuantity'] != s.targetQuantity ||
        source['registeredQuantity'] != s.registeredCount ||
        source['remainingQuantity'] != 0 ||
        s.snapshot['distinctInitialBoxCount'] != s.boxCount) {
      throw const FormatException('Summary snapshot scope mismatch.');
    }
    if (!isSessionCurrent()) throw StateError('Stocking session changed after mutation.');
    return s;
  }

  Future<StockingSubmissionResult> submitSummary({
    required HistoryIdentity identity,
    required String staffUserId,
    required CrabLotStockingDetails currentDetails,
    required CrabLotStockingSummaryReviewDto reviewed,
    required bool Function() isSessionCurrent,
    required void Function() onDispatch,
  }) async {
    _requireIdentity(identity, staffUserId);
    final a = currentDetails.assignment;
    final lotId = currentDetails.crabLotId;
    _verifyDetails(currentDetails, staffUserId, lotId, a.id);
    final request = SubmitStockingSummaryRequest.fromReview(reviewed);
    if (!isSessionCurrent()) throw StateError('Session changed.');
    final fresh = await fetchSummary(identity: identity, staffUserId: staffUserId,
        currentDetails: currentDetails);
    final expected = SubmitStockingSummaryRequest.fromReview(fresh);
    final old = reviewed.currentSummaryMetadata!;
    final now = fresh.currentSummaryMetadata!;
    if (!isSessionCurrent() || !_same(reviewed.crabLotId, lotId) ||
        !_same(reviewed.stockingAssignmentId, a.id) ||
        !_same(reviewed.farmingAreaId, a.farmingAreaId) ||
        !_same(reviewed.responsibleManagerId, a.assignedByUserId) ||
        !_same(reviewed.assignedStaffUserId, staffUserId) ||
        !_same(reviewed.inspectionReportId, a.inspectionReportId) ||
        !_same(old.summaryId, now.summaryId) || old.revision != now.revision ||
        reviewed.historyCount != fresh.historyCount ||
        reviewed.summary!.notes != fresh.summary!.notes ||
        reviewed.summary!.sourceFingerprint != fresh.summary!.sourceFingerprint ||
        reviewed.stockedAt != fresh.stockedAt ||
        request.lotVersion != expected.lotVersion ||
        request.assignmentVersion != expected.assignmentVersion ||
        request.summaryVersion != expected.summaryVersion ||
        currentDetails.lotConcurrencyVersion != expected.lotVersion ||
        a.concurrencyVersion != expected.assignmentVersion) {
      throw StateError('Summary changed. Reload and confirm again.');
    }
    onDispatch();
    final response = await _apiClient.post<dynamic>(
      ApiConstants.crabLotStockingSummarySubmit(lotId, now.summaryId),
      data: request.toJson(), options: _options(identity));
    return StockingSubmissionResult.verify(_object(_data(response)), fresh);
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
        !assignment.hasStaff(staffUserId) ||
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

/// The server explicitly rejected the mutation. Transport failures remain uncertain.
class RegistrationRejectedException implements Exception {
  const RegistrationRejectedException(this.status);
  final int status;
  String get message => switch (status) {
    409 => 'Đăng ký bị từ chối do xung đột dữ liệu. Vui lòng tải lại chi tiết.',
    401 => 'Phiên đăng nhập đã hết hạn.',
    403 => 'Bạn không có quyền đăng ký cua.',
    _ => 'Máy chủ từ chối đăng ký. Vui lòng kiểm tra thông tin.',
  };
}
