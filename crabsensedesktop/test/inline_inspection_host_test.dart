import 'package:crab_farm_monitor_desktop/widgets/lot/area_quality_form.dart';
import 'package:crab_farm_monitor_desktop/widgets/lot/inline_inspection_host.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Inspection replaces details and cancel restores them',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: InlineInspectionHost(
        child: Builder(
            builder: (context) => TextButton(
                  onPressed: () {
                    final scope = InlineInspectionHost.maybeOf(context)!;
                    scope.show(AreaInspectionDetailScreen(
                      task: const {'lotCode': 'LOT-1', 'totalBoxCount': 50},
                      onCancel: scope.close,
                      onSubmit: (_) async => scope.close(),
                    ));
                  },
                  child: const Text('Tự kiểm tra'),
                )),
      )),
    ));
    await tester.tap(find.text('Tự kiểm tra'));
    await tester.pumpAndSettle();
    expect(find.text('Tự kiểm tra'), findsNothing);
    expect(find.text('Đánh giá chất lượng cua'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('Đánh giá chất lượng cua'), findsNothing);
    expect(find.text('Tự kiểm tra'), findsOneWidget);

    await tester.tap(find.text('Tự kiểm tra'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), '5');
    await tester.pump();
    await tester.enterText(find.byType(TextFormField).at(1), '5');
    await tester.pump();
    await tester.scrollUntilVisible(find.text('Đạt'), 300,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Đạt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gửi báo cáo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận gửi'));
    await tester.pumpAndSettle();
    expect(find.text('Tự kiểm tra'), findsOneWidget);
  });
}
