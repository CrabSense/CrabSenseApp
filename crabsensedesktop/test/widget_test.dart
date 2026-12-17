import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:crab_farm_monitor_desktop/screens/login_screen.dart';

void main() {
  testWidgets('Login screen loads', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
    await tester.pump();
    expect(find.text('Ghi nhớ đăng nhập'), findsOneWidget);
    final password = find.byType(TextFormField).last;
    await tester.enterText(password, 'CrabĐẹp2026!');
    expect(tester.widget<EditableText>(find.byType(EditableText).last).controller.text,
        'CrabĐẹp2026!');
    final forgot = find.text('Quên mật khẩu?');
    await tester.ensureVisible(forgot);
    await tester.tap(forgot);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Đặt lại mật khẩu'), findsOneWidget);
    expect(find.textContaining('xác minh danh tính'), findsOneWidget);
  });
}
