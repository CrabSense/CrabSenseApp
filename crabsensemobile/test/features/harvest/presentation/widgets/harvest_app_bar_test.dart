import 'package:crabsensemobile/features/harvest/presentation/widgets/harvest_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  for (final pushed in [false, true]) {
    testWidgets(
      'Nút quay lại hoạt động khi mở ${pushed ? 'từ trang chủ' : 'trực tiếp'}',
      (tester) async {
        const title = 'Xuất kho đông lạnh';
        final router = GoRouter(
          initialLocation: pushed ? '/dashboard' : '/work/frozen-outbound',
          routes: [
            GoRoute(
              path: '/dashboard',
              builder: (_, _) => const Scaffold(body: Text('Trang chủ')),
            ),
            GoRoute(
              path: '/work/frozen-outbound',
              builder: (context, _) =>
                  Scaffold(appBar: buildHarvestAppBar(context, title: title)),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pumpAndSettle();
        if (pushed) {
          router.push<void>('/work/frozen-outbound');
          await tester.pumpAndSettle();
        }
        expect(
          tester.widget<Text>(find.text(title)).style?.color,
          Colors.white,
        );
        await tester.tap(find.byIcon(Icons.arrow_back));
        await tester.pumpAndSettle();
        expect(find.text('Trang chủ'), findsOneWidget);
      },
    );
  }
}
