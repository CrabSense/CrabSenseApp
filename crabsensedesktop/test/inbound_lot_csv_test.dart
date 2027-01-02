import 'package:crab_farm_monitor_desktop/models/production_models.dart';
import 'package:crab_farm_monitor_desktop/utils/inbound_lot_csv.dart';
import 'package:flutter_test/flutter_test.dart';

FarmingBatchRecord lot(
  String code,
  String stage, {
  int? received,
  int? dead,
  int? shortfall,
  int? target,
  int? registered,
}) =>
    FarmingBatchRecord(
      id: code,
      boxId: '',
      batchCode: code,
      supplierName: 'Nhà cung cấp, A',
      startDate: DateTime(2026, 12, 31),
      initialQuantity: 5,
      currentQuantity: 0,
      registrationTargetQuantity: target,
      registeredQuantity: registered,
      actualReceivedQuantity: received,
      inspectionDeadQuantity: dead,
      approvedStockingShortfallQuantity: shortfall,
      status: stage,
      inboundStage: stage,
    );

void main() {
  test('CSV includes the three table quantities and all selected statuses', () {
    final rows = buildInboundLotCsv([
      lot('LOT-A', 'COMPLETED',
          received: 5, dead: 0, shortfall: 1, target: 4, registered: 4),
      lot('LOT-B', 'CANCELLED'),
      lot('LOT-C', 'REJECTED', received: 5, dead: 5),
    ]).trimRight().split('\n');

    expect(rows, hasLength(4));
    expect(rows.first,
        contains('Số lượng giao,Thực nhận,Chết khi kiểm tra,Thiếu khi thả,'));
    expect(rows.first, contains('Đã phân hộp,Tiến độ phân hộp,Trạng thái'));
    expect(rows[1], contains('"Nhà cung cấp, A",5,5,0,1,4,100%,'));
    expect(rows[2], startsWith('LOT-B,'));
    expect(rows[2], contains('"Nhà cung cấp, A",5,,,,'));
    expect(rows[2], endsWith(',0,,Đã hủy'));
    expect(rows[3], startsWith('LOT-C,'));
    expect(rows[3], contains('"Nhà cung cấp, A",5,5,5,,'));
    expect(rows[3], endsWith(',Không tiếp nhận'));
  });
}
