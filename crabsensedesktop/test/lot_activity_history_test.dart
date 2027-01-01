import 'package:crab_farm_monitor_desktop/widgets/lot/crab_lot_activity_details.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crab_farm_monitor_desktop/widgets/lot/crab_lot_activity_history.dart';

void main() {
  testWidgets('Displays recorded area events and loads next page',
      (tester) async {
    final offsets = <int>[];
    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: CrabLotActivityHistory(load: (offset) async {
        offsets.add(offset);
        return {
          'events': [
            if (offset == 0)
              {
                'action': 'Area:Submitted',
                'createdAt': '2026-12-21T08:00:00Z',
                'userName': 'Nhân viên A',
                'areaName': 'Khu A',
                'actualQuantity': 5,
                'deadQuantity': 1,
                'result': 'Good'
              }
            else
              {
                'action': 'CreateCrabLot',
                'createdAt': '2026-12-20T08:00:00Z',
                'userName': 'Quản lý'
              },
          ],
          'hasMore': offset == 0,
        };
      }),
    ))));
    await tester.pumpAndSettle();
    expect(find.text('Gửi báo cáo kiểm tra khu'), findsOneWidget);
    expect(find.textContaining('Khu vực: Khu A'), findsOneWidget);
    await tester.ensureVisible(find.text('Tải thêm hoạt động'));
    await tester.tap(find.text('Tải thêm hoạt động'));
    await tester.pumpAndSettle();
    expect(offsets, [0, 1]);
    expect(find.text('Tạo lô cua'), findsOneWidget);
    expect(find.text('Gửi báo cáo kiểm tra khu'), findsOneWidget);
  });

  testWidgets('Shows empty and failure states without synthetic events',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: CrabLotActivityHistory(
      load: (_) async => {'events': [], 'hasMore': false},
    ))));
    await tester.pumpAndSettle();
    expect(find.text('Chưa có nhật ký hoạt động được ghi nhận cho lô này.'),
        findsOneWidget);
  });
  testWidgets('Groups only consecutive manager records from the same area task',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
      child: CrabLotActivityHistory(
          load: (_) async => {
                'events': [
                  {
                    'id': 'area:task:3',
                    'action': 'Area:ManagerConfirmed',
                    'userId': 'manager',
                    'userName': 'Quản lý',
                    'areaName': 'Khu A',
                    'createdAt': '2026-12-22T08:00:01Z'
                  },
                  {
                    'id': 'area:task:2',
                    'action': 'Area:Submitted',
                    'userId': 'manager',
                    'userName': 'Quản lý',
                    'areaName': 'Khu A',
                    'createdAt': '2026-12-22T08:00:00Z'
                  },
                  {
                    'id': 'area:other:1',
                    'action': 'Area:Submitted',
                    'userId': 'staff',
                    'userName': 'Nhân viên',
                    'areaName': 'Khu B',
                    'createdAt': '2026-12-21T08:00:00Z'
                  },
                ],
                'hasMore': false,
              }),
    ))));
    await tester.pumpAndSettle();
    expect(find.text('Quản lý kiểm tra trực tiếp khu'), findsOneWidget);
    expect(find.textContaining('Gửi báo cáo kiểm tra khu'), findsNWidgets(2));
    expect(find.byIcon(Icons.fact_check_outlined), findsOneWidget);
    expect(find.byIcon(Icons.send_outlined), findsOneWidget);
  });

  testWidgets('Inspection history renders readable quantities instead of IDs',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: CrabLotActivityHistory(
              load: (_) async => {
                    'events': [
                      {
                        'action': 'AcceptDirectCrabLotInspection',
                        'userId': 'internal-manager',
                        'details':
                            'AssignmentId=internal-task; ReportId=internal-report; '
                                'Result=Bad; DeclaredQuantity=4; DeclaredDOA=0; '
                                'ActualQuantity=4; ActualDOA=4; ActualLiveQuantity=0; '
                                'Status=PendingInspection->REJECTED',
                      },
                    ],
                    'hasMore': false,
                  }),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chi tiết ghi nhận'));
    await tester.pumpAndSettle();
    expect(find.text('Kết quả: Không đạt'), findsOneWidget);
    expect(find.text('Thực nhận: 4 con'), findsOneWidget);
    expect(find.text('Chết khi kiểm tra: 4 con'), findsOneWidget);
    expect(find.text('Trạng thái lô: Chờ kiểm tra → Không tiếp nhận'),
        findsOneWidget);
    expect(find.textContaining('internal-'), findsNothing);
    expect(find.textContaining('AssignmentId='), findsNothing);
  });

  test('Formats stocking and closure records and preserves written notes', () {
    expect(
      lotActivityDetails('StockingShortfallReported',
          '{"AssignmentId":"abc","MissingQuantity":1,"Reason":"Cua chết; đã kiểm lại","ReportedTarget":5}'),
      [
        'Số cua thiếu: 1 con',
        'Chỉ tiêu lúc báo thiếu: 5 con',
        'Lý do: Cua chết; đã kiểm lại'
      ],
    );
    expect(
      lotActivityDetails('REGISTER_STOCKING_CRABS',
          'AssignmentId=abc; RegisteredInOperation=4; Remaining=0;'),
      ['Đã phân hộp trong lượt này: 4 con', 'Còn phải thả: 0 con'],
    );
    expect(
      lotActivityDetails('CloseCrabLot', 'LOT-A|registered=4|harvested=3'),
      ['Mã lô: LOT-A', 'Đã phân hộp: 4 con', 'Đã thu hoạch: 3 con'],
    );
    expect(
      lotActivityDetails(
          'SoftDeleteCrabLot', 'LotCode=LOT-A; Reason=Tạo trùng; đã đối chiếu'),
      ['Mã lô: LOT-A', 'Lý do: Tạo trùng; đã đối chiếu'],
    );
    expect(lotActivityDetails('Area:Submitted', 'Ghi chú kiểm tra; đủ số'),
        ['Ghi chú kiểm tra; đủ số']);
  });
}
