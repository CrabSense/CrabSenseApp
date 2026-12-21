import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/models/harvest_assignment.dart';
import '../lib/widgets/lot/area_inspection_staff_picker.dart';

void main() {
  testWidgets('Picker appears above an existing root drawer overlay',
      (tester) async {
    OverlayEntry? drawer;
    var drawerClicks = 0;
    HarvestAssignmentStaff? result;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
      builder: (context) => TextButton(
        onPressed: () {
          drawer = OverlayEntry(
              builder: (drawerContext) => Positioned(
                    right: 0,
                    top: 0,
                    bottom: 0,
                    width: 350,
                    child: Material(
                        child: InkWell(
                      onTap: () => drawerClicks++,
                      child: Center(
                          child: TextButton(
                              onPressed: () async {
                                result = await showAreaInspectionStaffPicker(
                                    drawerContext,
                                    areaName: 'Khu 1',
                                    manager: const HarvestAssignmentStaff(
                                        id: 'manager', fullName: 'Quản lý'),
                                    staff: const [
                                      HarvestAssignmentStaff(
                                          id: 'staff',
                                          fullName: 'Nhân viên',
                                          userCode: 'S01')
                                    ]);
                              },
                              child: const Text('Phân công'))),
                    )),
                  ));
          Overlay.of(context, rootOverlay: true).insert(drawer!);
        },
        child: const Text('Mở chi tiết'),
      ),
    ))));
    await tester.tap(find.text('Mở chi tiết'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Phân công'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(780, 20));
    await tester.pumpAndSettle();
    expect(drawerClicks, 0);
    await tester.tap(find.widgetWithText(ListTile, 'S01'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận phân công'));
    await tester.pumpAndSettle();
    expect(result?.id, 'staff');
    drawer!.remove();
    drawer!.dispose();
  });
  testWidgets('Picker distinguishes staff and requires confirmation',
      (tester) async {
    HarvestAssignmentStaff? result;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
      builder: (context) => TextButton(
        onPressed: () async {
          result = await showAreaInspectionStaffPicker(context,
              areaName: 'Khu 1',
              manager: const HarvestAssignmentStaff(
                  id: 'manager', fullName: 'Quản lý'),
              staff: const [
                HarvestAssignmentStaff(
                    id: 'staff1', fullName: 'Hai Staff', userCode: 'S01'),
                HarvestAssignmentStaff(
                    id: 'staff2', fullName: 'Hai Staff', userCode: 'S02'),
              ]);
        },
        child: const Text('Mở'),
      ),
    ))));
    await tester.tap(find.text('Mở'));
    await tester.pumpAndSettle();
    expect(find.text('Hai Staff'), findsNWidgets(2));
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('Chọn người kiểm tra'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'S02');
    await tester.pumpAndSettle();
    expect(find.text('Hai Staff'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, 'S02'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    await tester.tap(find.text('Xác nhận phân công'));
    await tester.pumpAndSettle();
    expect(result?.id, 'staff2');
  });
}
