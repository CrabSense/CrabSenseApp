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
}
