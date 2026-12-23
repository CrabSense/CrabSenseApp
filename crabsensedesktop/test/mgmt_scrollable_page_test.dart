import 'package:crab_farm_monitor_desktop/widgets/shared/mgmt_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('short window keeps footer reachable by scrolling',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MgmtScrollablePage(
            minimumHeight: 620,
            child: Column(
              children: [
                SizedBox(height: 240),
                Expanded(child: SizedBox()),
                Text('Footer'),
              ],
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final footer = find.text('Footer');
    expect(tester.getBottomLeft(footer).dy, greaterThan(360));
    await tester.drag(
        find.byType(SingleChildScrollView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(footer.hitTestable(), findsOneWidget);
    await tester.binding.setSurfaceSize(const Size(1100, 800));
    await tester.pumpAndSettle();
    expect(footer.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
