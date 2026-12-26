import 'package:crabsensemobile/app/router.dart';
import 'package:crabsensemobile/core/di/injection.dart';
import 'package:crabsensemobile/core/errors/failures.dart';
import 'package:crabsensemobile/core/network/api_client.dart';
import 'package:crabsensemobile/features/authentication/domain/entities/user.dart';
import 'package:crabsensemobile/features/authentication/presentation/bloc/auth_bloc.dart';
import 'package:crabsensemobile/features/authentication/presentation/bloc/auth_state.dart';
import 'package:crabsensemobile/features/harvest/presentation/widgets/harvest_assignments_screen.dart';
import 'package:crabsensemobile/features/notifications/data/models/notification_history_item_model.dart';
import 'package:crabsensemobile/features/notifications/domain/entities/notification_history_item.dart';
import 'package:crabsensemobile/features/notifications/domain/repositories/notification_history_repository.dart';
import 'package:crabsensemobile/features/notifications/domain/usecases/clear_notification_history_usecase.dart';
import 'package:crabsensemobile/features/notifications/domain/usecases/get_notification_history_usecase.dart';
import 'package:crabsensemobile/features/notifications/presentation/screens/notification_history_screen.dart';
import 'package:crabsensemobile/shared/services/workflow_notification_route.dart';
import 'package:dartz/dartz.dart' show Either, Right;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const title = 'Nhiệm vụ thu hoạch đã hết hạn';
const payload = {
  'id': 'notice-1',
  'title': title,
  'typeCode': 'assignment_assigned',
  'body': 'Nhiệm vụ thu hoạch TH-99 đã hết hạn.',
  'targetType': 'harvest_assignment',
  'targetId': 'expired-99',
  'targetAreaId': 'area-a',
};

class _Staff extends Fake implements AuthBloc {
  @override
  final AuthState state = Authenticated(
    User(
      id: 'staff',
      name: 'Staff',
      email: '',
      assignedFarmIds: const ['area-a'],
      role: UserRole.farmStaff,
      createdAt: DateTime.utc(2026),
    ),
  );
  @override
  Stream<AuthState> get stream => const Stream.empty();
}

class _Inbox extends Fake implements NotificationHistoryRepository {
  String? readId;
  @override
  Future<Either<Failure, List<NotificationHistoryItem>>> getHistory({
    required int page,
    required int pageSize,
  }) async => Right([NotificationHistoryItemModel.fromApi(payload)]);
  @override
  Future<Either<Failure, void>> markRead(String id) async {
    readId = id;
    return const Right(null);
  }
}

class _Api extends Fake implements ApiClient {
  final paths = <String>[];
  @override
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    paths.add(path);
    return Response<T>(
      requestOptions: RequestOptions(path: path),
      statusCode: 200,
      data:
          {
                'success': true,
                'data': {
                  'id': 'expired-99',
                  'farmingAreaId': 'area-a',
                  'farmingAreaName': 'Khu A',
                  'assignmentCode': 'TH-99',
                  'displayName': 'Thu hoạch cua – 26/12/2026 14:32',
                  'assignedToUserId': 'staff',
                  'status': 'Expired',
                  'lines': [
                    {
                      'status': 'Expired',
                      'crabCode': 'CRAB-99',
                      'boxCode': 'A01',
                    },
                  ],
                  'vouchers': [],
                },
              }
              as T,
    );
  }
}

void main() {
  testWidgets('Staff nhấn thông báo hết hạn và xem đúng chi tiết chỉ đọc', (
    tester,
  ) async {
    final auth = _Staff();
    final inbox = _Inbox();
    final api = _Api();
    sl.registerSingleton<ApiClient>(api);
    sl.registerSingleton<NotificationHistoryRepository>(inbox);
    sl.registerSingleton(GetNotificationHistoryUseCase(inbox));
    sl.registerSingleton(ClearNotificationHistoryUseCase(inbox));
    addTearDown(() => sl.reset());

    // Dùng route thật để kiểm tra cả bước truyền ID từ thông báo sang màn hình.
    final appRouter = createRouter(auth);
    addTearDown(appRouter.dispose);
    final location = workflowNotificationLocation(payload)!;
    final match = appRouter.configuration.findMatch(location);
    expect(match.isError, isFalse);
    expect(match.last.route.path, '/work/harvest-assignment');
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, __) => const NotificationHistoryScreen(),
        ),
        match.last.route,
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: BlocProvider<AuthBloc>.value(
          value: auth,
          child: MaterialApp.router(routerConfig: router),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
    // ID thông báo dùng để đánh dấu đã đọc, ID nhiệm vụ dùng để lấy chi tiết.
    expect(inbox.readId, 'notice-1');
    expect(
      GoRouterState.of(
        tester.element(find.byType(HarvestAssignmentsScreen)),
      ).uri.queryParameters['areaId'],
      'area-a',
    );
    expect(find.byType(HarvestAssignmentsScreen), findsOneWidget);
    expect(api.paths, ['/harvest-assignments/expired-99']);
    expect(find.textContaining('Hết hạn'), findsWidgets);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is SelectableText && widget.data == 'Mã nhiệm vụ: TH-99',
      ),
      findsNothing,
    );
    expect(find.text('Thu hoạch cua – 26/12/2026 14:32'), findsOneWidget);
    expect(find.text('Nhận nhiệm vụ'), findsNothing);
    expect(find.text('Hoàn tất nhiệm vụ'), findsNothing);
    expect(find.text('Xử lý'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
