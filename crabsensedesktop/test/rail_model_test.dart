// 2026-11-30 01:09 (+07): kiểm tra cách hiểu dữ liệu và chữ hiển thị của khung ray camera.
import 'package:crab_farm_monitor_desktop/models/rail.dart';
import 'package:flutter_test/flutter_test.dart';

RailStatus status([Map<String, dynamic> change = const {}]) =>
    RailStatus.fromJson({
      'id': 'r1',
      'code': 'RAIL-1',
      'farmingAreaId': 'a1',
      'homed': true,
      'online': true,
      'tiers': 2,
      'columns': 2,
      ...change,
    });

RailSlot slot([Map<String, dynamic> change = const {}]) => RailSlot.fromJson({
      'boxId': 'b1',
      'boxCode': 'H-01',
      'tier': 0,
      'column': 1,
      'enabled': true,
      'paused': false,
      'stopStatus': 'valid',
      ...change,
    });

RailCapture request(String id, String state,
        {String box = 'b1', String at = '2026-11-30T01:00:00Z'}) =>
    RailCapture.fromJson({
      'id': id,
      'railId': 'r1',
      'boxId': box,
      'status': state,
      'requestedAt': at,
    });

RailRun run(String id, {String? media, String box = 'b1', String? finished}) =>
    RailRun.fromJson({
      'id': id,
      'kind': 'scheduled',
      'phase': 'done',
      'boxId': box,
      'mediaAssetId': media,
      'finishedAt': finished,
    });

void main() {
  test('server time without a zone is read as UTC', () {
    expect(parseServerTime('2026-11-30T01:02:03')!.toUtc(),
        DateTime.utc(2026, 11, 30, 1, 2, 3));
    expect(parseServerTime('2026-11-30T08:02:03+07:00')!.toUtc(),
        DateTime.utc(2026, 11, 30, 1, 2, 3));
    expect(parseServerTime(null), isNull);
    expect(railWhen(null), '—');
    expect(railWhen(DateTime(2026, 11, 3, 8, 5, 9)), '03/11 08:05');
    expect(railWhen(DateTime(2026, 11, 3, 8, 5, 9), full: true),
        '03/11/2026 08:05:09');
  });

  test('fields the server leaves out do not break parsing', () {
    final rail = RailStatus.fromJson({'id': 'r1', 'farmingAreaId': 'a1'});
    expect(rail.currentKind, isNull);
    expect(rail.positionX, isNull);
    expect(rail.tiers, 3);
    expect(rail.columns, 2);
    expect(slot({'stopStatus': null}).stopValid, isFalse);
    expect(run('1').mediaAssetId, isNull);
  });

  test('rail state shows what needs attention first', () {
    expect(status().state.$1, 'Sẵn sàng');
    expect(status({'error': true, 'online': false}).state.$1, 'Đang lỗi');
    expect(status({'online': false}).state.$1, 'Mất kết nối');
    expect(status({'currentKind': 'scheduled'}).state.$1, 'Đang chạy');
    expect(status({'homed': false}).state.$1, 'Chưa về gốc');
    expect(status().captureWarning, isNull);
    expect(status({'online': false}).captureWarning, contains('5 phút'));
    expect(
        status({'homed': false, 'currentKind': 'home'}).captureWarning, isNull);
  });

  test('capture button explains why it is disabled', () {
    expect(captureBlockReason(slot(), null), isNull);
    expect(captureBlockReason(slot({'enabled': false}), null), isNotNull);
    expect(captureBlockReason(slot({'stopStatus': 'stale'}), null),
        'Điểm dừng chưa hợp lệ');
    expect(
        captureBlockReason(slot(), request('1', 'waiting')), 'Đang chờ chụp');
    expect(captureBlockReason(slot(), request('1', 'capturing')), 'Đang chụp');
    expect(captureBlockReason(slot(), request('1', 'expired')), isNull);
    // Hộp tạm dừng lịch vẫn chụp theo yêu cầu được.
    expect(captureBlockReason(slot({'paused': true}), null), isNull);
  });

  test('only a waiting request can be cancelled', () {
    for (final state in const [
      'moving',
      'capturing',
      'done',
      'failed',
      'expired',
      'cancelled',
      'unknown',
    ]) {
      expect(request('1', state).canCancel, isFalse, reason: state);
    }
    expect(request('1', 'waiting').canCancel, isTrue);
  });

  test('each box keeps its open request, otherwise the newest one', () {
    final held = latestRequestByBox([
      request('old', 'waiting', at: '2026-11-30T01:00:00Z'),
      request('new', 'done', at: '2026-11-30T02:00:00Z'),
      request('a', 'done', box: 'b2', at: '2026-11-30T01:00:00Z'),
      request('b', 'failed', box: 'b2', at: '2026-11-30T02:00:00Z'),
    ]);
    expect(held['b1']!.id, 'old');
    expect(held['b2']!.id, 'b');
  });

  test('images are listed newest first and runs without one are skipped', () {
    final list = runsWithImage([
      run('1', media: 'm1', finished: '2026-11-30T01:00:00Z'),
      run('2', finished: '2026-11-30T03:00:00Z'),
      run('3', media: 'm3', finished: '2026-11-30T02:00:00Z'),
      run('4', media: 'm4', box: 'b2', finished: '2026-11-30T04:00:00Z'),
    ], boxId: 'b1');
    expect(list.map((r) => r.id), ['3', '1']);
  });

  test('the rack grid places boxes and leaves empty cells', () {
    final grid = railGrid(2, 2, [slot()]);
    expect(grid.length, 2);
    expect(grid[0][1]!.boxCode, 'H-01');
    expect(grid[0][0], isNull);
    expect(grid[1][1], isNull);
    expect(railCellName(0, 1), 'Tầng 1 · Cột 2');
  });

  // 2026-12-01 19:26 (+07): lưới xếp hộp đúng chỗ như sơ đồ Hiệu chuẩn.
  test('the rack grid follows the taught stops', () {
    RailSlot box(int n, int tier, int column, num? x, num? z) => slot({
          'boxId': '$n',
          'boxCode': '$n',
          'tier': tier,
          'column': column,
          'stopX': x,
          'stopZ': z,
        });
    final rack = [
      box(1, 0, 0, 130, 150),
      box(2, 0, 1, 130, 300),
      box(3, 1, 0, 130, 450),
      box(4, 1, 1, 430, 450),
      box(5, 2, 0, 430, 300),
      box(6, 2, 1, 430, 150),
    ];
    List<List<String?>> codes(List<RailSlot> slots) => railGrid(3, 2, slots)
        .map((row) => row.map((s) => s?.boxCode).toList())
        .toList();
    const byStop = [
      ['3', '4'],
      ['2', '5'],
      ['1', '6'],
    ];
    expect(codes(rack), byStop);
    expect(railSlotCellName(3, 2, rack, rack.first), 'Tầng 3 · Cột 1');
    expect(codes([...rack.take(5), box(6, 2, 1, null, null)]), byStop);
    expect(codes(rack.take(2).toList()), [
      ['1', '2'],
      [null, null],
      [null, null],
    ]);
    expect(codes([...rack.take(5), box(6, 2, 1, 430, 300)]), [
      ['1', '2'],
      ['3', '4'],
      ['5', '6'],
    ]);
  });

  // 2026-11-30 17:30 (+07): tên việc đang chạy, kể cả đặt gốc.
  test('job kinds have readable names', () {
    expect(railJobLabel(null), 'Không có');
    expect(railJobLabel('setzero'), 'Đặt gốc');
    expect(railJobLabel('goto'), 'Đưa camera tới điểm');
    // 2026-11-30 23:17 (+07): hai việc của chế độ chỉnh tay.
    expect(railJobLabel('release'), 'Nhả động cơ');
    expect(railJobLabel('hold'), 'Khóa động cơ');
  });

  test('date filters cover whole farm days', () {
    final day = DateTime(2026, 11, 5);
    expect(railDayQuery(day, end: false), '2026-11-05T00:00:00');
    expect(railDayQuery(day, end: true), '2026-11-05T23:59:59');
  });

  test('rule codes become readable messages', () {
    expect(railErrorMessage('BR-88', 409), contains('điểm dừng'));
    expect(railErrorMessage('BR-88', 409), contains('(BR-88)'));
    expect(railErrorMessage(null, 401), 'Phiên đăng nhập hết hạn.');
    expect(railErrorMessage('', 500), 'Máy chủ báo lỗi (500).');
    expect(railErrorMessage('Kho đầy', 503), 'Kho đầy');
  });
}
