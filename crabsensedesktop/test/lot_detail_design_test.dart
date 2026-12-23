import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crab_farm_monitor_desktop/theme/lot_detail_design.dart';
import 'package:crab_farm_monitor_desktop/widgets/dashboard/glass_card.dart';

void main() {
  testWidgets('Lot scope applies flat surface and brand theme', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
      body: LotDetailDesign(child: GlassCard(child: Text('Nội dung'))),
    )));
    final card = tester.widget<AnimatedContainer>(find
        .descendant(
          of: find.byType(GlassCard),
          matching: find.byType(AnimatedContainer),
        )
        .first);
    final decoration = card.decoration! as BoxDecoration;
    expect(decoration.color, LotDetailTokens.surface);
    expect(decoration.border, Border.all(color: LotDetailTokens.border));
    expect(decoration.boxShadow, isEmpty);
    final context = tester.element(find.text('Nội dung'));
    expect(Theme.of(context).colorScheme.primary, LotDetailTokens.primary);
  });

  testWidgets('Other cards stay outside the lot scope', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
      body: GlassCard(child: Text('Trang khác')),
    )));
    expect(
        LotDetailDesignScope.contains(tester.element(find.text('Trang khác'))),
        isFalse);
  });
}
