import '../utils/farm_layout_mapper.dart';
import 'box_status.dart';
import 'crab_condition.dart';
import 'production_models.dart';

enum BoxUiStatus { occupied, empty, maintenance, locked, offline }

enum BoxHealthUi { none, healthy, monitoring, molting, alert }

enum BoxStatusFilter { all, occupied, empty, maintenance, locked, offline }

enum BoxHealthFilter { all, healthy, monitoring, molting, alert, empty }

enum BoxListSort { newest, codeAz, codeZa, mostAlerts, watchFirst, emptyFirst }

class BoxListItem {
  const BoxListItem({
    required this.box,
    required this.areaId,
    required this.areaCode,
    required this.areaName,
    required this.rowId,
    required this.rowCode,
    required this.rowName,
    this.deviceOnline = 0,
    this.deviceTotal = 0,
    this.cameraOnline,
  });

  final BoxRecord box;
  final String areaId;
  final String areaCode;
  final String areaName;
  final String rowId;
  final String rowCode;
  final String rowName;
  final int deviceOnline;
  final int deviceTotal;
  final bool? cameraOnline;

  String get displayName => box.title;

  String get placeLabel {
    final khu = areaName.trim().isEmpty ? areaCode : areaName;
    final day = rowName.trim().isEmpty ? rowCode : rowName;
    return '$khu • $day';
  }

  bool get hasCrab => box.hasCrab;

  bool get hasAlert => box.alertCount > 0;

  DateTime? get updatedAt =>
      box.aiUpdatedAt ?? box.crabInBoxSince ?? box.emptySince;

  bool get isStale {
    final at = updatedAt;
    if (at == null) return false;
    return DateTime.now().difference(at).inHours >= 24;
  }

  CrabCondition get crabCondition => CrabConditionX.parse(
        condition: box.crabCondition,
        moltingStage: box.crabMoltingStage,
        crabStatus: box.crabStatus,
        hasCrab: hasCrab,
      );

  BoxUiStatus get uiStatus {
    final s = box.status.trim().toLowerCase();
    if (s == 'offline' || s == 'disconnected') return BoxUiStatus.offline;
    if (s == 'locked' || (!hasCrab && s != 'empty' && s != 'maintenance')) return BoxUiStatus.locked;
    if (s == 'maintenance') return BoxUiStatus.maintenance;
    if (deviceTotal > 0 && deviceOnline == 0 && s != 'active' && !hasCrab) {
      if (s == 'offline') return BoxUiStatus.offline;
    }
    if (!hasCrab) return BoxUiStatus.empty;
    return BoxUiStatus.occupied;
  }

  BoxHealthUi get healthUi => switch (boxUiStatus(box)) {
        BoxStatus.empty || BoxStatus.deceased => BoxHealthUi.none,
        BoxStatus.normal => BoxHealthUi.healthy,
        BoxStatus.watch => BoxHealthUi.monitoring,
        BoxStatus.molting => BoxHealthUi.molting,
        BoxStatus.alert => BoxHealthUi.alert,
      };

  bool get canAddCrab => !hasCrab && box.status.trim().toLowerCase() == 'empty';

  BoxListItem withDevices({
    required int online,
    required int total,
    bool? cameraOnline,
  }) {
    return BoxListItem(
      box: box,
      areaId: areaId,
      areaCode: areaCode,
      areaName: areaName,
      rowId: rowId,
      rowCode: rowCode,
      rowName: rowName,
      deviceOnline: online,
      deviceTotal: total,
      cameraOnline: cameraOnline,
    );
  }
}
