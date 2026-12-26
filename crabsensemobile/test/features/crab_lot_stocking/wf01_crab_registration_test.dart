import 'dart:async';
import 'package:crabsensemobile/features/crab_lot_stocking/domain/models/crab_lot_registration_models.dart';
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
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crabsensemobile/features/crab_lot_stocking/presentation/widgets/crab_lot_registration_dialog.dart';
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
  'stockedAt': started ? _started : null,
  'closedAt': null,
  'lotConcurrencyVersion': started ? 3 : 2,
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

const _row = '00000000-0000-0000-0000-000000000301';
const _box = '00000000-0000-0000-0000-000000000302';
String _guid(int n) =>
    '00000000-0000-0000-0000-${n.toString().padLeft(12, '0')}';

class _Adapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  int registered = 0, operations = 0;
  int target = 95;
  int shortfallApprovals = 0;
  bool wrongArea = false, badResult = false, areaCompleted = false;
  Completer<void>? entered, release;
  int get posts => requests.where((r) => r.method == 'POST').length;
  Map<String, dynamic> details() => {
    ..._details(started: true),
    'registeredQuantity': registered,
    'remainingQuantity': target - registered,
    'lotConcurrencyVersion': 3 + operations + shortfallApprovals,
    if (areaCompleted) 'lotStatus': 'Completed',
    'assignment': {
      ..._assignmentJson(started: true),
      'targetQuantity': target,
      'activeStaffUserIds': [_staff, _other],
      if (areaCompleted) 'status': 'Completed',
      'concurrencyVersion': 1 + operations,
    },
  };
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final p = options.uri.path;
    Object data;
    if (options.method == 'GET' && p.endsWith('/stocking-tasks')) {
      data = [
        {
          ..._task(started: true),
          'activeStaffUserIds': [_staff, _other],
          if (areaCompleted) 'assignmentStatus': 'Completed',
          if (areaCompleted) 'lotStatus': 'Completed',
          'registeredQuantity': registered,
          'remainingQuantity': 95 - registered,
          'lotConcurrencyVersion': 3 + operations,
          'assignmentConcurrencyVersion': 1 + operations,
        },
      ];
    } else if (options.method == 'GET' && p.endsWith('/stocking')) {
      data = details();
    } else if (options.method == 'GET' && p.endsWith('/boxes/available')) {
      expect(options.uri.queryParameters['farmingAreaId'], _area);
      data = {
        'emptyBoxCount': 1,
        'emptyBoxes': [
          {
            'id': _box,
            'code': 'BOX-1',
            'status': 'Empty',
            'farmingAreaId': wrongArea ? _other : _area,
            'farmingRowId': _row,
          },
        ],
      };
    } else if (options.method == 'POST' &&
        p.endsWith('/stocking/complete-area')) {
      if (areaCompleted) {
        return ResponseBody.fromString(
          '{"success":false,"message":"Khu đã hoàn thành."}',
          409,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }
      entered?.complete();
      if (release != null) await release!.future;
      areaCompleted = true;
      operations++;
      data = true;
    } else if (options.method == 'POST' &&
        p.endsWith('/crab-lots/$_lot/stocking/register')) {
      final body = options.data as Map<String, dynamic>;
      expect(body['expectedLotVersion'], 3 + operations);
      expect(body['expectedAssignmentVersion'], 1 + operations);
      final items = body['items'] as List;
      entered?.complete();
      if (release != null) await release!.future;
      final before = registered;
      registered += items.length;
      operations++;
      data = {
        'crabLotId': _lot,
        'assignmentId': _assignment,
        'farmingAreaId': _area,
        'targetQuantity': 95,
        'registeredQuantity': registered,
        'remainingQuantity': 95 - registered,
        'registeredInOperation': items.length,
        'lotStatus': badResult ? 'Completed' : 'Allocating',
        'assignmentStatus': 'InProgress',
        'stockedAt': _started,
        'lotConcurrencyVersion': 3 + operations,
        'assignmentConcurrencyVersion': 1 + operations,
        'crabs': [
          for (var i = 0; i < items.length; i++)
            {
              'crabId': _guid(1000 + before + i),
              'crabCode': 'CRAB-${(before + i + 1).toString().padLeft(4, '0')}',
              'qrCode':
                  'QR-CRAB-${(before + i + 1).toString().padLeft(4, '0')}',
              'boxId': items[i]['boxId'] ?? _guid(2000 + before + i),
              'boxCode': 'BOX-${before + i + 1}',
              'registeredAt': _started,
            },
        ],
      };
    } else {
      throw StateError('Unexpected fixture route: $p');
    }
    return ResponseBody.fromString(
      jsonEncode({'success': true, 'data': data}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

RegistrationItem item({String? box, double weight = 100}) => RegistrationItem(
  imageUrls: const ['/api/media/11111111-1111-1111-1111-111111111111/content'],
  boxId: box,
  weightGram: weight,
  carapaceWidthMm: 40,
  carapaceLengthMm: 50,
);
RegistrationRequest request(
  CrabLotStockingDetails d,
  List<RegistrationItem> items, {
  RegistrationAllocationMode mode = RegistrationAllocationMode.automatic,
}) => RegistrationRequest(
  expectedLotVersion: d.lotConcurrencyVersion,
  expectedAssignmentVersion: d.assignment.concurrencyVersion,
  mode: mode,
  items: items,
);
void main() {
  testWidgets('manual box replacement and mode changes keep the crab form', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final details = CrabLotStockingDetails.fromJson(_details(started: true));
    final liveDetails = ValueNotifier(details);
    addTearDown(liveDetails.dispose);
    const candidates = [
      RegistrationBoxCandidate(
        id: 'box-a',
        code: 'BOX-A',
        farmingAreaId: _area,
        farmingRowId: 'row-1',
      ),
      RegistrationBoxCandidate(
        id: 'box-b',
        code: 'BOX-B',
        farmingAreaId: _area,
        farmingRowId: 'row-1',
      ),
    ];
    final holds = <(List<String>?, String?)>[];
    final released = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => CrabLotRegistrationDialog(
                  details: details,
                  areaName: 'Khu 1',
                  loadBoxes: () async => candidates,
                  holdBoxes: (quantity, {boxIds, replaceHoldId}) async {
                    holds.add((boxIds, replaceHoldId));
                    return StockingBoxHold(
                      'hold-${holds.length}',
                      DateTime.now().add(const Duration(minutes: 2)),
                      boxIds == null
                          ? [candidates.first]
                          : candidates
                                .where((box) => boxIds.contains(box.id))
                                .toList(),
                    );
                  },
                  releaseBoxes: (id) async {
                    released.add(id);
                  },
                  submit: (_) async => null,
                  detailsUpdates: liveDetails,
                  currentDetails: () => liveDetails.value,
                  submitError: () => '',
                  isUncertain: () => false,
                ),
              ),
              child: const Text('Mở form'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Mở form'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '230');
    liveDetails.value = CrabLotStockingDetails.fromJson({
      ..._details(started: true),
      'registeredQuantity': 93,
      'remainingQuantity': 2,
    });
    await tester.pump();
    expect(find.text('Còn 2 cua · Tối đa 2 cua mỗi lần'), findsOneWidget);
    expect(find.text('230'), findsOneWidget);

    await tester.tap(find.text('Tự động chọn hộp'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chọn hộp thủ công').last);
    await tester.pumpAndSettle();
    expect(released, ['hold-1']);

    final selector = find.byType(DropdownButtonFormField<String>).last;
    await tester.ensureVisible(selector);
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await tester.tap(find.text('BOX-A').last);
    await tester.pumpAndSettle();
    expect(holds[1].$1, ['box-a']);
    expect(holds[1].$2, isNull);
    expect(find.textContaining('Giữ hộp còn'), findsOneWidget);

    await tester.tap(selector);
    await tester.pumpAndSettle();
    await tester.tap(find.text('BOX-B').last);
    await tester.pumpAndSettle();
    expect(holds[2].$1, ['box-b']);
    expect(holds[2].$2, 'hold-2');
    expect(find.text('230'), findsOneWidget);

    await tester.tap(find.text('Chọn hộp thủ công'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tự động chọn hộp').last);
    await tester.pumpAndSettle();
    expect(released, ['hold-1', 'hold-3']);
    expect(find.text('230'), findsOneWidget);

    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(released, ['hold-1', 'hold-3', 'hold-4']);
  });

  testWidgets('expired box hold can be replaced without clearing the form', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final details = CrabLotStockingDetails.fromJson(_details(started: true));
    final expiresAt = DateTime.now().add(const Duration(seconds: 2));
    var reserveCalls = 0;
    final released = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CrabLotRegistrationDialog(
            details: details,
            areaName: 'Khu 1',
            loadBoxes: () async => const [],
            holdBoxes: (quantity, {boxIds, replaceHoldId}) async {
              reserveCalls++;
              return StockingBoxHold(
                'hold-$reserveCalls',
                reserveCalls == 1
                    ? expiresAt
                    : DateTime.now().add(const Duration(minutes: 5)),
                [
                  RegistrationBoxCandidate(
                    id: 'box-$reserveCalls',
                    code: 'BOX-0$reserveCalls',
                    farmingAreaId: _area,
                    farmingRowId: 'row-1',
                  ),
                ],
              );
            },
            releaseBoxes: (id) async {
              released.add(id);
            },
            submit: (_) async => null,
            currentDetails: () => details,
            submitError: () => '',
            isUncertain: () => false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Giữ hộp còn 00:'), findsOneWidget);
    expect(find.text('BOX-01'), findsOneWidget);
    final weight = find.byType(TextField).first;
    await tester.ensureVisible(weight);
    await tester.enterText(weight, '230');

    await tester.runAsync(() async {
      final remaining = expiresAt.difference(DateTime.now());
      if (!remaining.isNegative) {
        await Future<void>.delayed(
          remaining + const Duration(milliseconds: 30),
        );
      }
    });
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Đã hết thời gian giữ hộp'), findsOneWidget);
    expect(find.text('BOX-01'), findsNothing);

    await tester.tap(find.text('Chọn lại hộp'));
    await tester.pumpAndSettle();
    expect(released, ['hold-1']);
    expect(find.text('BOX-02'), findsOneWidget);
    expect(find.text('230'), findsOneWidget);
    expect(find.textContaining('Giữ hộp còn '), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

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
  Future<CrabLotStockingDetails> read() => repo.fetchDetails(
    identity: HistoryIdentity(_staff, auth.token),
    staffUserId: _staff,
    lotId: _lot,
    assignmentId: _assignment,
  );
  Future<RegistrationResult> send(
    CrabLotStockingDetails d,
    RegistrationRequest r,
  ) => repo.registerCrabs(
    identity: HistoryIdentity(_staff, auth.token),
    staffUserId: _staff,
    currentDetails: d,
    request: r,
  );
  Future<CrabLotStockingProvider> provider(ScopedHistoryService session) async {
    await session.bindUser(auth.user);
    final p = CrabLotStockingProvider(
      repository: repo,
      auth: auth,
      session: session,
    );
    addTearDown(p.dispose);
    await p.loadTasks();
    await p.loadDetails(p.tasks.single);
    return p;
  }

  ScopedHistoryService session() => ScopedHistoryService(
    cache: _Cache(),
    identity: () => readHistoryIdentity(auth),
    persist: false,
    loadPage: (query, page, asOf, identity) async =>
        throw StateError('Unexpected history read'),
  );
  test(
    'CT07-01 active assignment, actor, target and measurement validation',
    () async {
      final d = await read();
      request(d, [item()]).validate(d);
      final inactive = CrabLotStockingDetails.fromJson(_details());
      expect(
        () => request(inactive, [item()]).validate(inactive),
        throwsStateError,
      );
      final manager = CrabLotStockingDetails.fromJson(
        _details(started: true, manager: true),
      );
      expect(
        () => request(manager, [item()]).validate(manager),
        throwsStateError,
      );
      expect(
        () => request(d, [item(weight: 1.001)]).validate(d),
        throwsArgumentError,
      );
      adapter.registered = 94;
      final near = await read();
      expect(
        () => request(near, [item(), item()]).validate(near),
        throwsStateError,
      );
      expect(adapter.posts, 0);
    },
  );
  test(
    'CT07-02 scoped candidates, manual single atomic payload and QR',
    () async {
      final d = await read();
      final identity = HistoryIdentity(_staff, auth.token);
      Future<List<RegistrationBoxCandidate>> boxes() =>
          repo.fetchRegistrationBoxes(
            identity: identity,
            staffUserId: _staff,
            currentDetails: d,
          );
      expect((await boxes()).single.id, _box);
      adapter.wrongArea = true;
      await expectLater(boxes(), throwsFormatException);
      adapter.wrongArea = false;
      final r = request(d, [
        item(box: _box),
      ], mode: RegistrationAllocationMode.manual);
      final result = await send(d, r);
      expect(adapter.posts, 1);
      expect(adapter.requests.last.data, r.toJson());
      expect(result.crabs.single.qrCode, 'QR-CRAB-0001');
      expect(result.crabs.single.boxId, _box);
      for (final q in adapter.requests) {
        expect(q.headers['Authorization'], 'Bearer ${auth.token}');
        expect(q.followRedirects, isFalse);
        expect(q.extra['skipTokenRefresh'], isTrue);
      }
    },
  );
  test(
    'CT07-03 batch max 80, distinct boxes and automatic allocation',
    () async {
      final d = await read();
      expect(
        () => request(d, List.generate(81, (_) => item())).validate(d),
        throwsStateError,
      );
      expect(
        () => request(d, [
          item(box: _box),
          item(box: _box),
        ], mode: RegistrationAllocationMode.manual).validate(d),
        throwsArgumentError,
      );
      expect(
        () => request(d, [item(box: _box)]).validate(d),
        throwsArgumentError,
      );
      final result = await send(
        d,
        request(d, List.generate(80, (_) => item())),
      );
      expect(adapter.posts, 1);
      expect(result.crabs.length, 80);
      expect(result.remainingQuantity, 15);
      expect(result.lotConcurrencyVersion, 4);
      expect(result.assignmentConcurrencyVersion, 2);
    },
  );
  test(
    'CT07-04 stale versions, duplicate operation and obsolete session',
    () async {
      final d = await read();
      final stale = RegistrationRequest(
        expectedLotVersion: 2,
        expectedAssignmentVersion: 1,
        mode: RegistrationAllocationMode.automatic,
        items: [item()],
      );
      await expectLater(send(d, stale), throwsStateError);
      expect(adapter.posts, 0);
      final ss = session();
      final p = await provider(ss);
      final task = p.tasks.single;
      final reviewed = p.details!;
      final gen = p.scopeGeneration;
      final r = request(reviewed, [item()]);
      adapter.entered = Completer<void>();
      adapter.release = Completer<void>();
      final first = p.register(task, reviewed, r, gen);
      try {
        await adapter.entered!.future.timeout(const Duration(seconds: 5));
        expect(await p.register(task, reviewed, r, gen), isNull);
        expect(adapter.posts, 1);
        auth.user = _user(_other);
        auth.token = _token(_other);
        await ss.bindUser(auth.user);
      } finally {
        adapter.release!.complete();
      }
      expect(await first.timeout(const Duration(seconds: 5)), isNull);
      expect(p.details, isNull);
      expect(p.tasks, isEmpty);
      expect(adapter.posts, 1);
    },
  );
  test(
    'CT07-05 authoritative refresh, target boundary and uncertain response',
    () async {
      adapter.registered = 94;
      final p = await provider(session());
      final task = p.tasks.single;
      final reviewed = p.details!;
      final gen = p.scopeGeneration;
      final result = await p.register(
        task,
        reviewed,
        request(reviewed, [item()]),
        gen,
      );
      expect(result, isNotNull);
      expect(p.details!.remainingQuantity, 0);
      expect(p.details!.lotStatus, 'Allocating');
      expect(p.details!.assignment.isInProgress, isTrue);
      expect(p.canRegister(p.tasks.single), isFalse);
      expect(adapter.posts, 1);
      // Independent provider on a fresh fixture state; malformed successful response is uncertain.
      adapter.registered = 0;
      adapter.operations = 0;
      adapter.badResult = true;
      final q = await provider(session());
      final t = q.tasks.single;
      final snap = q.details!;
      expect(
        await q.register(t, snap, request(snap, [item()]), q.scopeGeneration),
        isNull,
      );
      expect(q.registrationUncertain(t), isTrue);
      expect(q.canRegister(t), isFalse);
      expect(adapter.posts, 2);
    },
  );
  test('completion stays on details and synchronizes the teammate', () async {
    adapter.registered = 95;
    final first = await provider(session());
    final firstTask = first.tasks.single;

    final teammateAuth = _Auth()
      ..user = _user(_other)
      ..token = _token(_other);
    final teammateApi = ApiClient(
      logger: Logger(level: Level.off),
      authLocalDataSource: teammateAuth,
    );
    teammateApi.dio.httpClientAdapter = adapter;
    addTearDown(() => teammateApi.dio.close(force: true));
    final teammateSession = ScopedHistoryService(
      cache: _Cache(),
      identity: () => readHistoryIdentity(teammateAuth),
      persist: false,
      loadPage: (query, page, asOf, identity) async =>
          throw StateError('History loading is outside this test.'),
    );
    await teammateSession.bindUser(teammateAuth.user);
    final teammate = CrabLotStockingProvider(
      repository: CrabLotStockingRepository(teammateApi),
      auth: teammateAuth,
      session: teammateSession,
    );
    addTearDown(teammate.dispose);
    await teammate.loadTasks();
    final teammateTask = teammate.tasks.single;
    await teammate.loadDetails(teammateTask);
    expect(teammate.canCompleteArea(teammateTask), isTrue);

    final observed = <CrabLotStockingAssignmentStatus?>[];
    first.addListener(() {
      expect(first.loadingDetails, isFalse);
      expect(first.loadingTasks, isFalse);
      observed.add(first.details?.assignment.status);
    });
    adapter.entered = Completer<void>();
    adapter.release = Completer<void>();
    final completion = first.completeArea(firstTask);
    await adapter.entered!.future;
    expect(first.areaActionBusy(firstTask), isTrue);
    expect(first.details?.registeredQuantity, 95);
    adapter.release!.complete();
    expect(await completion, isTrue);
    expect(observed, isNot(contains(null)));
    expect(
      first.tasks.single.assignmentStatus,
      CrabLotStockingAssignmentStatus.completed,
    );

    await teammate.refreshProgress(teammateTask);
    expect(teammate.details?.assignment.isCompleted, isTrue);
    expect(
      teammate.tasks.single.assignmentStatus,
      CrabLotStockingAssignmentStatus.completed,
    );
    expect(teammate.canCompleteArea(teammateTask), isFalse);
    expect(adapter.posts, 1);
  });

  test('conflicting confirmation reconciles to the completed state', () async {
    adapter.registered = 95;
    final p = await provider(session());
    final task = p.tasks.single;
    adapter.areaCompleted = true;
    adapter.operations++;

    expect(await p.completeArea(task), isTrue);
    expect(p.details?.assignment.isCompleted, isTrue);
    expect(p.canCompleteArea(task), isFalse);
    expect(adapter.posts, 1);
  });

  test(
    'teammate progress updates the open details without a loading screen',
    () async {
      final p = await provider(session());
      final task = p.tasks.single;
      final observed = <int?>[];
      p.addListener(() {
        expect(p.loadingDetails, isFalse);
        observed.add(p.details?.remainingQuantity);
      });
      adapter.registered = 3;
      adapter.operations = 1;

      await p.refreshProgress(task);

      expect(p.details?.registeredQuantity, 3);
      expect(observed, [92]);

      adapter.registered = 0;
      adapter.operations = 0;
      await p.refreshProgress(task);
      expect(p.details?.registeredQuantity, 3);
      expect(observed, [92]);
    },
  );

  test('approved shortfall updates an open stocking task without loading', () async {
    adapter.registered = 90;
    final p = await provider(session());
    final originalTask = p.tasks.single;
    final observed = <int?>[];
    p.addListener(() {
      expect(p.loadingDetails, isFalse);
      observed.add(p.details?.remainingQuantity);
    });

    adapter.target = 92;
    adapter.shortfallApprovals = 1;
    await p.refreshProgress(originalTask);

    expect(p.tasks.single.targetQuantity, 92);
    expect(p.details?.remainingQuantity, 2);
    expect(p.canRegister(originalTask), isTrue);

    adapter.target = 90;
    adapter.shortfallApprovals = 2;
    await p.refreshProgress(originalTask);

    expect(p.tasks.single.targetQuantity, 90);
    expect(observed, [2, 0]);
    expect(p.canCompleteArea(originalTask), isTrue);
  });

  test(
    'concurrent progress refreshes versions and saves a batch that still fits',
    () async {
      adapter.registered = 90;
      final p = await provider(session());
      final task = p.tasks.single;
      final reviewed = p.details!;
      final draft = request(reviewed, [item(), item(), item()]);
      adapter.registered = 92;
      adapter.operations = 1;

      final result = await p.register(task, reviewed, draft, p.scopeGeneration);
      expect(result?.registeredQuantity, 95);
      expect(adapter.posts, 1);
      expect(p.details?.remainingQuantity, 0);
    },
  );

  test(
    'overfilled draft never posts or silently drops crabs after teammate saves',
    () async {
      adapter.registered = 90;
      final p = await provider(session());
      final task = p.tasks.single;
      final reviewed = p.details!;
      final draft = request(reviewed, [item(), item(), item(), item(), item()]);
      adapter.registered = 92;
      adapter.operations = 1;

      expect(
        await p.register(task, reviewed, draft, p.scopeGeneration),
        isNull,
      );
      expect(adapter.posts, 0);
      expect(p.details?.remainingQuantity, 3);
      expect(p.registrationError(task), contains('3 con'));
      expect(draft.items.length, 5);
    },
  );
}
