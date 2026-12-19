import '../models/box_status.dart';
import '../models/crab_box.dart';
import '../models/crab_condition.dart';
import '../models/farm_layout.dart';
import '../models/production_models.dart';

BoxStatus mapBoxApiStatus(String status) {
  final s = status.trim().toLowerCase();
  if (s.isEmpty) return BoxStatus.empty;
  return switch (s) {
    'empty' || 'available' || 'idle' || 'vacant' => BoxStatus.empty,
    'farming' || 'active' || 'occupied' => BoxStatus.normal,
    // Theo dõi (amber): BE `watch`, hoặc hộp đang bảo trì.
    'watch' || 'maintenance' || 'monitoring' => BoxStatus.watch,
    // Cảnh báo (đỏ): cách ly / bệnh / alert.
    'quarantine' || 'warning' || 'alert' || 'disease' => BoxStatus.alert,
    'molting' => BoxStatus.molting,
    // Cua chết / đã bán ⇒ BE trả hộp về trống, không còn là "sự cố".
    'dead' || 'deceased' || 'harvested' || 'sold' => BoxStatus.empty,
    _ => BoxStatus.normal,
  };
}

/// Tình trạng xấu nhất của cua trong hộp (BE trả `crabCondition`).
/// Hộp đang nuôi luôn có status `active`, nên nếu chỉ đọc `status` thì mọi hộp
/// đều xanh — màu phải lấy từ đây mới thấy được cua bệnh / đang lột.
BoxStatus mapCrabCondition(String? condition) =>
    CrabConditionX.parse(condition: condition, hasCrab: true).displayStatus;

/// Mức nghiêm trọng để gộp trạng thái hộp + tình trạng cua: lấy mức xấu hơn.
int _severity(BoxStatus s) => switch (s) {
      BoxStatus.alert => 3,
      BoxStatus.watch => 2,
      BoxStatus.molting => 1,
      _ => 0,
    };

BoxStatus _worstOf(BoxStatus a, BoxStatus b) =>
    _severity(b) > _severity(a) ? b : a;

bool isInactiveCrab(String? crabStatus, String? crabCondition) {
  bool matches(String? raw, Set<String> values) =>
      values.contains((raw ?? '').trim().toLowerCase());
  return matches(crabStatus, const {'dead', 'harvested', 'missing', 'sold'}) ||
      matches(crabCondition, const {'dead', 'harvested', 'sold'});
}

/// Trạng thái hiển thị (màu) của một hộp: kết hợp status hộp + tình trạng cua.
BoxStatus boxUiStatus(BoxRecord box) {
  final condition = CrabConditionX.parse(
    condition: box.crabCondition,
    crabStatus: box.crabStatus,
    moltingStage: box.crabMoltingStage,
    hasCrab: box.hasCrab,
  ).displayStatus;
  if (condition == BoxStatus.empty) return condition;
  if (box.alertCount > 0) return BoxStatus.alert;
  return _worstOf(condition, mapBoxApiStatus(box.status));
}

FarmMapBox toFarmMapBox({
  required BoxRecord box,
  required AreaRecord area,
  required RowRecord row,
}) {
  final uiStatus = boxUiStatus(box);
  final code = box.boxCode.trim().isNotEmpty ? box.boxCode : box.id;
  final crabCount = uiStatus == BoxStatus.empty ? 0 : (box.crabCount > 0 ? box.crabCount : 1);

  final display = uiStatus == BoxStatus.empty
      ? CrabBox(id: code, zone: area.areaCode, status: uiStatus)
      : CrabBox(
          id: code,
          zone: area.areaCode,
          status: uiStatus,
          crabId: box.crabTag ?? box.crabId,
          // No verified assessment is available in this record.
          healthScore: null,
          hasAlert: uiStatus == BoxStatus.alert || box.alertCount > 0,
        );

  return FarmMapBox(
    display: display,
    boxId: box.id,
    areaId: area.id,
    areaCode: area.areaCode,
    areaName: area.areaName,
    rowId: row.id,
    rowCode: row.rowCode,
    rowName: row.rowName,
    apiStatus: box.status,
    crabCount: crabCount,
    alertCount: box.alertCount,
    aiSummary: null,
    source: box,
  );
}

/// Resolve a box only from its authoritative row and authorized area inventory.
/// Never borrow another area's name or construct a replacement row.
FarmMapBox? scopedFarmMapBox({
  required BoxRecord box,
  required Map<String, AreaRecord> areas,
  required Map<String, RowRecord> rows,
  required String? selectedAreaId,
}) {
  final row = rows[box.rowId];
  if (row == null || (box.areaId != null && box.areaId != row.areaId) ||
      (selectedAreaId != null && selectedAreaId != row.areaId)) return null;
  final area = areas[row.areaId];
  if (area == null || area.id.isEmpty) return null;
  return toFarmMapBox(box: box, area: area, row: row);
}
