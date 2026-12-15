import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/auth_models.dart';
import 'cloud_api_client.dart';
import 'desktop_ai_review.dart';

/// Một thông báo in-app do BE sinh ra (`be.Notifications`).
class AppNotification {
  const AppNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.isRead,
    this.alertId,
    this.typeCode,
    this.createdAt,
    this.evidenceImageUrl,
    this.reviewDetectionId,
    this.inspectionLotId,
    this.inspectionAreaId,
    this.targetType,
    this.targetId,
    this.targetAreaId,
  });

  final String id;
  final String title;
  final String body;
  final bool isRead;
  final String? alertId;
  final String? typeCode;
  final DateTime? createdAt;
  final String? evidenceImageUrl;
  final String? reviewDetectionId;
  final String? inspectionLotId;
  final String? inspectionAreaId;
  final String? targetType;
  final String? targetId;
  final String? targetAreaId;
  bool get isUncertainAi => reviewDetectionId != null;
  bool get isStaffInspectionReport =>
      typeCode == 'crab_lot_inspection_report_submitted';

  static String? _idFromBody(String body, String key) =>
      RegExp('$key\\s*:\\s*([0-9a-fA-F-]{36})').firstMatch(body)?.group(1);

  /// BE trả về cả camelCase và PascalCase tuỳ serializer — đọc cả hai.
  factory AppNotification.fromDto(Map<String, dynamic> m) {
    DateTime? parse(Object? raw) =>
        raw == null ? null : DateTime.tryParse('$raw');
    String str(Object? raw) => raw?.toString() ?? '';
    final typeCode = str(m['typeCode'] ?? m['TypeCode']);
    final body = str(m['body'] ?? m['Body']);
    final inspectionReport = typeCode == 'crab_lot_inspection_report_submitted';
    final lotCode = inspectionReport
        ? RegExp(r'Mã lô:\s*([^;]+)').firstMatch(body)?.group(1)?.trim()
        : null;
    return AppNotification(
      id: str(m['id'] ?? m['Id']),
      title: inspectionReport
          ? 'Báo cáo kiểm tra cần duyệt'
          : str(m['title'] ?? m['Title']),
      body: inspectionReport
          ? lotCode == null || lotCode.isEmpty
              ? 'Nhân viên đã gửi báo cáo kiểm tra. Nhấn để xem và đánh giá.'
              : 'Nhân viên đã gửi báo cáo kiểm tra lô $lotCode. Nhấn để xem và đánh giá.'
          : body,
      inspectionLotId: inspectionReport ? _idFromBody(body, 'LotId') : null,
      inspectionAreaId: inspectionReport ? _idFromBody(body, 'AreaId') : null,
      isRead: (m['isRead'] ?? m['IsRead']) == true,
      alertId: () {
        final v = str(m['alertId'] ?? m['AlertId']);
        return v.isEmpty ? null : v;
      }(),
      targetType: str(m["targetType"] ?? m["TargetType"]),
      targetId: str(m["targetId"] ?? m["TargetId"]),
      targetAreaId: str(m["targetAreaId"] ?? m["TargetAreaId"]),
      typeCode: typeCode.isEmpty ? null : typeCode,
      createdAt: parse(m['createdAt'] ?? m['CreatedAt']),
      evidenceImageUrl: () {
        final value = str(m['evidenceImageUrl'] ?? m['EvidenceImageUrl']);
        return value.isEmpty ? null : value;
      }(),
    );
  }
}

/// Notification Center phía Desktop: giữ danh sách + số chưa đọc, poll định kỳ.
class NotificationCenterService extends ChangeNotifier {
  NotificationCenterService({required AuthSession session, CloudApiClient? api})
      : _session = session,
        _api = api ?? CloudApiClient() {
    _review.addListener(notifyListeners);
  }

  AuthSession _session;
  final CloudApiClient _api;
  final _review = DesktopAiReview.instance;

  List<AppNotification> _items = const [];
  bool loading = false;
  String? error;
  Timer? _poll;

  List<AppNotification> get items => List.unmodifiable(_items.where((item) {
        final id = item.reviewDetectionId;
        return id == null || !_review.isDismissed(_session.user.id, id);
      }));
  int get unreadCount => items.where((item) {
        final id = item.reviewDetectionId;
        return !item.isRead &&
            (id == null || !_review.isRead(_session.user.id, id));
      }).length;
  Uri evidenceUri(String path) => _api.apiUri(path);
  Map<String, String> get evidenceHeaders => _api.authHeaders(_session.token);

  void updateSession(AuthSession session) {
    _session = session;
    _items = const [];
    error = null;
  }

  void startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 10), (_) {
      unawaited(load(silent: true));
    });
  }

  void stopPolling() => _poll?.cancel();

  Future<void> load({bool silent = false}) async {
    final session = _session;
    if (!silent) {
      loading = true;
      notifyListeners();
    }
    try {
      final rows = await _api.fetchMyNotifications(session.token);
      final uncertain = await _loadUncertainAi(session);
      if (!identical(session, _session)) return;
      _items = [...rows.map(AppNotification.fromDto), ...uncertain]
        ..sort((a, b) =>
            (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
      error = null;
    } on CloudApiException catch (e) {
      error = e.message;
    } catch (e) {
      error = '$e';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<List<AppNotification>> _loadUncertainAi(AuthSession session) async {
    if (!UserRoles.canUseDesktop(session.user.role) ||
        session.selectedFarm.id.isEmpty) {
      return const [];
    }
    try {
      final rows = await _api.fetchAiHarvestCandidates(
        session.token,
        farmingAreaId: session.selectedFarm.id,
      );
      final byDetectionId = <String, AppNotification>{};
      for (final row in rows) {
        final id = DesktopAiReview.value(row, 'detectionId');
        final box = DesktopAiReview.value(row, 'boxCode');
        if (DesktopAiReview.label(row) != 'uncertain' ||
            id.isEmpty ||
            box.isEmpty) {
          continue;
        }
        final mediaPath = DesktopAiReview.value(row, 'imageContentUrl');
        byDetectionId[id] = AppNotification(
          id: 'ai-review-$id',
          reviewDetectionId: id,
          title: 'AI chưa chắc chắn',
          body: 'Cần kiểm tra khả năng cua lột tại hộp $box.',
          isRead: false,
          createdAt:
              DateTime.tryParse(DesktopAiReview.value(row, 'detectedAt')),
          evidenceImageUrl:
              mediaPath.isEmpty ? null : '/ai/detections/$id/image',
        );
      }
      return byDetectionId.values.toList();
    } on CloudApiException {
      return const [];
    }
  }

  bool isRead(AppNotification notification) {
    final id = notification.reviewDetectionId;
    return notification.isRead ||
        (id != null && _review.isRead(_session.user.id, id));
  }

  Future<void> markRead(AppNotification n) async {
    if (isRead(n)) return;
    if (n.reviewDetectionId case final id?) {
      _review.markRead(_session.user.id, id);
      return;
    }
    // Optimistic: đổi trạng thái ngay để badge tụt, lỗi thì load lại từ BE.
    _items = _items
        .map((e) => e.id == n.id
            ? AppNotification(
                id: e.id,
                title: e.title,
                body: e.body,
                isRead: true,
                alertId: e.alertId,
                typeCode: e.typeCode,
                createdAt: e.createdAt,
                evidenceImageUrl: e.evidenceImageUrl,
                inspectionLotId: e.inspectionLotId,
                inspectionAreaId: e.inspectionAreaId,
                targetType: e.targetType,
                targetId: e.targetId,
                targetAreaId: e.targetAreaId,
              )
            : e)
        .toList();
    notifyListeners();
    try {
      await _api.markNotificationRead(_session.token, n.id);
    } catch (_) {
      await load(silent: true);
    }
  }

  void dismissUncertainAi(AppNotification notification) {
    if (notification.reviewDetectionId case final id?) {
      _review.dismiss(_session.user.id, id);
    }
  }

  Future<void> markAllRead() async {
    if (unreadCount == 0) return;
    for (final notification in items.where((item) => item.isUncertainAi)) {
      _review.markRead(_session.user.id, notification.reviewDetectionId!);
    }
    if (items.every(isRead)) return;
    try {
      await _api.markAllNotificationsRead(_session.token);
      await load(silent: true);
    } catch (e) {
      error = '$e';
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _review.removeListener(notifyListeners);
    super.dispose();
  }
}
