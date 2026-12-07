import 'package:crabsensemobile/features/crab_lot_stocking/presentation/widgets/crab_lot_registration_dialog.dart';
import 'package:flutter/material.dart';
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
  bool wrongArea = false, badResult = false;
  Completer<void>? entered, release;
  int get posts => requests.where((r) => r.method == 'POST').length;
  Map<String, dynamic> details() => {
    ..._details(started: true),
    'registeredQuantity': registered,
    'remainingQuantity': 95 - registered,
    'lotConcurrencyVersion': 3 + operations,
    'assignment': {
      ..._assignmentJson(started: true),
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
  testWidgets('quick entry saves one manual box and moves to a different box', (
    tester,
  ) async {
    const firstBox = RegistrationBoxCandidate(
      id: '00000000-0000-0000-0000-000000000208',
      code: 'BOX-01',
      farmingAreaId: _area,
      farmingRowId: _area,
    );
    const secondBox = RegistrationBoxCandidate(
      id: '00000000-0000-0000-0000-000000000209',
      code: 'BOX-02',
      farmingAreaId: _area,
      farmingRowId: _area,
    );
    final details = CrabLotStockingDetails.fromJson(_details(started: true));
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const Scaffold()),
    );

    Future<RegistrationItem> saveOne(String code, Set<String> used) async {
      final result = showDialog<RegistrationRequest>(
        context: navigator.currentContext!,
        builder: (_) => CrabLotRegistrationDialog(
          details: details,
          loadBoxes: () async => [firstBox, secondBox],
          usedBoxIds: used,
        ),
      );
      await tester.pumpAndSettle();
      final dropdown = tester.widget<DropdownButtonFormField<String>>(
        find.byType(DropdownButtonFormField<String>),
      );
      final expectedBox = code == firstBox.code ? firstBox : secondBox;
      expect(dropdown.initialValue, expectedBox.id);
      expect(find.text('Thêm cua'), findsNothing);
      final fields = find.byType(TextFormField);
      for (var index = 0; index < 3; index++) {
        await tester.ensureVisible(fields.at(index));
        await tester.enterText(fields.at(index), ['200', '80', '60'][index]);
      }
      await tester.tap(find.text('Lưu cua'));
      await tester.pumpAndSettle();
      final request = (await result)!;
      expect(request.mode, RegistrationAllocationMode.manual);
      expect(request.items, hasLength(1));
      return request.items.single;
    }

    final first = await saveOne('BOX-01', {});
    final second = await saveOne('BOX-02', {first.boxId!});
    expect(first.boxId, firstBox.id);
    expect(second.boxId, secondBox.id);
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
}
