import '../models/auth_models.dart';
import '../models/harvest_assignment.dart';
import 'cloud_api_client.dart';
import 'desktop_ai_review.dart';
import '../models/production_models.dart';
import 'package:flutter/foundation.dart';
import 'dart:typed_data';

/// Điều phối các API của luồng Manager giao nhiệm vụ thu hoạch.
class HarvestAssignmentService {
  HarvestAssignmentService({
    required AuthSession session,
    CloudApiClient? api,
  })  : _session = session,
        _api = api ?? CloudApiClient();

  AuthSession _session;
  final CloudApiClient _api;
  int _generation = 0;
  int get scopeGeneration => _generation;
  void _checkScope(String area, int generation) {
    _requireArea(area);
    if (generation != _generation)
      throw CloudApiException('Khu nuôi hoặc phiên đã thay đổi.');
  }

  /// Cập nhật token/khu hiện tại khi session trong ứng dụng thay đổi.
  void updateSession(AuthSession session) {
    ++_generation;
    _session = session;
  }

  /// Trả về khu đang được chọn trong desktop.
  String get selectedAreaId => _session.selectedFarm.id;

  String? signedInUserName(String userId) {
    final user = _session.user;
    if (userId.trim().toLowerCase() != user.id.trim().toLowerCase()) return null;
    final name = user.displayName.trim();
    return name.isEmpty ? null : name;
  }

  bool isSignedInUser(Object? id) =>
      id?.toString().trim().toLowerCase() == _session.user.id.toLowerCase();

  Future<int> loadAssignmentSizeVersion(String area) async {
    _requireArea(area);
    final generation = _generation;
    final config = await _api.fetchAssignmentHarvestSize(_session.token, area);
    _checkScope(area, generation);
    final version = config['version'] ?? config['Version'];
    if (version is! int || version <= 0) {
      throw const FormatException('Phiên bản bảng cỡ không hợp lệ.');
    }
    return version;
  }

  Future<void> performAssignment(
    String area,
    String id,
    String action,
    Map<String, dynamic> body, {
    String? deadCrabId,
  }) async {
    _requireArea(area);
    final generation = _generation;
    if (deadCrabId != null) {
      await _api.recordMortality(_session.token,
        crabId: deadCrabId,
        cause: 'Unknown',
        notes: 'Phát hiện cua chết khi thực hiện nhiệm vụ thu hoạch.',
        farmId: area,
        harvestAssignmentId: id,
      );
      _checkScope(area, generation);
    }
    await _api.performHarvestAssignment(_session.token, id,
        area: area, action: action, body: body);
    _checkScope(area, generation);
  }

  String get selectedAreaLabel {
    final area = _session.selectedFarm;
    if (area.code.isEmpty || area.code == area.name) return area.name;
    return '${area.code} — ${area.name}';
  }

  void _requireArea(String id) {
    if (_session.allAreasSelected || _session.user.role != UserRoles.farmManager ||
        id.trim().isEmpty ||
        id != selectedAreaId ||
        !_session.farms.any((f) => f.id == id)) {
      throw CloudApiException('Khu nuôi hoặc quyền Manager không hợp lệ.');
    }
  }

  /// Read-only overview for an assigned area without changing the active area.
  Future<List<Map<String, dynamic>>> loadAssignedAreaOverview(String areaId) async {
    if (_session.user.role != UserRoles.farmManager || areaId.isEmpty ||
        !_session.farms.any((f) => f.id == areaId)) {
      throw CloudApiException('Khu nuôi hoặc quyền Manager không hợp lệ.');
    }
    final generation = _generation;
    final rows = await _api.fetchHarvestAssignments(_session.token, farmingAreaId: areaId)
        .timeout(const Duration(seconds: 20));
    if (generation != _generation) {
      throw CloudApiException('Khu nuôi hoặc phiên đã thay đổi.');
    }
    return rows.where((row) =>
      (row['farmingAreaId'] ?? row['FarmingAreaId'])?.toString() == areaId).toList();
  }

  Future<List<Map<String, dynamic>>> loadAssignments(String areaId) async {
    _requireArea(areaId);
    final generation = _generation;
    final rows = await _api.fetchHarvestAssignments(_session.token,
        farmingAreaId: areaId);
    _checkScope(areaId, generation);
    return rows
        .where((row) =>
            (row['farmingAreaId'] ?? row['FarmingAreaId']).toString() == areaId)
        .toList();
  }

  Future<Map<String, dynamic>> loadAssignmentDetail(
      String areaId, String id) async {
    _requireArea(areaId);
    final generation = _generation;
    final detail = await _api.fetchHarvestAssignmentDetail(_session.token, id,
        farmingAreaId: areaId);
    _checkScope(areaId, generation);
    if ((detail['farmingAreaId'] ?? detail['FarmingAreaId']).toString() !=
        areaId) {
      throw CloudApiException('Nhiệm vụ không thuộc khu hiện tại.',
          statusCode: 403);
    }
    return detail;
  }

  /// Tải chi tiết Voucher và xác nhận Voucher thuộc đúng khu Manager đang xem.
  Future<Map<String, dynamic>> loadVoucherDetail(
    String areaId,
    String voucherId,
  ) async {
    _requireArea(areaId);

    final generation = _generation;
    final detail = await _api.fetchHarvestAdjustmentSource(
      _session.token,
      voucherId,
      areaId: areaId,
    );

    _checkScope(areaId, generation);

    final voucherAreaId =
        (detail['farmingAreaId'] ?? detail['FarmingAreaId'] ?? '').toString();

    if (voucherAreaId != areaId) {
      throw CloudApiException('Phiếu thu hoạch không thuộc khu hiện tại.',
          statusCode: 403);
    }

    return detail;
  }

  Future<void> reviewAssignment(
    String areaId,
    String id, {
    required bool confirm,
    String? notes,
  }) async {
    _requireArea(areaId);
    final generation = _generation;
    final detail = await loadAssignmentDetail(areaId, id);
    _checkScope(areaId, generation);
    if ((detail['status'] ?? detail['Status']).toString().toLowerCase() !=
        'pendingreview') {
      throw CloudApiException('Nhiệm vụ không còn chờ xác nhận.');
    }
    await _api.reviewHarvestAssignment(_session.token, id,
        farmingAreaId: areaId, confirm: confirm, notes: notes);
    _checkScope(areaId, generation);
  }

  Future<void> handleAssignmentException(
    String areaId,
    String id, {
    required String action,
    required String reason,
    String? staffId,
    String? lineId,
  }) async {
    _requireArea(areaId);
    final generation = _generation;
    final detail = await loadAssignmentDetail(areaId, id);
    _checkScope(areaId, generation);
    final status =
        (detail['status'] ?? detail['Status']).toString().toLowerCase();
    if (!const {'assigned', 'inprogress', 'pendingreview'}.contains(status)) {
      throw CloudApiException('Nhiệm vụ đã kết thúc.');
    }
    if (action == 'skip') {
      final lines = detail['lines'];
      if (lines is! List ||
          !lines.whereType<Map>().any((l) =>
              l['id'].toString() == lineId &&
              const {'assigned', 'eligible', 'inprogress'}
                  .contains(l['status'].toString().toLowerCase()))) {
        throw CloudApiException('Dòng cua không còn thuộc nhiệm vụ đang mở.');
      }
    }
    await _api.handleHarvestAssignmentException(_session.token, id,
        farmingAreaId: areaId,
        action: action,
        reason: reason,
        staffId: staffId,
        lineId: lineId);
    _checkScope(areaId, generation);
  }

  /// Tải các cua thuộc khu và chỉ trả về cua đang Alive.
  /// BE vẫn kiểm tra lại trạng thái và task đang mở khi tạo assignment.
  Future<List<CrabManagementListItem>> loadAliveCrabs({
    required String farmingAreaId,
  }) async {
    _requireArea(farmingAreaId);

    final generation = _generation;
    final result = await _api.fetchFarmCrabs(
      _session.token,
      farmingAreaId,
    );
    _checkScope(farmingAreaId, generation);
    final reserved = await _api.fetchOpenHarvestAssignmentCrabIds(
        _session.token,
        farmingAreaId: farmingAreaId);
    _checkScope(farmingAreaId, generation);
    final vouchers = await _api.fetchHarvestVouchers(_session.token,
        farmingAreaId: farmingAreaId);
    _checkScope(farmingAreaId, generation);
    for (final voucher in vouchers) {
      if ((voucher['farmingAreaId'] ?? voucher['FarmingAreaId']).toString() !=
          farmingAreaId) continue;
      final status =
          (voucher['status'] ?? voucher['Status']).toString().toLowerCase();
      if (const {'rejected', 'cancelled', 'completed'}.contains(status))
        continue;
      final lines = voucher['lines'] ?? voucher['Lines'];
      if (lines is! List)
        throw CloudApiException('Không xác minh được cua đang thuộc phiếu.');
      for (final row in lines.whereType<Map>()) {
        final id = (row['crabId'] ?? row['CrabId'] ?? '').toString();
        if (id.isNotEmpty) reserved.add(id);
      }
    }
    // Đặt ngay sau khi lấy result, trước khi lọc trạng thái.
    final counts = <String, int>{};
    for (final crab in result.crabs) {
      counts.update(crab.status, (count) => count + 1, ifAbsent: () => 1);
    }
    debugPrint(
      '[harvest-assignment] area=$farmingAreaId '
      'total=${result.crabs.length}, statuses=$counts',
    );

    return result.crabs
        .where((crab) =>
            crab.areaId == farmingAreaId &&
            crab.boxId.isNotEmpty &&
            crab.rawStatus.trim().toLowerCase() == 'alive' &&
            !reserved.contains(crab.id))
        .toList(growable: false);
  }

  /// Tải danh sách nhân viên cho khu đang giao việc.
  Future<List<HarvestAssignmentStaff>> loadStaff({
    required String farmingAreaId,
  }) async {
    _requireArea(farmingAreaId);
    final generation = _generation;
    final staff = await _api.fetchHarvestAssignmentStaff(
      _session.token,
      farmingAreaId: farmingAreaId,
    );
    _checkScope(farmingAreaId, generation);
    return staff;
  }

  /// Tải danh sách các cua được AI gợi ý thu hoạch.
  Future<List<Map<String, dynamic>>> loadAiHarvestCandidates({
    required String farmingAreaId,
    String? boxId,
    int take = 100,
  }) async {
    _requireArea(farmingAreaId);
    final generation = _generation;

    final notifications = await _api.fetchMyNotifications(
      _session.token,
      activeMoltingOnly: true,
    );
    _checkScope(farmingAreaId, generation);
    final moltNotifications = notifications
        .where(_isMoltingNotification)
        .toList()
      ..sort((a, b) => _notificationTime(b).compareTo(_notificationTime(a)));

    final candidates = <Map<String, dynamic>>[];
    if (moltNotifications.isNotEmpty) {
      final notificationsByBox = <String, Map<String, dynamic>>{};
      for (final notification in moltNotifications) {
        final boxId = _moltingNotificationBoxId(notification);
        final key = boxId ?? _moltingBoxCode(notification);
        if (key != null) {
          notificationsByBox.putIfAbsent(key, () => notification);
        }
      }
      final latestBoxNotifications = notificationsByBox.values.toList(
        growable: false,
      );

      final farmCrabs = await _api.fetchFarmCrabs(
        _session.token,
        farmingAreaId,
      );
      _checkScope(farmingAreaId, generation);
      final reserved = await _api.fetchOpenHarvestAssignmentCrabIds(
        _session.token,
        farmingAreaId: farmingAreaId,
      );
      _checkScope(farmingAreaId, generation);

      for (final notification in latestBoxNotifications) {
        final targetBoxId = _moltingNotificationBoxId(notification);
        final code = _moltingBoxCode(notification);
        final detectedAt = _notificationTime(notification).toIso8601String();
        candidates.addAll(
          farmCrabs.crabs
              .where((crab) =>
                  crab.areaId == farmingAreaId &&
                  crab.boxId.isNotEmpty &&
                  (boxId == null || crab.boxId == boxId) &&
                  (targetBoxId == null
                      ? crab.boxCode.trim().toUpperCase() == code
                      : crab.boxId == targetBoxId) &&
                  const {'alive', 'molting'}
                      .contains(crab.rawStatus.trim().toLowerCase()) &&
                  !reserved.contains(crab.id))
              .map((crab) => <String, dynamic>{
                    'crabId': crab.id,
                    'crabCode': crab.crabCode,
                    'boxId': crab.boxId,
                    'boxCode': crab.boxCode,
                    'weightGram': crab.weight,
                    'condition': crab.healthStatus,
                    'moltingStage': crab.growthStage,
                    'crabStatus': crab.rawStatus,
                    'moltingStartedAt': crab.moltingStartedAt,
                    'moltingReviewExpiresAt': notification['moltingReviewExpiresAt'] ??
                        notification['MoltingReviewExpiresAt'],
                    'notificationId':
                        (notification['id'] ?? notification['Id'] ?? '')
                            .toString(),
                    'detectionId': _moltingDetectionId(notification),
                    'detectionType': 'molt',
                    'confidence': null,
                    'detectedAt': detectedAt,
                    'modelVersion': 'notification-feed',
                    'mediaId': null,
                    'imageContentUrl': null,
                    'resultJson': null,
                    'isBoxLevelMoltingDetection': true,
                  }),
        );
      }
    }

    final List<Map<String, dynamic>> rows;
    try {
      rows = await _api.fetchAiHarvestCandidates(
        _session.token,
        farmingAreaId: farmingAreaId,
        boxId: boxId,
        take: take,
      );
    } on CloudApiException {
      _checkScope(farmingAreaId, generation);
      if (candidates.isEmpty) rethrow;
      return candidates;
    }
    _checkScope(farmingAreaId, generation);
    final alertedCrabIds = candidates
        .map((row) => DesktopAiReview.value(row, 'crabId'))
        .toSet();
    candidates.addAll(rows.where((row) {
      final label = DesktopAiReview.label(row);
      final detectionId = DesktopAiReview.value(row, 'detectionId');
      final crabId = DesktopAiReview.value(row, 'crabId');
      return (label == 'molt' || label == 'uncertain') &&
          detectionId.isNotEmpty &&
          crabId.isNotEmpty &&
          !alertedCrabIds.contains(crabId) &&
          !DesktopAiReview.instance.isDismissed(_session.user.id, detectionId);
    }));
    candidates.sort((a, b) => DesktopAiReview.value(b, 'detectedAt')
        .compareTo(DesktopAiReview.value(a, 'detectedAt')));
    return candidates;
  }

  void dismissUnlinkedCandidate({
    required String farmingAreaId,
    required String detectionId,
  }) {
    _requireArea(farmingAreaId);
    DesktopAiReview.instance.dismiss(_session.user.id, detectionId);
  }

  Future<void> rejectMoltingCandidate({
    required String farmingAreaId,
    required String notificationId,
    required String crabId,
  }) async {
    _requireArea(farmingAreaId);
    final generation = _generation;
    await _api.rejectMoltingNotification(
      _session.token,
      notificationId,
      crabId: crabId,
    );
    _checkScope(farmingAreaId, generation);
  }

  Future<void> confirmMoltingCandidate({
    required String farmingAreaId,
    required String notificationId,
    required String crabId,
    required String condition,
  }) async {
    _requireArea(farmingAreaId);
    final generation = _generation;
    await _api.confirmMoltingNotification(
      _session.token,
      notificationId,
      crabId: crabId,
      condition: condition,
    );
    _checkScope(farmingAreaId, generation);
  }

  static bool _isMoltingNotification(Map<String, dynamic> notification) {
    final typeCode =
        (notification['typeCode'] ?? notification['TypeCode'] ?? '')
            .toString()
            .toLowerCase();
    final text = '${notification['title'] ?? notification['Title'] ?? ''} '
            '${notification['body'] ?? notification['Body'] ?? ''}'
        .toLowerCase();
    return typeCode.contains('molting') ||
        text.contains('ai nhận diện cua lột');
  }

  static DateTime _notificationTime(Map<String, dynamic> notification) =>
      DateTime.tryParse(
        (notification['createdAt'] ?? notification['CreatedAt'] ?? '')
            .toString(),
      ) ??
      DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

  static String? _moltingBoxCode(Map<String, dynamic> notification) {
    final text = '${notification['title'] ?? notification['Title'] ?? ''} '
            '${notification['body'] ?? notification['Body'] ?? ''}'
        .toUpperCase();
    return RegExp(r'\bBOX-[A-Z0-9][A-Z0-9-]*\b').firstMatch(text)?.group(0);
  }

  static String? _moltingNotificationBoxId(Map<String, dynamic> notification) {
    final type =
        (notification['targetType'] ?? notification['TargetType'])?.toString();
    final id = (notification['targetId'] ?? notification['TargetId'])?.toString();
    return type?.toLowerCase() == 'box' && id != null && id.isNotEmpty ? id : null;
  }

  static String _moltingDetectionId(Map<String, dynamic> notification) {
    final evidenceImageUrl = (notification['evidenceImageUrl'] ??
            notification['EvidenceImageUrl'] ??
            '')
        .toString();
    return RegExp(r'/ai/detections/([0-9a-fA-F-]+)/image')
            .firstMatch(evidenceImageUrl)
            ?.group(1) ??
        '';
  }

  /// Tải ảnh phát hiện AI (dạng nhị phân) từ BE.
  Future<Uint8List> loadAiDetectionImage({
    required String farmingAreaId,
    required String detectionId,
  }) async {
    _requireArea(farmingAreaId);
    final generation = _generation;

    final bytes = await _api.fetchAiDetectionImage(
      _session.token,
      detectionId,
      farmingAreaId: farmingAreaId,
    );

    _checkScope(farmingAreaId, generation);
    return bytes;
  }

  /// Tạo task. Điều kiện nghiệp vụ cuối cùng vẫn do BE xác thực.
  Future<List<Map<String, dynamic>>> loadDueCrabs(String areaId) async {
    _requireArea(areaId);
    final generation = _generation;
    final rows = await _api.fetchHarvestDueCrabs(_session.token, farmingAreaId: areaId);
    _checkScope(areaId, generation);
    return rows;
  }

  Future<Map<String, dynamic>> createAssignment({
    required String farmingAreaId,
    required String assignedToUserId,
    required List<String> crabIds,
    List<String> moltCrabIds = const [],
    bool rearingLimit = false,
    bool confirmUrgent = false,
    String? notes,
    bool selfPerform = false,
  }) {
    _requireArea(farmingAreaId);
    if (!selfPerform && assignedToUserId.trim().isEmpty) {
      throw CloudApiException('Vui lòng chọn nhân viên nhận việc.');
    }
    if (crabIds.isEmpty ||
        crabIds.any((id) => id.trim().isEmpty) ||
        crabIds.toSet().length != crabIds.length) {
      throw CloudApiException('Chọn ít nhất một con cua.');
    }

    return _api.createHarvestAssignment(
      _session.token,
      farmingAreaId: farmingAreaId,
      assignedToUserId: assignedToUserId,
      crabIds: crabIds,
      moltCrabIds: moltCrabIds,
      rearingLimit: rearingLimit,
      confirmUrgent: confirmUrgent,
      notes: notes,
      selfPerform: selfPerform,
    );
  }
}
