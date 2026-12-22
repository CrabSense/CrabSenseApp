import 'package:crabsensemobile/features/scheduled_tasks/presentation/area_inspection_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Area form calculates live count and confirms area payload', (
    tester,
  ) async {
    Map<String, dynamic>? submitted;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                submitted = await Navigator.of(context)
                    .push<Map<String, dynamic>>(
                      MaterialPageRoute(
                        builder: (_) => const AreaInspectionDetailScreen(
                          task: {
                            'id': 'task',
                            'lotCode': 'LOT-001',
                            'areaName': 'Khu A',
                            'plannedQuantity': 5,
                            'version': 3,
                          },
                        ),
                      ),
                    );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), '5');
    await tester.enterText(find.byType(TextFormField).at(1), '1');
    await tester.pump();
    expect(find.text('Số cua sống thực tế: 4 con'), findsOneWidget);
    await tester.ensureVisible(find.text('Đạt'));
    await tester.tap(find.text('Đạt'));
    await tester.drag(find.byType(ListView), const Offset(0, -700));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gửi báo cáo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận gửi'));
    await tester.pumpAndSettle();
    expect(submitted, {
      'expectedVersion': 3,
      'actualQuantity': 5,
      'deadQuantity': 1,
      'result': 'Good',
      'notes': '',
    });
  });
}

