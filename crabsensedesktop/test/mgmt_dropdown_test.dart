import 'package:crab_farm_monitor_desktop/widgets/shared/mgmt_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('selecting All resets a nullable filter', (tester) async {
    final selections = <String?>[];
    String? filter;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(builder: (context, update) {
          return Align(
            alignment: Alignment.topLeft,
            child: MgmtDropdown<String?>(
              width: 220,
              valueLabel: filter ?? 'Tất cả trạng thái',
              items: const [
                (null, 'Tất cả trạng thái'),
                ('Chờ duyệt', 'Chờ duyệt')
              ],
              onSelected: (value) => update(() {
                filter = value;
                selections.add(value);
              }),
            ),
          );
        }),
      ),
    ));
    await tester.tap(find.text('Tất cả trạng thái'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chờ duyệt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chờ duyệt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tất cả trạng thái'));
    await tester.pumpAndSettle();
    expect(selections, ['Chờ duyệt', null]);
    expect(find.text('Tất cả trạng thái'), findsOneWidget);
  });
}
