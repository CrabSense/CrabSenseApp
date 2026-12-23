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
}
