import 'package:bloc_test/bloc_test.dart';
import 'package:crabsensemobile/features/authentication/presentation/bloc/auth_bloc.dart';
import 'package:crabsensemobile/features/authentication/presentation/bloc/auth_event.dart';
import 'package:crabsensemobile/features/authentication/presentation/bloc/auth_state.dart';
import 'package:crabsensemobile/features/authentication/presentation/screens/login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

class LoginRecorder extends MockBloc<AuthEvent, AuthState> implements AuthBloc {
  final events = <AuthEvent>[];
  @override
  AuthState get state => const Unauthenticated();
  @override
  void add(AuthEvent event) => events.add(event);
}

void main() {
  testWidgets(
    'Staff can read recovery steps and opt out of remembering login',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final auth = LoginRecorder();
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider<AuthBloc>.value(
            value: auth,
            child: const LoginScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Google'), findsNothing);
      await tester.tap(find.text('Quên mật khẩu?'));
      await tester.pumpAndSettle();
      expect(find.textContaining('xác minh danh tính'), findsOneWidget);
      await tester.tap(find.text('Đã hiểu'));
      await tester.pumpAndSettle();
      expect(auth.events, isEmpty);
      await tester.tap(find.byType(Checkbox));
      await tester.enterText(find.byType(TextFormField).first, 'staff');
      await tester.enterText(
        find.byType(TextFormField).last,
        'example-password',
      );
      await tester.ensureVisible(find.text('Đăng nhập').last);
      await tester.tap(find.text('Đăng nhập').last);
      await tester.pump();
      expect((auth.events.single as LoginRequested).remember, isFalse);
    },
  );
}
