import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crabsensemobile/core/network/api_client.dart';
import 'package:crabsensemobile/features/authentication/data/datasources/auth_local_data_source.dart';
import 'package:crabsensemobile/features/authentication/data/models/user_model.dart';
import 'package:crabsensemobile/features/authentication/domain/entities/user.dart';
import 'package:crabsensemobile/features/crab_lot_inspection/data/crab_lot_inspection_repository.dart';
import 'package:crabsensemobile/features/crab_lot_inspection/domain/models/crab_lot_inspection_models.dart';
import 'package:crabsensemobile/features/crab_lot_inspection/domain/validators/crab_lot_inspection_validator.dart';
import 'package:crabsensemobile/features/crab_lot_inspection/presentation/providers/crab_lot_inspection_provider.dart';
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
const _detailPath = '/crab-lots/$_lot/inspections';
const _postPath = '$_detailPath/reports';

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

Map<String, dynamic> _task({String staff = _staff, bool submitted = false}) => {
  'inspectionAssignmentId': _assignment,
  'crabLotId': _lot,
  'lotCode': 'WF01-MOBILE',
  'crabLotStatus': 'Pending',
  'farmingAreaId': _area,
  'responsibleManagerId': _manager,
  'inspectorUserId': staff,
  'inspectionMode': 'StaffInspection',
  'assignmentStatus': 'Assigned',
  'assignedAt': _date,
  'declaredQuantity': 100,
  'declaredDeadOnArrival': 5,
  'assignmentConcurrencyVersion': submitted ? 1 : 0,
  'crabLotConcurrencyVersion': submitted ? 2 : 1,
  if (submitted) ...{
    'latestReportId': _report,
    'latestRevisionNumber': 1,
    'latestReportStatus': 'Submitted',
    'latestReportConcurrencyVersion': 0,
  },
};

Map<String, dynamic> _details({String staff = _staff, bool submitted = false}) {
  final report = <String, dynamic>{
    'id': _report,
    'inspectionAssignmentId': _assignment,
    'inspectorUserId': staff,
    'revisionNumber': 1,
    'declaredQuantity': 100,
    'declaredDeadOnArrival': 5,
    'actualQuantity': 110,
    'actualDeadOnArrival': 8,
    'actualLiveQuantity': 102,
    'result': 'Good',
    'conditionNotes': 'Fixture inspection',
    'evidenceUrls': <String>[],
    'status': 'Submitted',
    'inspectedAt': _date,
    'submittedAt': _date,
    'createdAt': _date,
    'concurrencyVersion': 0,
  };
  return {
    'crabLotId': _lot,
    'lotCode': 'WF01-MOBILE',
    'crabLotStatus': 'Pending',
    'declaredQuantity': 100,
    'declaredDeadOnArrival': 5,
    'crabLotConcurrencyVersion': submitted ? 2 : 1,
    'assignment': {
      'id': _assignment,
      'crabLotId': _lot,
      'farmingAreaId': _area,
      'responsibleManagerId': _manager,
      'inspectorUserId': staff,
      'inspectionMode': 'StaffInspection',
      'status': 'Assigned',
      'assignedAt': _date,
      'createdAt': _date,
      'concurrencyVersion': submitted ? 1 : 0,
    },
    if (submitted) 'latestReport': report,
    'reports': [if (submitted) report],
  };
}

const _valid = SubmitCrabLotInspectionReportRequest(
  actualQuantity: 110,
  actualDeadOnArrival: 8,
  result: CrabLotInspectionResult.good,
  expectedAssignmentVersion: 0,
  conditionNotes: '  Fixture inspection  ',
);

class _Adapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  final unexpected = <String>[];
  Object tasks = [_task()];
  Object details = _details();
  int postStatus = 200;
  Completer<void>? started;
  Completer<void>? release;
  int get posts => requests.where((r) => r.method == 'POST').length;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final path = options.uri.path;
    Object? data;
    var code = 200;
    if (options.method == 'GET' &&
        path.endsWith('/crab-lots/inspection-tasks')) {
      data = tasks;
    } else if (options.method == 'GET' && path.endsWith(_detailPath)) {
      data = details;
    } else if (options.method == 'POST' && path.endsWith(_postPath)) {
      started?.complete();
      if (release != null) await release!.future;
      code = postStatus;
      data = _details(submitted: true);
    } else {
      unexpected.add('${options.method} $path');
      code = 500;
    }
    return ResponseBody.fromString(
      jsonEncode({'success': code == 200, 'data': data}),
      code,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void _assertPinned(RequestOptions options, String token) {
  expect(options.headers['Authorization'], 'Bearer $token');
  expect(options.followRedirects, isFalse);
  expect(options.extra['skipAuthInterceptor'], isTrue);
  expect(options.extra['skipTokenRefresh'], isTrue);
  expect(options.extra['skipSensitiveLogging'], isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Auth auth;
  late _Adapter adapter;
  late ApiClient api;
  late CrabLotInspectionRepository repo;

  setUp(() {
    auth = _Auth();
    adapter = _Adapter();
    api = ApiClient(
      logger: Logger(level: Level.off),
      authLocalDataSource: auth,
    );
    api.dio.httpClientAdapter = adapter;
    repo = CrabLotInspectionRepository(api);
    addTearDown(() => api.dio.close(force: true));
  });

  test('CT-03 strict Staff task and detail parsing', () async {
    final tasks = await repo.fetchTasks(staffUserId: _staff);
    expect(tasks.single.inspectorUserId, _staff);
    expect(tasks.single.canSubmitInitialReport, isTrue);
    final valid = await repo.fetchDetails(
      lotId: _lot,
      staffUserId: _staff,
      assignmentId: _assignment,
    );
    expect(valid.canSubmitInitialReport, isTrue);
    expect(valid.declaredQuantity, 100);
    for (final malformed in <Object>[
      [_task(staff: _other)],
      [_task(), _task()],
      [_task()..['declaredQuantity'] = '100'],
      [_task()..['latestReportId'] = _report],
      {
        'items': [_task()],
      },
    ]) {
      adapter.tasks = malformed;
      await expectLater(
        repo.fetchTasks(staffUserId: _staff),
        throwsFormatException,
      );
    }
    for (final malformed in <Object>[
      _details(staff: _other),
      _details()..['declaredDeadOnArrival'] = 101,
      _details(submitted: true)..['reports'] = [],
    ]) {
      adapter.details = malformed;
      await expectLater(
        repo.fetchDetails(
          lotId: _lot,
          staffUserId: _staff,
          assignmentId: _assignment,
        ),
        throwsFormatException,
      );
    }
    adapter.details = _details(submitted: true);
    final submitted = await repo.fetchDetails(
      lotId: _lot,
      staffUserId: _staff,
      assignmentId: _assignment,
    );
    expect(submitted.latestReport!.isSubmitted, isTrue);
    expect(submitted.canSubmitInitialReport, isFalse);
    expect(adapter.posts, 0);
    expect(adapter.unexpected, isEmpty);
  });

  test('CT-04 validation exact payload and pinned authorization', () async {
    final snapshot = await repo.fetchDetails(
      lotId: _lot,
      staffUserId: _staff,
      assignmentId: _assignment,
    );
    final identity = HistoryIdentity(_staff, auth.token);
    Future<CrabLotInspectionDetails> send(
      SubmitCrabLotInspectionReportRequest request,
    ) => repo.submitReport(
      identity: identity,
      staffUserId: _staff,
      currentDetails: snapshot,
      request: request,
    );
    for (final quantities in [
      [0, 0],
      [5, 6],
      [5, -1],
      [5, 5],
    ]) {
      final invalid = SubmitCrabLotInspectionReportRequest(
        actualQuantity: quantities[0],
        actualDeadOnArrival: quantities[1],
        result: CrabLotInspectionResult.good,
        expectedAssignmentVersion: 0,
      );
      expect(
        CrabLotInspectionValidator.validateSubmissionRequest(invalid),
        isNotNull,
      );
      await expectLater(send(invalid), throwsArgumentError);
    }
    const bad = SubmitCrabLotInspectionReportRequest(
      actualQuantity: 5,
      actualDeadOnArrival: 5,
      result: CrabLotInspectionResult.bad,
      expectedAssignmentVersion: 0,
      rejectionReason: '  No live crabs  ',
    );
    expect(CrabLotInspectionValidator.validateSubmissionRequest(bad), isNull);
    expect(bad.toJson()['rejectionReason'], 'No live crabs');
    expect(adapter.posts, 0);
    expect(
      CrabLotInspectionValidator.validateSubmissionRequest(_valid),
      isNull,
    );
    // Prove the explicit bearer wins over the auth storage token.
    auth.token = _token(_other);
    final confirmed = await send(_valid);
    expect(confirmed.latestReport!.isSubmitted, isTrue);
    expect(confirmed.crabLotStatus, 'Pending');
    expect(confirmed.assignment!.concurrencyVersion, 1);
    expect(confirmed.latestReport!.actualLiveQuantity, 102);
    expect(adapter.posts, 1);
    final post = adapter.requests.last;
    _assertPinned(post, identity.accessToken);
    expect(post.data, {
      'actualQuantity': 110,
      'actualDeadOnArrival': 8,
      'result': 'Good',
      'expectedAssignmentVersion': 0,
      'conditionNotes': 'Fixture inspection',
      'evidenceUrls': <String>[],
    });
    // Independent transport failure scenario: no implicit retry on 401.
    adapter.postStatus = 401;
    final before = adapter.requests.length;
    await expectLater(send(_valid), throwsA(isA<DioException>()));
    expect(adapter.requests.length, before + 1);
    expect(adapter.posts, 2);
    expect(auth.refreshReads, 0);
    expect(adapter.unexpected, isEmpty);
  });

  test(
    'CT-05 duplicate submission and obsolete session response isolation',
    () async {
      final session = ScopedHistoryService(
        cache: _Cache(),
        identity: () => readHistoryIdentity(auth),
        persist: false,
        loadPage: (query, page, asOf, identity) async =>
            throw StateError('History fetch is not part of WF-01'),
      );
      await session.bindUser(auth.user);
      final provider = CrabLotInspectionProvider(
        repository: repo,
        auth: auth,
        session: session,
      );
      addTearDown(provider.dispose);
      await provider.loadTasks();
      final task = provider.tasks.single;
      expect(await provider.loadDetails(task), isNotNull);
      expect(provider.canSubmitReport(task), isTrue);
      final generation = provider.scopeGeneration;
      final token = auth.token;
      final started = Completer<void>();
      final release = Completer<void>();
      adapter.started = started;
      adapter.release = release;
      final first = provider.submitReport(
        task,
        _valid,
        expectedScopeGeneration: generation,
      );
      try {
        await started.future.timeout(const Duration(seconds: 5));
        expect(provider.submitting, isTrue);
        final duplicate = await provider.submitReport(
          task,
          _valid,
          expectedScopeGeneration: generation,
        );
        expect(
          duplicate.outcome,
          CrabLotInspectionSubmissionOutcome.alreadySubmitting,
        );
        expect(adapter.posts, 1);
        _assertPinned(adapter.requests.last, token);
        _assertPinned(adapter.requests[adapter.requests.length - 2], token);
        auth.user = _user(_other);
        auth.token = _token(_other);
        await session.bindUser(auth.user);
        expect(provider.isScopeCurrent(generation), isFalse);
        expect(provider.details, isNull);
        expect(provider.tasks, isEmpty);
      } finally {
        if (!release.isCompleted) release.complete();
      }
      final obsolete = await first.timeout(const Duration(seconds: 5));
      expect(obsolete.outcome, CrabLotInspectionSubmissionOutcome.scopeChanged);
      expect(provider.details, isNull);
      expect(provider.submitting, isFalse);
      adapter.tasks = [_task(staff: _other)];
      adapter.details = _details(staff: _other);
      await provider.loadTasks();
      expect(provider.staffUserId, _other);
      expect(provider.tasks.single.inspectorUserId, _other);
      expect(provider.canOpenTask(task), isFalse);
      final current = await provider.loadDetails(provider.tasks.single);
      expect(current!.assignment!.inspectorUserId, _other);
      expect(current.latestReport, isNull);
      expect(adapter.posts, 1);
      expect(adapter.unexpected, isEmpty);
    },
  );
}
