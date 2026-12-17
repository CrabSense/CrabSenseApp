import 'package:crab_farm_monitor_desktop/models/box_status.dart';
import 'package:crab_farm_monitor_desktop/models/crab_condition.dart';
import 'package:crab_farm_monitor_desktop/models/farm_layout.dart';
import 'package:crab_farm_monitor_desktop/models/production_models.dart';
import 'package:crab_farm_monitor_desktop/theme/dashboard_theme.dart';
import 'package:crab_farm_monitor_desktop/utils/farm_layout_mapper.dart';
import 'package:crab_farm_monitor_desktop/utils/crab_management_mapper.dart';
import 'package:crab_farm_monitor_desktop/widgets/box/detail/box_labels.dart';
import 'package:crab_farm_monitor_desktop/models/box_list_item.dart';
import 'package:crab_farm_monitor_desktop/widgets/box/management/box_mgmt_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('five visible statuses and matching card labels', () {
    const labels = {
      'Bình thường',
      'Cần theo dõi',
      'Hộp trống',
      'Lột xác',
      'Cảnh báo'
    };
    expect(BoxStatus.displayable.map((s) => s.label), unorderedEquals(labels));
    expect(CrabCondition.values.map((c) => c.label).toSet(), labels);
    expect(CrabConditionFilter.weak.label, 'Cần theo dõi');
    expect(CrabConditionFilter.problem.label, 'Cảnh báo');
  });

  test('occupancy and alert precedence across retained lifecycle signals', () {
    BoxStatus status(int count, String condition, {int alerts = 0}) =>
        boxUiStatus(BoxRecord(
            id: 'b',
            rowId: 'r',
            boxCode: 'B1',
            status: 'active',
            crabCount: count,
            crabCondition: condition,
            crabMoltingStage: 'premolt',
            alertCount: alerts));
    expect(status(0, 'problem'), BoxStatus.empty);
    expect(status(1, 'normal'), BoxStatus.molting);
    expect(status(1, 'weak'), BoxStatus.watch);
    expect(status(1, 'weak', alerts: 1), BoxStatus.alert);
    expect(status(1, 'harvested'), BoxStatus.empty);
  });

  test('box details, list and map agree across all five states', () {
    for (final key in [
      'normal',
      'weak',
      'empty',
      'premolt',
      'molting',
      'softshell',
      'problem'
    ]) {
      final expected = mapCrabCondition(key);
      final item = BoxListItem(
        box: BoxRecord(
            id: 'b',
            rowId: 'r',
            boxCode: 'B',
            status: 'active',
            crabCount: key == 'empty' ? 0 : 1,
            crabCondition: key),
        areaId: 'a',
        areaCode: 'A',
        areaName: 'Area',
        rowId: 'r',
        rowCode: 'R',
        rowName: 'Row',
      );
      expect(boxHealthLabel(item.healthUi), expected.label, reason: key);
      expect(boxHealthColor(item.healthUi), expected.color, reason: key);
      expect(boxCrabHealth(key).label, expected.label, reason: key);
      expect(boxCrabHealth(key).color, expected.color, reason: key);
    }
    for (final key in ['normal', 'weak', 'problem']) {
      expect(healthDisplayToCondition(mapDisplayHealth(key)), key);
      expect(mapHealthStatus(key).displayStatus, mapCrabCondition(key));
    }
  });

  group('mapCrabCondition', () {
    test('problem => cảnh báo, weak => cần theo dõi', () {
      expect(mapCrabCondition('problem'), BoxStatus.alert);
      expect(mapCrabCondition('weak'), BoxStatus.watch);
      expect(BoxStatus.alert.color, DashboardColors.risk);
    });

    test('lột (premolt / molting / softshell) => tím', () {
      for (final c in ['premolt', 'molting', 'softshell']) {
        expect(mapCrabCondition(c), BoxStatus.molting, reason: c);
        expect(BoxStatus.molting.color, DashboardColors.moltPurple, reason: c);
      }
    });

    test('chết / đã bán => trống hộp, không tô đỏ', () {
      for (final c in ['dead', 'harvested', 'sold']) {
        expect(mapCrabCondition(c), BoxStatus.empty, reason: c);
      }
      expect(mapBoxApiStatus('dead'), BoxStatus.empty);
      expect(mapBoxApiStatus('harvested'), BoxStatus.empty);
    });

    test('bình thường và giá trị lạ => xanh', () {
      expect(mapCrabCondition('normal'), BoxStatus.normal);
      expect(mapCrabCondition(null), BoxStatus.normal);
      expect(mapCrabCondition(''), BoxStatus.normal);
      expect(mapCrabCondition('khong-ton-tai'), BoxStatus.normal);
      expect(BoxStatus.normal.color, DashboardColors.healthy);
    });
  });

  group('toFarmMapBox — hộp active nhưng cua bệnh vẫn phải đổi màu', () {
    FarmMapBox map(
        {required String boxStatus, int crabCount = 0, String? crabCondition}) {
      return toFarmMapBox(
        box: BoxRecord(
          id: 'box-1',
          rowId: 'row-1',
          boxCode: 'BOX-0001',
          status: boxStatus,
          crabCount: crabCount,
          crabCondition: crabCondition,
        ),
        area: const AreaRecord(
          id: 'area-1',
          farmId: 'farm-1',
          areaCode: 'FARM-005',
          areaName: 'Khu thuc',
        ),
        row: const RowRecord(
          id: 'row-1',
          areaId: 'area-1',
          rowCode: 'A11',
          rowName: 'A11',
        ),
      );
    }

    test('box.status=active + cua problem => đỏ', () {
      final item =
          map(boxStatus: 'active', crabCount: 1, crabCondition: 'problem');
      expect(item.display.status, BoxStatus.alert);
      expect(item.display.hasAlert, isTrue);
    });

    test('box.status=active + cua molting => tím', () {
      final item =
          map(boxStatus: 'active', crabCount: 1, crabCondition: 'molting');
      expect(item.display.status, BoxStatus.molting);
    });

    test('box.status=active + cua normal => xanh', () {
      final item =
          map(boxStatus: 'active', crabCount: 1, crabCondition: 'normal');
      expect(item.display.status, BoxStatus.normal);
    });

    test('hộp trống => trống', () {
      expect(map(boxStatus: 'empty').display.status, BoxStatus.empty);
    });
  });

  group('CrabConditionX — chip tình trạng trên thẻ hộp', () {
    CrabCondition parse(String condition) => CrabConditionX.parse(
          condition: condition,
          hasCrab: true,
        );

    test('weak màu vàng, problem màu đỏ', () {
      expect(parse('weak'), CrabCondition.weak);
      expect(CrabCondition.weak.color, DashboardColors.monitoring);
      expect(CrabCondition.problem.color, DashboardColors.risk);
    });

    test('cả 3 mức lột đều tím', () {
      for (final c in ['premolt', 'molting', 'softshell']) {
        expect(parse(c).color, DashboardColors.moltPurple, reason: c);
      }
    });

    test('cua đã chết / bán => trống hộp', () {
      expect(parse('dead'), CrabCondition.empty);
      expect(parse('sold'), CrabCondition.empty);
      expect(
        CrabConditionX.parse(crabStatus: 'dead', hasCrab: true),
        CrabCondition.empty,
      );
    });

    test('bộ lọc cần theo dõi dùng mã weak', () {
      expect(
        CrabConditionFilter.values.map((f) => f.condition),
        contains(CrabCondition.weak),
      );
    });
  });
}
