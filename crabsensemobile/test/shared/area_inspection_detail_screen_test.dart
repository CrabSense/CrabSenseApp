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
                            'totalBoxCount': 10,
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
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Gửi kết quả kiểm tra'),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester.widget<TextFormField>(find.byType(TextFormField).at(1)).enabled,
      isFalse,
    );
    for (final input in ['-2', '1.5', '0', '11']) {
      await tester.enterText(find.byType(TextFormField).at(0), input);
      await tester.pump();
      expect(
        tester.widget<TextFormField>(find.byType(TextFormField).at(1)).enabled,
        isFalse,
      );
    }
    await tester.enterText(find.byType(TextFormField).at(0), '6');
    await tester.pump();
    expect(find.text('Chênh lệch so với dự kiến: +1 con'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(0), '4');
    await tester.pump();
    expect(find.text('Chênh lệch so với dự kiến: -1 con'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(0), '5');
    await tester.pump();
    expect(
      tester.widget<TextFormField>(find.byType(TextFormField).at(1)).enabled,
      isTrue,
    );
    await tester.enterText(find.byType(TextFormField).at(1), '4');
    await tester.pump();
    await tester.enterText(find.byType(TextFormField).at(4), '1');
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text('Đã phân loại: 5 / 5 con'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.scrollUntilVisible(
      find.text('Đạt'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Đạt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gửi kết quả kiểm tra'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận gửi'));
    await tester.pumpAndSettle();
    expect(submitted, {
      'expectedVersion': 3,
      'actualQuantity': 5,
      'healthyQuantity': 4,
      'weakQuantity': 0,
      'injuredQuantity': 0,
      'deadQuantity': 1,
      'result': 'Good',
      'notes': '',
    });
  });
}
