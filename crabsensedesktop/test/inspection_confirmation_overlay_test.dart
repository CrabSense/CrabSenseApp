import 'package:crab_farm_monitor_desktop/widgets/lot/inspection_report_confirmation_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Confirmation appears above the lot drawer and returns its choice', (tester) async {
    bool? result;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(
        child: const Text('Open drawer'),
        onPressed: () {
          final overlay = Overlay.of(context, rootOverlay: true);
          late final OverlayEntry drawer;
          drawer = OverlayEntry(builder: (_) => Positioned.fill(
            child: Material(color: Colors.white, child: Builder(builder: (drawerContext) =>
              TextButton(child: const Text('Confirm inspection'), onPressed: () async {
                result = await showInspectionReportConfirmation(drawerContext,
                  total: 5, counts: [5, 0, 0, 0], isGood: true, managerConfirmation: true);
                drawer.remove();
                drawer.dispose();
              }),
            )),
          ));
          overlay.insert(drawer);
        },
      ),
    ))));
    await tester.tap(find.text('Open drawer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm inspection'));
    await tester.pumpAndSettle();
    expect(find.text('Xác nhận kết quả kiểm tra'), findsOneWidget);
    await tester.tap(find.text('Xác nhận kết quả'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });
}
