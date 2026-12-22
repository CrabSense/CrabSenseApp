import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crab_farm_monitor_desktop/widgets/lot/area_inspection_recheck_form.dart';

void main() {
  testWidgets('cancel closes only the recheck form and preserves the drawer',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: Builder(
              builder: (context) => TextButton(
                    onPressed: () {
                      final overlay = Overlay.of(context, rootOverlay: true);
                      late final OverlayEntry drawer;
                      drawer = OverlayEntry(
                          builder: (context) => Positioned.fill(
                                child: Material(
                                    child: Column(children: [
                                  const Text('Chi tiết lô'),
                                  TextButton(
                                    onPressed: () =>
                                        showAreaInspectionRecheckForm(
                                      context,
                                      lotCode: 'LOT-001',
                                      areaName: 'Khu 1',
                                    ),
                                    child: const Text('Kiểm tra lại'),
                                  ),
                                ])),
                              ));
                      overlay.insert(drawer);
                    },
                    child: const Text('Mở lô'),
                  ))),
    ));
    await tester.tap(find.text('Mở lô'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kiểm tra lại'));
    await tester.pumpAndSettle();
    expect(find.text('Từ chối kiểm tra'), findsOneWidget);
    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(find.text('Từ chối kiểm tra'), findsNothing);
    expect(find.text('Chi tiết lô'), findsOneWidget);
    expect(find.text('Kiểm tra lại'), findsOneWidget);
  });
}
