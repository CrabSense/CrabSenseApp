// 2026-12-01 10:23 (+07): các lệnh gọi máy chủ cho màn "Giao kiểm tra hộp" của Quản lý trại.
import '../models/auth_models.dart';
import '../models/box_inspection.dart';
import '../models/harvest_assignment.dart';
import '../models/production_models.dart';
import 'cloud_api_client.dart';

class BoxInspectionBoard {
  const BoxInspectionBoard({
    required this.items,
    required this.staff,
    required this.boxes,
  });

  final List<BoxInspectionItem> items;
  final List<HarvestAssignmentStaff> staff;
  final List<BoxRecord> boxes;
}

class BoxInspectionService {
  BoxInspectionService({
    required AuthSession session,
    CloudApiClient? api,
  })  : _session = session,
        _api = api ?? CloudApiClient();

  AuthSession _session;
  final CloudApiClient _api;
  int _generation = 0;

  void updateSession(AuthSession session) {
    ++_generation;
    _session = session;
  }

  String get selectedAreaLabel {
    final area = _session.selectedFarm;
    if (area.code.isEmpty || area.code == area.name) return area.name;
    return '${area.code} — ${area.name}';
  }

  /// Chỉ Quản lý trại, và chỉ khu đang chọn trong phần mềm.
  void _requireArea(String areaId) {
    if (_session.user.role != UserRoles.farmManager ||
        areaId.trim().isEmpty ||
        areaId != _session.selectedFarm.id ||
        !_session.farms.any((f) => f.id == areaId)) {
      throw CloudApiException('Khu nuôi hoặc quyền Quản lý không hợp lệ.');
    }
  }

  Future<BoxInspectionBoard> load(String areaId) async {
    _requireArea(areaId);
    final generation = _generation;
    final rows = await _api.fetchBoxInspections(_session.token,
        farmingAreaId: areaId);
    final staff = await _api.fetchHarvestAssignmentStaff(_session.token,
        farmingAreaId: areaId);
    final boxes =
        await _api.fetchAllBoxes(_session.token, areaId: areaId);
    if (generation != _generation) {
      throw CloudApiException('Khu nuôi hoặc phiên đã thay đổi.');
    }
    return BoxInspectionBoard(
      items: rows.map(BoxInspectionItem.fromJson).toList(),
      staff: staff,
      boxes: boxes
          .where((box) => box.areaId == null || box.areaId == areaId)
          .toList()
        ..sort((a, b) => a.boxCode.compareTo(b.boxCode)),
    );
  }

  Future<void> assign(
    String areaId, {
    required String boxId,
    required String staffId,
    required DateTime dueAt,
    required String instructions,
  }) {
    _requireArea(areaId);
    return _api.sendBoxInspection(_session.token, farmingAreaId: areaId, body: {
      'boxId': boxId,
      'assignedToUserId': staffId,
      'dueAt': dueAt.toUtc().toIso8601String(),
      'instructions': instructions.trim(),
    });
  }

  Future<void> cancel(String areaId, String id, String reason) {
    _requireArea(areaId);
    return _api.sendBoxInspection(_session.token,
        farmingAreaId: areaId,
        id: id,
        action: 'cancel',
        body: {'reason': reason.trim()});
  }

  Future<void> complete(String areaId, String id, String resultNote) {
    _requireArea(areaId);
    return _api.sendBoxInspection(_session.token,
        farmingAreaId: areaId,
        id: id,
        action: 'complete',
        body: {'resultNote': resultNote.trim()});
  }
}
