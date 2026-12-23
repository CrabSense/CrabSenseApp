import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/screens/lot/crab_lot_inbound_detail_page.dart';

void main() {
  testWidgets('summary collapses while identity and tabs remain pinned', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    const identity = Key('identity');
    const tabs = Key('tabs');
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: CustomScrollView(controller: controller, slivers: [
        SliverToBoxAdapter(child: const SizedBox(height: 32)),
        SliverPersistentHeader(pinned: true, delegate: LotDetailStickyHeaderDelegate(
          identity: const SizedBox(key: identity),
          summary: const SizedBox.expand(),
          tabs: const SizedBox(key: tabs),
        )),
        const SliverToBoxAdapter(child: SizedBox(height: 1200)),
      ]),
    )));
    final initialTabY = tester.getTopLeft(find.byKey(tabs)).dy;
    controller.jumpTo(200);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(identity)).dy, 0);
    expect(tester.getTopLeft(find.byKey(tabs)).dy, 48);
    expect(initialTabY, greaterThan(48));
    controller.jumpTo(0);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(tabs)).dy, initialTabY);
  });
}
