import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/screens/lot/crab_lot_inbound_detail_page.dart';

void main() {
  testWidgets('summary scrolls naturally while identity and tabs remain pinned', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    const identity = Key('identity');
    const tabs = Key('tabs');
    const summary = Key('summary');
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: CustomScrollView(controller: controller, slivers: [
        const SliverToBoxAdapter(child: SizedBox(height: 32)),
        const SliverPersistentHeader(pinned: true, delegate: LotDetailFixedHeaderDelegate(
          child: SizedBox.expand(key: identity),
        )),
        const SliverToBoxAdapter(child: SizedBox(key: summary, height: 120)),
        const SliverPersistentHeader(pinned: true, delegate: LotDetailFixedHeaderDelegate(
          child: SizedBox.expand(key: tabs),
        )),
        const SliverToBoxAdapter(child: SizedBox(height: 1200)),
      ]),
    )));
    expect(tester.getTopLeft(find.byKey(tabs)).dx, 0);
    expect(tester.getTopLeft(find.byKey(tabs)).dy, 200);
    controller.jumpTo(250);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(identity)).dy, 0);
    expect(tester.getTopLeft(find.byKey(tabs)).dy, 48);
    controller.jumpTo(0);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(tabs)).dy, 200);
  });
  testWidgets('quantity reconciliation explains differences by stage', (tester) async {
    Future<void> show({required int? received, required int? accepted, required int? shortage}) =>
        tester.pumpWidget(MaterialApp(home: Scaffold(body: LotQuantityReconciliation(
          declared: 8,
          received: received,
          accepted: accepted,
          dead: received == null ? null : 1,
          placed: accepted == null ? 0 : 4,
          target: shortage == null ? null : 4,
          approvedShortfall: shortage,
        ))));

    await show(received: null, accepted: null, shortage: null);
    expect(find.text('Chưa có số thực nhận'), findsOneWidget);
    expect(find.textContaining('Thiếu khi thả đã duyệt'), findsNothing);

    await show(received: 7, accepted: 5, shortage: 1);
    expect(find.text('Thiếu khi nhận hàng: 1 con'), findsOneWidget);
    expect(find.text('Không tiếp nhận: 2 con'), findsOneWidget);
    expect(find.text('Chết khi kiểm tra: 1 con'), findsOneWidget);
    expect(find.text('Đã phân hộp 4/4 con'), findsOneWidget);
    expect(find.text('Thiếu khi thả đã duyệt: 1 con'), findsOneWidget);
    expect(find.text('Còn phải thả: 0 con'), findsOneWidget);
  });
}
