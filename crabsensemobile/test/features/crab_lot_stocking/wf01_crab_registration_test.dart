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
import 'package:crabsensemobile/features/crab_lot_stocking/presentation/widgets/crab_lot_stocking_tasks_section.dart';
import 'package:crabsensemobile/features/crab_lot_stocking/presentation/screens/assigned_crab_stocking_notification_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:crabsensemobile/features/crab_lot_stocking/presentation/screens/crab_lot_stocking_detail_screen.dart';
import 'package:crabsensemobile/features/crab_lot_stocking/presentation/widgets/crab_lot_registration_dialog.dart';
import 'package:logger/logger.dart';
import 'package:image_picker/image_picker.dart';
import 'package:get_it/get_it.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:crabsensemobile/shared/services/notification_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class _Notifications extends Fake implements NotificationService {
  final messages = StreamController<RemoteMessage>.broadcast();

  @override
  Stream<RemoteMessage> get foregroundMessages => messages.stream;
}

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
  int initialTarget = 95;
  int shortfallApprovals = 0;
  bool pendingShortfall = false;
  bool candidateProcessing = false;
  String imageProvider = 'Local';
  String? imageUploadError;
  bool wrongArea = false, badResult = false, areaCompleted = false;
  Completer<void>? entered, release, releaseDetails, releaseTasks;
  int get posts => requests.where((r) => r.method == 'POST').length;
  Map<String, dynamic> details() => {
    ..._details(started: true),
    'registeredQuantity': registered,
    'hasPendingShortfall': pendingShortfall,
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
      if (releaseTasks != null) await releaseTasks!.future;
      data = [
        {
          ..._task(started: true),
          'activeStaffUserIds': [_staff, _other],
          if (areaCompleted) 'assignmentStatus': 'Completed',
          if (areaCompleted) 'lotStatus': 'Completed',
          'registeredQuantity': registered,
          'targetQuantity': initialTarget,
          'remainingQuantity': initialTarget - registered,
          'lotConcurrencyVersion': 3 + operations,
          'assignmentConcurrencyVersion': 1 + operations,
        },
      ];
    } else if (options.method == 'GET' && p.endsWith('/stocking')) {
      if (releaseDetails != null) await releaseDetails!.future;
      data = details();
    } else if (options.method == 'POST' && p.endsWith('/crabs/images')) {
      expect(options.queryParameters.containsKey('forStocking'), isFalse);
      if (imageUploadError case final message?) {
        return ResponseBody.fromString(
          jsonEncode({'message': message}),
          400,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }
      data = [
        {'url': '/api/media/$_box/content', 'provider': imageProvider},
      ];
    } else if (options.method == 'GET' && p.endsWith('/boxes/available')) {
      expect(options.uri.queryParameters['farmingAreaId'], _area);
      final box = {
        'id': _box,
        'code': 'BOX-1',
        'status': 'Empty',
        'farmingAreaId': wrongArea ? _other : _area,
        'farmingRowId': _row,
      };
      data = {
        'emptyBoxCount': candidateProcessing ? 0 : 1,
        'emptyBoxes': [if (!candidateProcessing) box],
        if (candidateProcessing) 'processingBoxes': [box],
      };
    } else if (options.method == 'POST' && p.endsWith('/stocking/shortfall')) {
      expect(options.data, {'missingQuantity': 1, 'reason': 'Cua chết'});
      pendingShortfall = true;
      data = true;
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
        'targetQuantity': target,
        'registeredQuantity': registered,
        'remainingQuantity': target - registered,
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
      if (options.method == 'GET' && p.endsWith('/crabs')) {
        data = [];
      } else {
        throw StateError('Unexpected fixture route: $p');
      }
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
  testWidgets(
    'active session locks, renews, replaces and releases shared boxes',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final details = CrabLotStockingDetails.fromJson(_details(started: true));
      final claims = <String, String>{};
      var renewals = 0;
      Completer<void>? delayedLock;
      Completer<void>? delayedStaffBRefresh;
      final candidates = [
        RegistrationBoxCandidate(
          id: 'box-1',
          code: 'BOX-01',
          farmingAreaId: _area,
          farmingRowId: 'row-1',
          rowName: 'Dãy 1',
        ),
        RegistrationBoxCandidate(
          id: 'box-2',
          code: 'BOX-02',
          farmingAreaId: _area,
          farmingRowId: 'row-1',
          rowName: 'Dãy 1',
        ),
        RegistrationBoxCandidate(
          id: 'box-3',
          code: 'BOX-03',
          farmingAreaId: _area,
          farmingRowId: 'row-2',
          rowName: 'Dãy 2',
        ),
      ];

      Widget form(String staff) => CrabLotRegistrationDialog(
        key: ValueKey(staff),
        details: details,
        areaName: 'Khu 1',
        loadBoxes: () async {
          if (staff == 'staff-b' && delayedStaffBRefresh != null) {
            await delayedStaffBRefresh!.future;
          }
          return [
            for (final box in candidates)
              RegistrationBoxCandidate(
                id: box.id,
                code: box.code,
                farmingAreaId: box.farmingAreaId,
                farmingRowId: box.farmingRowId,
                rowName: box.rowName,
                isProcessing: claims.containsKey(box.id),
              ),
          ];
        },
        lockBoxes: (ids, sessionId) async {
          if (staff == 'staff-a' && delayedLock != null) {
            await delayedLock!.future;
          }
          for (final id in ids) {
            if (claims[id] != null && claims[id] != staff) {
              throw StateError('Box unavailable');
            }
          }
          if (sessionId != null && ids.every((id) => claims[id] == staff))
            renewals++;
          claims.removeWhere((_, owner) => owner == staff);
          for (final id in ids) {
            claims[id] = staff;
          }
          return StockingBoxHold(
            staff,
            DateTime.now().add(const Duration(seconds: 75)),
            candidates.where((box) => ids.contains(box.id)).toList(),
          );
        },
        releaseBoxes: (sessionId) async =>
            claims.removeWhere((_, owner) => owner == sessionId),
        submit: (_) async => null,
        currentDetails: () => details,
        submitError: () => '',
        isUncertain: () => false,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                Expanded(child: form('staff-a')),
                Expanded(child: form('staff-b')),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Finder rowPicker(String staff) => find.descendant(
        of: find.byKey(ValueKey(staff)),
        matching: find.byKey(const ValueKey('registration-row')),
      );

      Future<void> chooseRow(String staff, String name) async {
        await tester.ensureVisible(rowPicker(staff));
        await tester.tap(rowPicker(staff));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, name));
        await tester.pumpAndSettle();
      }

      Finder boxButton(String staff, String label) => find.descendant(
        of: find.byKey(ValueKey(staff)),
        matching: find.widgetWithText(OutlinedButton, label),
      );

      Future<void> openPicker(
        String staff, [
        String label = 'Chọn hộp trống',
      ]) async {
        final button = boxButton(staff, label);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      expect(
        tester
            .widget<OutlinedButton>(boxButton('staff-a', 'Chọn hộp trống'))
            .onPressed,
        isNull,
      );
      expect(
        tester.getTopLeft(rowPicker('staff-a')).dy,
        lessThan(tester.getTopLeft(boxButton('staff-a', 'Chọn hộp trống')).dy),
      );
      await chooseRow('staff-a', 'Dãy 2');
      await openPicker('staff-a');
      expect(find.widgetWithText(ListTile, 'BOX-03'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'BOX-01'), findsNothing);
      await tester.tap(find.widgetWithText(ListTile, 'BOX-03'));
      await tester.pumpAndSettle();
      expect(claims['box-3'], 'staff-a');
      await chooseRow('staff-a', 'Dãy 1');
      expect(claims, isEmpty);
      await chooseRow('staff-b', 'Dãy 1');

      await openPicker('staff-a');
      expect(find.widgetWithText(ListTile, 'BOX-03'), findsNothing);
      delayedLock = Completer<void>();
      await tester.tap(find.widgetWithText(ListTile, 'BOX-01'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final spinner = find.byType(CircularProgressIndicator);
      expect(spinner, findsOneWidget);
      expect(
        find.ancestor(
          of: spinner,
          matching: find.widgetWithText(OutlinedButton, 'BOX-01'),
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.descendant(
                of: find.byKey(const ValueKey('staff-a')),
                matching: find.widgetWithText(
                  OutlinedButton,
                  'Thêm cua vào đợt đăng ký',
                ),
              ),
            )
            .onPressed,
        isNotNull,
      );
      expect(claims, isEmpty);
      delayedLock!.complete();
      delayedLock = null;
      await tester.pumpAndSettle();
      expect(find.widgetWithText(OutlinedButton, 'BOX-01'), findsOneWidget);

      delayedStaffBRefresh = Completer<void>();
      await openPicker('staff-b');
      final firstBox = find.widgetWithText(ListTile, 'BOX-01');
      expect(firstBox, findsOneWidget);
      expect(find.text('Đang tải hộp trống…'), findsNothing);
      expect(tester.widget<ListTile>(firstBox).enabled, isTrue);
      await tester.tap(firstBox);
      await tester.pumpAndSettle();
      expect(claims['box-1'], 'staff-a');
      expect(find.textContaining('Không thể chọn hộp này'), findsOneWidget);
      delayedStaffBRefresh!.complete();
      delayedStaffBRefresh = null;
      await tester.pumpAndSettle();
      await openPicker('staff-b');
      expect(tester.widget<ListTile>(firstBox).enabled, isFalse);
      expect(find.text('Đang xử lý'), findsOneWidget);
      await tester.tap(find.text('Quay lại'));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(seconds: 20));
      await tester.pumpAndSettle();
      expect(renewals, 1);
      expect(claims['box-1'], 'staff-a');
      expect(find.textContaining('Giữ hộp còn'), findsNothing);

      await openPicker('staff-a', 'BOX-01');
      await tester.tap(find.widgetWithText(ListTile, 'BOX-02'));
      await tester.pumpAndSettle();
      expect(claims.containsKey('box-1'), isFalse);
      expect(claims['box-2'], 'staff-a');

      await openPicker('staff-b');
      expect(tester.widget<ListTile>(firstBox).enabled, isTrue);
      expect(
        tester
            .widget<ListTile>(find.widgetWithText(ListTile, 'BOX-02'))
            .enabled,
        isFalse,
      );
      await tester.tap(firstBox);
      await tester.pumpAndSettle();
      expect(claims['box-1'], 'staff-b');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(claims, isEmpty);
    },
  );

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
      adapter.candidateProcessing = true;
      expect((await boxes()).single.isProcessing, isTrue);
      adapter.candidateProcessing = false;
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

  test('registration accepts inbound storage photo URLs', () async {
    final identity = HistoryIdentity(_staff, auth.token);
    final image = XFile.fromData(
      Uint8List.fromList([0xff, 0xd8, 0xff]),
      name: 'crab.jpg',
    );
    expect(await repo.uploadRegistrationPhotos(identity, [image]), [
      '/api/media/$_box/content',
    ]);
    adapter.imageUploadError = 'Upload Drive webhook thất bại: Unauthorized';
    await expectLater(
      repo.uploadRegistrationPhotos(identity, [image]),
      throwsA(
        isA<RegistrationPhotoUploadException>().having(
          (error) => error.message,
          'message',
          contains('Google Drive từ chối xác thực'),
        ),
      ),
    );
    adapter.imageUploadError = null;
  });

  test(
    'registration rechecks whether another employee used the selected box',
    () async {
      final p = await provider(session());
      final task = p.tasks.single;
      final details = p.details!;
      final draft = request(details, [
        item(box: _box),
      ], mode: RegistrationAllocationMode.manual);
      adapter.candidateProcessing = true;

      expect(await p.register(task, details, draft, p.scopeGeneration), isNull);
      expect(adapter.posts, 0);
      expect(p.registrationError(task), contains('chọn hộp khác'));
      expect(draft.items.single.boxId, _box);
    },
  );

  testWidgets('stocking tasks show a message while the list loads', (
    tester,
  ) async {
    final history = session();
    await tester.runAsync(() => history.bindUser(auth.user));
    final p = CrabLotStockingProvider(
      repository: repo,
      auth: auth,
      session: history,
    );
    addTearDown(p.dispose);
    adapter.releaseTasks = Completer<void>();
    final loadingTasks = p.loadTasks();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CrabLotStockingTasksSection(
            provider: p,
            selectedDate: null,
            onOpenTask: (_) async {},
          ),
        ),
      ),
    );
    final message = find.text('Đang tải dữ liệu nhiệm vụ…');
    expect(message, findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    adapter.releaseTasks!.complete();
    await tester.pumpAndSettle();
    await loadingTasks;
    expect(message, findsNothing);
    expect(find.text(p.tasks.single.lotCode), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('stocking notification keeps the detail screen while loading', (
    tester,
  ) async {
    GetIt.I.registerSingleton<ApiClient>(api);
    addTearDown(() => GetIt.I.unregister<ApiClient>());
    FlutterSecureStorage.setMockInitialValues({});
    GetIt.I.registerSingleton<FlutterSecureStorage>(
      const FlutterSecureStorage(),
    );
    addTearDown(() => GetIt.I.unregister<FlutterSecureStorage>());
    final history = session();
    await tester.runAsync(() => history.bindUser(auth.user));
    adapter.releaseDetails = Completer<void>();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: AssignedCrabStockingNotificationScreen(
            assignmentId: _assignment,
            createProvider: () => CrabLotStockingProvider(
              repository: repo,
              auth: auth,
              session: history,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final detail = find.byType(CrabLotStockingDetailScreen);
    final state = tester.state(detail);
    expect(find.text('Chi tiết thả cua'), findsOneWidget);
    expect(find.text('Chi tiết nhiệm vụ thả cua'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    final appBar = tester.widget<AppBar>(find.byType(AppBar));
    expect(appBar.iconTheme?.color, Colors.white);
    expect((appBar.title as Text).style?.color, Colors.white);
    final loadingMessage = find.text('Đang tải dữ liệu nhiệm vụ…');
    expect(loadingMessage, findsOneWidget);

    adapter.releaseDetails!.complete();
    await tester.pumpAndSettle();

    expect(tester.state(detail), same(state));
    expect(loadingMessage, findsNothing);
    expect(find.text('Chi tiết thả cua'), findsOneWidget);
    expect(find.text('Đăng ký cua và phân bổ hộp'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('approval refreshes 4/5 to 4/4 and enables area completion', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(900, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    GetIt.I.registerSingleton<ApiClient>(api);
    FlutterSecureStorage.setMockInitialValues({});
    GetIt.I.registerSingleton<FlutterSecureStorage>(
      const FlutterSecureStorage(),
    );
    addTearDown(() => GetIt.I.unregister<FlutterSecureStorage>());
    addTearDown(() => GetIt.I.unregister<ApiClient>());
    final notifications = _Notifications();
    GetIt.I.registerSingleton<NotificationService>(notifications);
    addTearDown(() async {
      await GetIt.I.unregister<NotificationService>();
      await notifications.messages.close();
    });
    adapter.initialTarget = 5;
    adapter.target = 5;
    adapter.registered = 4;
    final p = (await tester.runAsync(() => provider(session())))!;
    final task = p.tasks.single;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: CrabLotStockingDetailScreen(
            provider: p,
            task: task,
            expectedScopeGeneration: p.scopeGeneration,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('4/5'),
      findsOneWidget,
      reason: tester
          .widgetList<Text>(find.byType(Text))
          .map((text) => text.data)
          .join(' | '),
    );
    final completeLabel = find.text('Xác nhận hoàn thành khu');
    final complete = find.ancestor(
      of: completeLabel,
      matching: find.byWidgetPredicate((widget) => widget is FilledButton),
    );
    expect(complete, findsNothing);
    await tester.tap(find.text('Báo thiếu khi thả'));
    await tester.pumpAndSettle();
    for (final invalidQuantity in ['0', '-1', '1.5', '2', '0x1']) {
      await tester.enterText(find.byType(TextField).first, invalidQuantity);
      await tester.pumpAndSettle();
      expect(
        find.text('Số cua thiếu phải là số nguyên từ 1 đến 1 con.'),
        findsOneWidget,
      );
    }
    await tester.enterText(find.byType(TextField).first, '1');
    await tester.enterText(find.byType(TextField).last, 'Cua chết');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gửi báo thiếu'));
    await tester.pumpAndSettle();

    expect(find.text('Chờ quản lý duyệt'), findsOneWidget);
    expect(find.text('Báo thiếu khi thả'), findsNothing);
    expect(find.text('4/5'), findsOneWidget);
    expect(await p.reportShortfall(task, 1, 'Cua chết'), isFalse);
    expect(adapter.posts, 1);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(p.details?.hasPendingShortfall, isTrue);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    adapter.pendingShortfall = false;
    adapter.target = 4;
    adapter.shortfallApprovals = 1;
    notifications.messages.add(
      const RemoteMessage(
        data: {
          'targetType': 'crab_lot_stocking_assignment',
          'targetId': _assignment,
        },
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('4/4'), findsOneWidget);
    expect(adapter.requests.last.queryParameters['areaId'], _area);
    expect(find.text('Chờ quản lý duyệt'), findsNothing);
    final completeButton = tester.widget<FilledButton>(complete);
    expect(completeButton.onPressed, isNotNull);
    expect(completeButton.style?.foregroundColor?.resolve({}), Colors.white);
    expect(find.text('Đăng ký cua và phân bổ hộp'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
    'approved shortfall updates an open stocking task without loading',
    () async {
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
    },
  );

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

  for (final approveShortfall in [false, true]) {
    testWidgets(
      approveShortfall
          ? 'teammate draft survives one registration and shortfall approval'
          : 'teammate draft updates immediately after two registrations',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(900, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        FlutterSecureStorage.setMockInitialValues({});
        GetIt.I.registerSingleton<ApiClient>(api);
        GetIt.I.registerSingleton<FlutterSecureStorage>(
          const FlutterSecureStorage(),
        );
        final notifications = _Notifications();
        GetIt.I.registerSingleton<NotificationService>(notifications);
        addTearDown(() async {
          await GetIt.I.unregister<ApiClient>();
          await GetIt.I.unregister<FlutterSecureStorage>();
          await GetIt.I.unregister<NotificationService>();
          await notifications.messages.close();
        });

        adapter.initialTarget = adapter.target = 5;
        final a = (await tester.runAsync(() => provider(session())))!;
        final authB = _Auth()
          ..user = _user(_other)
          ..token = _token(_other);
        final apiB = ApiClient(
          logger: Logger(level: Level.off),
          authLocalDataSource: authB,
        );
        apiB.dio.httpClientAdapter = adapter;
        addTearDown(() => apiB.dio.close(force: true));
        final sessionB = ScopedHistoryService(
          cache: _Cache(),
          identity: () => readHistoryIdentity(authB),
          persist: false,
          loadPage: (query, page, asOf, identity) async =>
              throw StateError('Unexpected history read'),
        );
        final b = CrabLotStockingProvider(
          repository: CrabLotStockingRepository(apiB),
          auth: authB,
          session: sessionB,
        );
        addTearDown(b.dispose);
        await tester.runAsync(() async {
          await sessionB.bindUser(authB.user);
          await b.loadTasks();
          await b.loadDetails(b.tasks.single);
        });

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: CrabLotStockingDetailScreen(
                provider: b,
                task: b.tasks.single,
                expectedScopeGeneration: b.scopeGeneration,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Đăng ký cua và phân bổ hộp'));
        await tester.pumpAndSettle();
        final form = find.byType(CrabLotRegistrationDialog);
        final weight = find
            .descendant(of: form, matching: find.byType(TextField))
            .first;
        await tester.enterText(weight, '210');
        await tester.pump();
        expect(find.textContaining('Còn 5 cua'), findsOneWidget);

        final count = approveShortfall ? 1 : 2;
        final aTask = a.tasks.single;
        final reviewed = a.details!;
        final result = await tester.runAsync(
          () => a.register(
            aTask,
            reviewed,
            request(reviewed, List.generate(count, (_) => item())),
            a.scopeGeneration,
          ),
        );
        expect(result?.remainingQuantity, 5 - count);
        expect(find.textContaining('Còn 5 cua'), findsOneWidget);

        Future<void> notify({required bool syncOnly}) async {
          notifications.messages.add(
            RemoteMessage(
              data: {
                'targetType': 'crab_lot_stocking_assignment',
                'targetId': _assignment,
                if (syncOnly) 'syncOnly': 'true',
              },
            ),
          );
          await tester.pump();
          await tester.pumpAndSettle();
          expect(form, findsOneWidget);
          expect(tester.widget<TextField>(weight).controller!.text, '210');
          expect(
            adapter.requests.last.headers['Authorization'],
            'Bearer ${authB.token}',
          );
        }

        await notify(syncOnly: true);
        expect(find.textContaining('Còn ${5 - count} cua'), findsOneWidget);
        if (approveShortfall) {
          expect(
            await tester.runAsync(
              () => a.reportShortfall(aTask, 1, 'Cua chết'),
            ),
            isTrue,
          );
          adapter.pendingShortfall = false;
          adapter.target = 4;
          adapter.shortfallApprovals++;
          await notify(syncOnly: false);
          expect(find.textContaining('Còn 3 cua'), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  for (final quotaUpdateFirst in [true, false]) {
    testWidgets(
      'quota completion hides the box error (update first: $quotaUpdateFirst)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(900, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final adapter = _Adapter()
          ..initialTarget = 4
          ..target = 4
          ..registered = 1;
        final progress = ValueNotifier(
          CrabLotStockingDetails.fromJson(adapter.details()),
        );
        addTearDown(progress.dispose);
        final pendingHold = Completer<StockingBoxHold>();
        final candidate = RegistrationBoxCandidate(
          id: _box,
          code: 'BOX-01',
          farmingAreaId: _area,
          farmingRowId: _row,
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CrabLotRegistrationDialog(
                details: progress.value,
                areaName: 'Khu 1',
                loadBoxes: () async => [candidate],
                lockBoxes: (_, _) => pendingHold.future,
                releaseBoxes: (_) async {},
                submit: (_) async => null,
                currentDetails: () => progress.value,
                detailsUpdates: progress,
                submitError: () => '',
                isUncertain: () => false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final weight = find.byType(TextField).first;
        await tester.enterText(weight, '210');
        await tester.tap(find.widgetWithText(OutlinedButton, 'Chọn hộp trống'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, 'BOX-01'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(find.textContaining('Còn 3 cua'), findsOneWidget);

        void approve() {
          adapter.target = 1;
          adapter.shortfallApprovals++;
          progress.value = CrabLotStockingDetails.fromJson(adapter.details());
        }

        if (quotaUpdateFirst) {
          approve();
          await tester.pump();
          expect(find.byType(CircularProgressIndicator), findsNothing);
        }
        pendingHold.completeError(StateError('Updated quota rejects lock'));
        await tester.pumpAndSettle();
        if (!quotaUpdateFirst) {
          expect(find.textContaining('Không thể chọn hộp này'), findsOneWidget);
          approve();
          await tester.pumpAndSettle();
        }
        expect(
          find.text('Khu đã đủ chỉ tiêu. Bạn có thể đóng form.'),
          findsOneWidget,
        );
        expect(find.textContaining('Không thể chọn hộp này'), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(
          tester
              .widget<OutlinedButton>(
                find.widgetWithText(OutlinedButton, 'Chọn hộp trống'),
              )
              .onPressed,
          isNull,
        );
        expect(tester.widget<TextField>(weight).controller!.text, '210');
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
