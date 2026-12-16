import 'package:crabsensemobile/app/router.dart';
import 'package:crabsensemobile/features/authentication/presentation/bloc/auth_bloc.dart';
import 'package:crabsensemobile/features/authentication/presentation/bloc/auth_state.dart';
import 'package:crabsensemobile/features/notifications/domain/entities/notification_history_item.dart';
import 'package:crabsensemobile/features/notifications/presentation/widgets/notification_history_item_widget.dart';
import 'package:crabsensemobile/shared/services/workflow_notification_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _AuthStub extends Fake implements AuthBloc {
  @override
  AuthState get state => const AuthInitial();

  @override
  Stream<AuthState> get stream => const Stream.empty();
}

void main() {
  testWidgets('Stocking notification matches the application router', (tester) async {
    final router = createRouter(_AuthStub());
    addTearDown(router.dispose);
    final location = workflowNotificationLocation({
      'typeCode': 'assignment_assigned',
      'body': 'Bạn được phân công thả cua cho lô LOT-20261216-003.',
    });
    expect(location, isNotNull);
    final match = router.configuration.findMatch(location!);
    expect(match.isError, isFalse);
    expect(match.last.route.path, '/work/crab-lot-stocking');
  });

  testWidgets('Legacy stocking notification has the stocking title', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: NotificationHistoryItemWidget(
        item: NotificationHistoryItem(
          id: '1',
          title: 'Assignment mới',
          message: 'Bạn được phân công thả cua cho lô LOT-20261216-003.',
          category: 'in_app',
          typeCode: 'assignment_assigned',
          receivedAt: DateTime.now(),
        ),
      )),
    ));
    expect(find.text('Phân công thả cua vào hộp'), findsOneWidget);
    expect(find.text('Yêu cầu kiểm tra lô cua'), findsNothing);
  });
}
