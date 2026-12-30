import 'package:crab_farm_monitor_desktop/theme/dashboard_theme.dart';
import 'package:crab_farm_monitor_desktop/models/crab_lot_inspection_models.dart';
import 'package:crab_farm_monitor_desktop/models/production_models.dart';
import 'package:crab_farm_monitor_desktop/widgets/lot/crab_lot_direct_inspection_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('over-declared receipts warn without blocking valid counts',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    CreateDirectCrabLotInspectionRequest? result;
    final lot = FarmingBatchRecord(
      id: 'lot',
      boxId: '',
      batchCode: 'LOT-TEST',
      startDate: DateTime(2026, 12, 26),
      initialQuantity: 100,
      currentQuantity: 100,
      status: 'PendingInspection',
    );
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        return TextButton(
          onPressed: () async {
            result = await showCrabLotDirectInspectionDialog(
              context,
              lot: lot,
              availableCapacity: 39,
              totalBoxCount: 1020,
            );
          },
          child: const Text('Open'),
        );
      }),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Số cua khai báo · 100 con'), findsOneWidget);
    expect(find.text('Cua khai báo chết'), findsNothing);
    expect(find.text('Cua sống dự kiến'), findsNothing);
    const received = 'Số cua thực nhận';
    Finder field(String label) {
      if (label == received) {
        return find.descendant(
          of: find.byKey(const ValueKey('actual-received-quantity')),
          matching: find.byType(TextField),
        );
      }
      return find.byWidgetPredicate((widget) =>
          widget is TextField &&
          (widget.decoration?.labelText == label ||
              (widget.decoration?.label is Text &&
                  (widget.decoration!.label! as Text).textSpan?.toPlainText() ==
                      label)));
    }

    Future<void> enter(String label, String value) async {
      final target = field(label);
      await tester.ensureVisible(target);
      await tester.enterText(target, value);
      await tester.pumpAndSettle();
    }

    bool enabled(String label) =>
        tester.widget<TextField>(field(label)).enabled!;
    final confirm = find.widgetWithText(FilledButton, 'Xác nhận kiểm tra');
    const recount = 'Nhập lại số cua thực nhận *';

    Future<void> tapFill(String label) async {
      final button = find.widgetWithText(TextButton, label);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    String currentValue(String label) =>
        tester.widget<TextField>(field(label)).controller!.text;

    const fillReceived = 'Điền số khai báo';
    const fillAccepted = 'Điền số tiếp nhận tối đa';
    const accepted = 'Số cua tiếp nhận';
    expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, fillAccepted))
            .onPressed,
        isNull);
    expect(tester.widget<TextField>(field('Cua khỏe')).decoration?.fillColor,
        isNotNull);
    expect(tester.widget<TextField>(field(accepted)).decoration?.fillColor,
        isNotNull);
    expect(find.text('Tiếp nhận tối đa 39 con'), findsNothing);
    final receivedDecoration =
        tester.widget<TextField>(field(received)).decoration;
    expect(receivedDecoration?.labelText, isNull);
    expect(receivedDecoration?.hintText, isNull);
    await enter(received, '0');
    expect(find.text('Tổng số cua phải ≥ 1.'), findsOneWidget);
    expect(enabled('Cua khỏe'), isFalse);
    await tapFill(fillReceived);
    expect(currentValue(received), '100');

    await enter(received, '100');
    expect(field(recount), findsNothing);
    expect(enabled('Cua khỏe'), isTrue);

    await enter(received, '1021');
    expect(enabled('Cua khỏe'), isFalse);
    final capacityError =
        find.textContaining('Số cua thực nhận tối đa là 1020 con');
    expect(capacityError, findsOneWidget);
    expect(
        tester.widget<Text>(capacityError).style?.color, DashboardColors.risk);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await enter(received, '101');
    expect(field(recount), findsNothing);
    expect(find.widgetWithText(TextButton, 'Nhập lại'), findsNothing);
    final warning = find
        .textContaining('Thực nhận 101 con, nhiều hơn 1 con so với khai báo');
    expect(warning, findsOneWidget);
    expect(tester.widget<Text>(warning).style?.color, DashboardColors.warning);
    expect(enabled('Cua khỏe'), isTrue);

    await enter(received, '1020');
    expect(find.textContaining('Cua sống thực tế:'), findsNothing);
    Color? summaryColor(int classified) => tester
        .widget<Text>(find.text('Đã phân loại: $classified / 1020 con'))
        .style
        ?.color;
    expect(summaryColor(0), DashboardColors.warning);
    final deadField = field('Cua chết');
    await tester.ensureVisible(deadField);
    await tester.tap(deadField);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(deadField).controller!.selection,
        const TextSelection(baseOffset: 0, extentOffset: 1));
    await enter('Cua chết', '1021');
    expect(summaryColor(1021), DashboardColors.risk);
    expect(find.text('Phân loại vượt 1 con so với thực nhận.'), findsOneWidget);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await enter('Cua chết', '0');
    await enter('Cua khỏe', '1020');
    expect(summaryColor(1020), DashboardColors.healthy);
    expect(find.text('Cua sống thực tế: 1020 con'), findsOneWidget);
    expect(tester.widget<TextField>(field('Cua khỏe')).decoration?.fillColor,
        isNull);
    expect(find.text('Tiếp nhận tối đa 39 con'), findsOneWidget);
    final good = find.text('Đạt');
    await tester.ensureVisible(good);
    await tester.tap(good);
    await tester.pumpAndSettle();
    await enter('Số cua tiếp nhận', '0');
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.textContaining('lô sẽ chuyển sang Không tiếp nhận'), findsOneWidget);
    expect(result, isNull);
    await tester.tap(find.widgetWithText(TextButton, 'Quay lại'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(tester.widget<TextField>(field('Số cua tiếp nhận')).controller!.text,
        '0');

    await tapFill(fillAccepted);
    expect(currentValue(accepted), '39');
    await enter(accepted, '38');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    await tester.tap(confirm);
    await tester.pumpAndSettle();

    expect(result?.actualQuantity, 1020);
    expect(result?.acceptedQuantity, 38);

    result = null;
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await enter(received, '100');
    await enter('Cua khỏe', '100');
    await tester.ensureVisible(good);
    await tester.tap(good);
    await tester.pumpAndSettle();
    await enter('Số cua tiếp nhận', '0');
    await enter('Ghi chú', 'Kiểm tra ban đầu');
    await enter(received, '99');
    for (final label in ['Cua khỏe', 'Cua yếu', 'Cua bị thương', 'Cua chết']) {
      expect(currentValue(label), '0');
    }
    expect(currentValue('Ghi chú'), isEmpty);
    expect(currentValue(accepted), isEmpty);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await enter('Cua chết', '99');
    expect(currentValue(accepted), '0');
    expect(enabled(accepted), isFalse);
    expect(find.text('Không còn cua sống để tiếp nhận.'), findsOneWidget);
    await enter('Cua chết', '98');
    expect(currentValue(accepted), isEmpty);
    await enter('Cua chết', '99');
    final bad = find.text('Không đạt');
    await tester.ensureVisible(bad);
    await tester.tap(bad);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    final notesLabel = tester
        .widget<TextField>(field('Ghi chú bắt buộc *'))
        .decoration!
        .label! as Text;
    final asterisk = (notesLabel.textSpan! as TextSpan).children!.single;
    expect(asterisk.style?.color, DashboardColors.risk);
    expect(find.text('Tiếp nhận tối đa 0 con'), findsNothing);
    expect(find.widgetWithText(TextButton, fillAccepted), findsNothing);
    await enter('Ghi chú bắt buộc *', 'Toàn bộ cua đã chết.');
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.textContaining('Toàn bộ 99 con thực nhận đều đã chết'),
        findsOneWidget);
    expect(find.textContaining('Kết quả kiểm tra sẽ được lưu'), findsOneWidget);
    expect(result, isNull);
    await tester.tap(find.widgetWithText(FilledButton, 'Xác nhận không tiếp nhận'));
    await tester.pumpAndSettle();
    expect(result?.actualQuantity, 99);
    expect(result?.acceptedQuantity, 0);
  });
}
