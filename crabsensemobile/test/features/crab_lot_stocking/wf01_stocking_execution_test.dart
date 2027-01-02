import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crabsensemobile/core/network/api_client.dart';
import 'package:crabsensemobile/features/authentication/data/datasources/auth_local_data_source.dart';
import 'package:crabsensemobile/features/authentication/data/models/user_model.dart';
import 'package:crabsensemobile/features/authentication/domain/entities/user.dart';
import 'package:crabsensemobile/features/crab_lot_stocking/data/crab_lot_stocking_repository.dart';
import 'package:crabsensemobile/features/crab_lot_stocking/domain/models/crab_lot_stocking_models.dart';
import 'package:crabsensemobile/features/crab_lot_stocking/domain/validators/crab_lot_stocking_validator.dart';
import 'package:crabsensemobile/features/crab_lot_stocking/presentation/providers/crab_lot_stocking_provider.dart';
import 'package:crabsensemobile/features/water_quality/data/datasources/scoped_history_cache.dart';
import 'package:crabsensemobile/features/water_quality/data/repositories/scoped_history_service.dart';
import 'package:dio/dio.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:crabsensemobile/shared/services/notification_service.dart';
import 'package:crabsensemobile/features/crab_lot_stocking/presentation/widgets/crab_lot_stocking_tasks_section.dart';
import 'package:crabsensemobile/features/crab_lot_stocking/presentation/screens/crab_lot_stocking_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get_it/get_it.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';

const _staff = '00000000-0000-0000-0000-000000000201';
const _other = '00000000-0000-0000-0000-000000000202';
const _manager = '00000000-0000-0000-0000-000000000203';
const _lot = '00000000-0000-0000-0000-000000000204';
const _assignment = '00000000-0000-0000-0000-000000000205';
const _report = '00000000-0000-0000-0000-000000000206';
const _area = '00000000-0000-0000-0000-000000000207';
const _date = '2026-12-06T08:00:00Z';
const _started = '2026-12-06T09:00:00Z';
Map<String, dynamic> _assignmentJson({
  bool started = false,
  String staff = _staff,
}) => {
  'id': _assignment,
  'crabLotId': _lot,
  'inspectionReportId': _report,
  'farmingAreaId': _area,
  'assignedByUserId': _manager,
  'assignedStaffUserId': staff,
  'targetQuantity': 95,
  'status': started ? 'InProgress' : 'Assigned',
  'assignedAt': _date,
  'startedAt': started ? _started : null,
  'notes': null,
  'concurrencyVersion': started ? 1 : 0,
  'createdAt': _date,
  'updatedAt': started ? _started : null,
};
Map<String, dynamic> _lotFields({bool started = false}) => {
  'crabLotId': _lot,
  'lotCode': 'WF01-06',
  'lotStatus': 'Allocating',
  'inboundStage': started ? 'STOCKING_IN_PROGRESS' : 'PENDING_STOCKING',
  'stockedAt': started ? _started : null,
  'closedAt': null,
  'lotConcurrencyVersion': started ? 3 : 2,
};
Map<String, dynamic> _operation({bool started = false}) => {
  ..._lotFields(started: started),
  'assignment': _assignmentJson(started: started),
  'capacity': {
    'farmingAreaId': _area,
    'targetQuantity': 95,
    'availableBoxCount': 1,
    'remainingCapacity': 0,
    'shortageQuantity': 94,
    'hasSufficientCapacity': false,
    'isReservation': false,
  },
  'changed': true,
};
Map<String, dynamic> _details({
  bool started = false,
  String staff = _staff,
  bool manager = false,
}) => {
  ..._lotFields(started: started),
  'assignment': _assignmentJson(started: started, staff: staff),
  'registeredQuantity': 0,
  'remainingQuantity': 95,
  'isResponsibleManager': manager,
  'isAssignedStaff': !manager,
};
UserModel _user(String id) => UserModel(
  id: id,
  email: 'fixture@example.invalid',
  name: 'Fixture Staff',
  role: UserRole.farmStaff,
  assignedFarmIds: const [_area],
  createdAt: DateTime.parse(_date),
);

String _token(String id) {
  final claims = base64Url.encode(
    utf8.encode(
      jsonEncode({
        'sub': id,
        'exp':
            DateTime.now()
                .add(const Duration(hours: 1))
                .millisecondsSinceEpoch ~/
            1000,
      }),
    ),
  );
  return 'eyJhbGciOiJub25lIn0.$claims.fixture';
}

class _Auth implements AuthLocalDataSource {
  UserModel user = _user(_staff);
  late String token = _token(_staff);
  int refreshReads = 0;
  @override
  Future<UserModel> getCachedUser() async => user;
  @override
  Future<String> getAccessToken() async => token;
  @override
  Future<String> getRefreshToken() async {
    refreshReads++;
    throw StateError('Refresh is not allowed in this fixture');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// Only session invalidation is needed; no SQLite or persistent cache is used.
class _Cache implements ScopedHistoryCache {
  @override
  Future<void> invalidate() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> _task({bool started = false, String staff = _staff}) => {
  ..._lotFields(started: started),
  'assignmentId': _assignment,
  'inspectionReportId': _report,
  'farmingAreaId': _area,
  'responsibleManagerId': _manager,
  'assignedStaffUserId': staff,
  'targetQuantity': 95,
  'registeredQuantity': 0,
  'remainingQuantity': 95,
  'assignmentStatus': started ? 'InProgress' : 'Assigned',
  'assignedAt': _date,
  'startedAt': started ? _started : null,
  'assignmentConcurrencyVersion': started ? 1 : 0,
  'updatedAt': started ? _started : null,
  'isResponsibleManager': false,
  'isAssignedStaff': true,
};

class _Adapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  bool startedStocking = false;
  bool wrongStaff = false;
  bool sharedTeam = false;
  bool badEnvelope = false;
  Completer<void>? entered;
  Completer<void>? release;
  int get posts => requests.where((r) => r.method == 'POST').length;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    Object data;
    final path = options.uri.path;
    if (options.method == 'GET' && path.endsWith('/crab-lots/stocking-tasks')) {
      data = [
        _task(started: startedStocking, staff: wrongStaff ? _other : _staff),
      ];
    } else if (options.method == 'GET' &&
        path.endsWith('/crab-lots/$_lot/stocking')) {
      data = _details(
        started: startedStocking,
        staff: wrongStaff ? _other : _staff,
      );
    } else if (options.method == 'POST' &&
        path.endsWith('/crab-lots/$_lot/stocking/start')) {
      entered?.complete();
      if (release != null) await release!.future;
      startedStocking = true;
      data = _operation(started: true);
    } else if (options.method == 'GET' && path.endsWith('/crabs')) {
      data = [];
    } else {
      throw StateError('Unexpected fixture route: $path');
    }
    if (sharedTeam) {
      if (data is List<Map<String, dynamic>> && data.isNotEmpty) {
        data.single['activeStaffUserIds'] = [_staff, _other];
      } else if (data is Map<String, dynamic>) {
        final assignment = data['assignment'] as Map<String, dynamic>;
        assignment['activeStaffUserIds'] = [_staff, _other];
      }
    }
    return ResponseBody.fromString(
      jsonEncode({'success': !badEnvelope, 'data': data}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void _pinned(RequestOptions options, String token) {
  expect(options.headers['Authorization'], 'Bearer $token');
  expect(options.followRedirects, isFalse);
  expect(options.extra['skipAuthInterceptor'], isTrue);
  expect(options.extra['skipTokenRefresh'], isTrue);
  expect(options.extra['skipSensitiveLogging'], isTrue);
}

class _Notifications extends Fake implements NotificationService {
  final messages = StreamController<RemoteMessage>.broadcast();

  @override
  Stream<RemoteMessage> get foregroundMessages => messages.stream;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Auth auth;
  late _Adapter adapter;
  late ApiClient api;
  late CrabLotStockingRepository repo;
  setUp(() {
    auth = _Auth();
    adapter = _Adapter();
    api = ApiClient(
      logger: Logger(level: Level.off),
      authLocalDataSource: auth,
    );
    api.dio.httpClientAdapter = adapter;
    repo = CrabLotStockingRepository(api);
    addTearDown(() => api.dio.close(force: true));
  });
  test('area labels distinguish assignment progress from the lot stage', () {
    expect(
      stockingStatusLabel(
        CrabLotStockingAssignmentStatus.assigned,
        remainingQuantity: 5,
      ),
      'Chờ bắt đầu',
    );
    expect(
      stockingStatusLabel(
        CrabLotStockingAssignmentStatus.inProgress,
        remainingQuantity: 2,
      ),
      'Đang thả',
    );
    expect(
      stockingStatusLabel(
        CrabLotStockingAssignmentStatus.inProgress,
        remainingQuantity: 0,
      ),
      'Chờ xác nhận khu',
    );
    expect(
      stockingStatusLabel(
        CrabLotStockingAssignmentStatus.completed,
        remainingQuantity: 0,
      ),
      'Hoàn thành khu',
    );
    expect(inboundStageLabel('STOCKING_IN_PROGRESS'), 'Đang thả cua');
    expect(inboundStageLabel('COMPLETED'), 'Đã hoàn tất');
  });

  test('CT-03 strict task detail identity and envelope', () async {
    final identity = HistoryIdentity(_staff, auth.token);
    expect(
      (await repo.fetchTasks(
        identity: identity,
        staffUserId: _staff,
      )).single.assignmentId,
      _assignment,
    );
    final detail = await repo.fetchDetails(
      identity: identity,
      staffUserId: _staff,
      lotId: _lot,
      assignmentId: _assignment,
    );
    expect(detail.inboundStage, 'PENDING_STOCKING');
    expect(CrabLotStockingValidator.canStart(detail), isTrue);
    adapter.wrongStaff = true;
    await expectLater(
      repo.fetchTasks(identity: identity, staffUserId: _staff),
      throwsFormatException,
    );
    await expectLater(
      repo.fetchDetails(
        identity: identity,
        staffUserId: _staff,
        lotId: _lot,
        assignmentId: _assignment,
      ),
      throwsFormatException,
    );
    adapter.wrongStaff = false;
    adapter.badEnvelope = true;
    await expectLater(
      repo.fetchTasks(identity: identity, staffUserId: _staff),
      throwsFormatException,
    );
    for (final request in adapter.requests) {
      _pinned(request, auth.token);
    }
    expect(adapter.posts, 0);
  });
  test('CT-04 exact Start payload versions and server timestamps', () async {
    final identity = HistoryIdentity(_staff, auth.token);
    final detail = await repo.fetchDetails(
      identity: identity,
      staffUserId: _staff,
      lotId: _lot,
      assignmentId: _assignment,
    );
    const wrong = StartCrabLotStockingRequest(
      expectedLotVersion: 1,
      expectedAssignmentVersion: 0,
    );
    await expectLater(
      repo.startStocking(
        identity: identity,
        staffUserId: _staff,
        currentDetails: detail,
        request: wrong,
      ),
      throwsStateError,
    );
    expect(adapter.posts, 0);
    const request = StartCrabLotStockingRequest(
      expectedLotVersion: 2,
      expectedAssignmentVersion: 0,
    );
    final result = await repo.startStocking(
      identity: identity,
      staffUserId: _staff,
      currentDetails: detail,
      request: request,
    );
    expect(adapter.posts, 1);
    expect(adapter.requests.last.data, {
      'expectedLotVersion': 2,
      'expectedAssignmentVersion': 0,
    });
    _pinned(adapter.requests.last, auth.token);
    expect(result.lotConcurrencyVersion, 3);
    expect(result.assignment.concurrencyVersion, 1);
    expect(result.lotStatus, 'Allocating');
    expect(result.assignment.isInProgress, isTrue);
    expect(result.stockedAt, DateTime.parse(_started));
    expect(result.assignment.startedAt, result.stockedAt);
    expect(auth.refreshReads, 0);
  });
  test(
    'CT-05 duplicate start and obsolete session response isolation',
    () async {
      final session = ScopedHistoryService(
        cache: _Cache(),
        identity: () => readHistoryIdentity(auth),
        persist: false,
        loadPage: (query, page, asOf, identity) async =>
            throw StateError('Unexpected history read'),
      );
      await session.bindUser(auth.user);
      final provider = CrabLotStockingProvider(
        repository: repo,
        auth: auth,
        session: session,
      );
      addTearDown(provider.dispose);
      await provider.loadTasks();
      final task = provider.tasks.single;
      final detail = (await provider.loadDetails(task))!;
      final generation = provider.scopeGeneration;
      expect(provider.canStart(task), isTrue);
      final entered = Completer<void>();
      final release = Completer<void>();
      adapter.entered = entered;
      adapter.release = release;
      final first = provider.startStocking(
        task,
        detail,
        expectedScopeGeneration: generation,
      );
      try {
        await entered.future.timeout(const Duration(seconds: 5));
        expect(provider.starting(task), isTrue);
        expect(
          await provider.startStocking(
            task,
            detail,
            expectedScopeGeneration: generation,
          ),
          StockingStartOutcome.rejected,
        );
        expect(adapter.posts, 1);
        auth.user = _user(_other);
        auth.token = _token(_other);
        await session.bindUser(auth.user);
        expect(provider.isScopeCurrent(generation), isFalse);
        expect(provider.tasks, isEmpty);
        expect(provider.details, isNull);
      } finally {
        if (!release.isCompleted) release.complete();
      }
      expect(
        await first.timeout(const Duration(seconds: 5)),
        StockingStartOutcome.confirmed,
      );
      expect(provider.details, isNull);
      expect(provider.tasks, isEmpty);
      expect(provider.canStart(task), isFalse);
      expect(adapter.posts, 1);
    },
  );

  for (final mode in ['push', 'polling']) {
    testWidgets('second staff sees a shared area start via $mode', (
      tester,
    ) async {
      adapter.sharedTeam = true;
      final notifications = _Notifications();
      GetIt.I.registerSingleton<NotificationService>(notifications);
      addTearDown(() async {
        await GetIt.I.unregister<NotificationService>();
        await notifications.messages.close();
      });
      await tester.binding.setSurfaceSize(const Size(900, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      FlutterSecureStorage.setMockInitialValues({});
      GetIt.I.registerSingleton<ApiClient>(api);
      GetIt.I.registerSingleton<FlutterSecureStorage>(
        const FlutterSecureStorage(),
      );
      addTearDown(() => GetIt.I.unregister<FlutterSecureStorage>());
      addTearDown(() => GetIt.I.unregister<ApiClient>());
      final authB = _Auth()
        ..user = _user(_other)
        ..token = _token(_other);
      final apiB = ApiClient(
        logger: Logger(level: Level.off),
        authLocalDataSource: authB,
      );
      apiB.dio.httpClientAdapter = adapter;
      addTearDown(() => apiB.dio.close(force: true));

      Future<CrabLotStockingProvider> open(
        _Auth account,
        CrabLotStockingRepository repository,
      ) async {
        final session = ScopedHistoryService(
          cache: _Cache(),
          identity: () => readHistoryIdentity(account),
          persist: false,
          loadPage: (query, page, asOf, identity) async =>
              throw StateError('Unexpected history read'),
        );
        await session.bindUser(account.user);
        final provider = CrabLotStockingProvider(
          repository: repository,
          auth: account,
          session: session,
        );
        addTearDown(provider.dispose);
        await provider.loadTasks();
        expect(await provider.loadDetails(provider.tasks.single), isNotNull);
        return provider;
      }

      final a = (await tester.runAsync(() => open(auth, repo)))!;
      final b = (await tester.runAsync(
        () => open(authB, CrabLotStockingRepository(apiB)),
      ))!;
      final taskB = b.tasks.single;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: CrabLotStockingDetailScreen(
              provider: b,
              task: taskB,
              expectedScopeGeneration: b.scopeGeneration,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Bắt đầu thả cua'), findsOneWidget);

      expect(
        await tester.runAsync(
          () => a.startStocking(
            a.tasks.single,
            a.details!,
            expectedScopeGeneration: a.scopeGeneration,
          ),
        ),
        StockingStartOutcome.confirmed,
      );
      expect(find.text('Bắt đầu thả cua'), findsOneWidget);
      if (mode == 'push') {
        notifications.messages.add(
          const RemoteMessage(
            data: {
              'targetType': 'crab_lot_stocking_assignment',
              'targetId': _other,
            },
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Bắt đầu thả cua'), findsOneWidget);
        notifications.messages.add(
          const RemoteMessage(
            data: {
              'targetType': 'crab_lot_stocking_assignment',
              'targetId': _assignment,
            },
          ),
        );
        await tester.pump();
      } else {
        await tester.pump(const Duration(seconds: 5));
      }
      await tester.pumpAndSettle();
      expect(b.details?.assignment.startedAt, DateTime.parse(_started));
      expect(find.text('Đang thả'), findsOneWidget);
      expect(find.text('Bắt đầu thả cua'), findsNothing);
      final register = find.ancestor(
        of: find.text('Đăng ký cua và phân bổ hộp'),
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      );
      expect(tester.widget<FilledButton>(register).onPressed, isNotNull);
      expect(adapter.posts, 1);
      _pinned(
        adapter.requests.lastWhere(
          (request) => request.uri.path.endsWith('/stocking'),
        ),
        authB.token,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
