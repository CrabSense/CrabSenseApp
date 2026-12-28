import 'dart:async';
import 'dart:convert';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../lib/models/auth_models.dart';
import '../lib/models/crab_lot_inspection_models.dart';
import '../lib/models/crab_lot_status.dart';
import '../lib/models/production_models.dart';
import '../lib/services/cloud_api_client.dart';
import '../lib/services/crab_lot_inbound_service.dart';
import '../lib/utils/crab_lot_inspection_validator.dart';

const _lotId = 'lot-1';
const _reportId = 'report-1';
const _assignmentId = 'assignment-1';
const _managerId = 'manager';
const _token = 'test-token';
const _timestamp = '2026-12-06T08:00:00Z';
const _evidence = 'https://example.invalid/lot-1/image.png';

const _a = FarmSummary(
  id: 'area-a',
  code: 'A',
  name: 'Area A',
);

const _b = FarmSummary(
  id: 'area-b',
  code: 'B',
  name: 'Area B',
);

const _manager = AuthUser(
  id: _managerId,
  email: '',
  displayName: 'Test Manager',
  role: UserRoles.farmManager,
);

const _session = AuthSession(
  token: _token,
  user: _manager,
  farms: [_a, _b],
  selectedFarm: _a,
  isOrgAdmin: false,
);

CreateDirectCrabLotInspectionRequest _request({
  int quantity = 110,
  int doa = 8,
  CrabLotInspectionResult result = CrabLotInspectionResult.good,
  String? notes,
  String? reason,
  List<String> evidence = const [],
}) =>
    CreateDirectCrabLotInspectionRequest(
      actualQuantity: quantity,
      actualDeadOnArrival: doa,
      result: result,
      conditionNotes: notes,
      rejectionReason: reason,
      evidenceUrls: evidence,
    );

Map<String, dynamic> _lotJson({
  String status = 'Pending',
  List<String> areas = const ['area-a'],
  bool partial = false,
  Map<String, dynamic> overrides = const {},
}) =>
    {
      'id': _lotId,
      'lotCode': 'LOT-001',
      'name': 'WF-01 inspection test lot',
      'quantity': 100,
      'deadOnArrival': 5,
      'placedCount': 0,
      'importDate': _timestamp,
      'status': status,
      'workflowStatus': status,
      'registeredQuantity': 0,
      'registrationTargetQuantity': 95,
      'remainingQuantity': 95,
      'farmingAreaIds': areas,
      'isPartialScope': partial,
      ...overrides,
    };

Map<String, dynamic> _assignment({
  String status = 'Completed',
  String mode = 'SelfInspection',
}) =>
    {
      'id': _assignmentId,
      'crabLotId': _lotId,
      'responsibleManagerId': _managerId,
      'inspectorUserId': _managerId,
      'inspectionMode': mode,
      'status': status,
      'assignedAt': _timestamp,
      'concurrencyVersion': 1,
      'createdAt': _timestamp,
    };

Map<String, dynamic> _report({
  String result = 'Good',
  List<String> evidence = const [],
}) =>
    {
      'id': _reportId,
      'inspectionAssignmentId': _assignmentId,
      'inspectorUserId': _managerId,
      'revisionNumber': 1,
      'declaredQuantity': 100,
      'declaredDeadOnArrival': 5,
      'actualQuantity': 110,
      'actualDeadOnArrival': 8,
      'actualLiveQuantity': 102,
      'result': result,
      'evidenceUrls': evidence,
      'status': 'Accepted',
      'inspectedAt': _timestamp,
      'submittedAt': _timestamp,
      'reviewedByUserId': _managerId,
      'reviewedAt': _timestamp,
      'concurrencyVersion': 1,
      'createdAt': _timestamp,
    };

Map<String, dynamic> _postResponse({
  String result = 'Good',
  List<String> evidence = const [],
  Map<String, dynamic> overrides = const {},
}) =>
    {
      'id': _reportId,
      'crabLotId': _lotId,
      'inspectionAssignmentId': _assignmentId,
      'inspectionMode': 'SelfInspection',
      'assignmentStatus': 'Completed',
      'reportStatus': 'Accepted',
      'inspectorUserId': _managerId,
      'responsibleManagerId': _managerId,
      'revisionNumber': 1,
      'declaredQuantity': 100,
      'declaredDeadOnArrival': 5,
      'actualQuantity': 110,
      'actualDeadOnArrival': 8,
      'actualLiveQuantity': 102,
      'result': result,
      'evidenceUrls': evidence,
      'inspectedAt': _timestamp,
      'submittedAt': _timestamp,
      'reviewedByUserId': _managerId,
      'reviewedAt': _timestamp,
      'crabLotStatus': result == 'Good' ? 'PendingStocking' : 'Cancelled',
      ...overrides,
    };

Map<String, dynamic> _details({
  bool accepted = false,
  bool assigned = false,
  String result = 'Good',
}) {
  final report = _report(result: result);

  return {
    'crabLotId': _lotId,
    'lotCode': 'LOT-001',
    'crabLotStatus':
        accepted ? (result == 'Good' ? 'PendingStocking' : 'Cancelled') : 'Pending',
    'declaredQuantity': 100,
    'declaredDeadOnArrival': 5,
    'crabLotConcurrencyVersion': accepted ? 2 : 1,
    if (accepted)
      'assignment': _assignment()
    else if (assigned)
      'assignment': _assignment(
        status: 'Assigned',
        mode: 'StaffInspection',
      ),
    if (accepted) 'latestReport': report,
    'reports': accepted ? [report] : [],
  };
}

http.Response _json(
  Object body, {
  int status = 200,
}) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

http.Response _ok(Object data) => _json({'success': true, 'data': data});

http.Response _failure() => _json(
      {
        'success': false,
        'message': 'Mock refresh failure',
      },
      status: 500,
    );

CloudApiClient _api(
  Future<http.Response> Function(http.Request) handler,
) =>
    CloudApiClient(
      client: MockClient((request) async {
        expect(request.url.host, '127.0.0.1');
        expect(request.url.port, 1);
        return handler(request);
      }),
    );

CrabLotInboundService _service(
  Future<http.Response> Function(http.Request) handler, {
  AuthSession session = _session,
}) {
  final service = CrabLotInboundService(
    session: session,
    api: _api(handler),
  );

  addTearDown(service.dispose);

  return service;
}

void main() {
  setUp(() {
    dotenv.testLoad(
      fileInput: 'CLOUD_API_URL=http://127.0.0.1:1',
    );
  });

  test('CT-04-01 strict actual inspection validation', () {
    expect(
      CrabLotInspectionValidator.validateActualQuantity('110'),
      isNull,
    );

    expect(
      CrabLotInspectionValidator.validateActualQuantity(
        '2147483647',
      ),
      isNull,
    );

    for (final raw in [
      '',
      '0',
      '-1',
      '1.5',
      '1e2',
      '2147483648',
      'NaN',
    ]) {
      expect(
        CrabLotInspectionValidator.validateActualQuantity(raw),
        isNotNull,
        reason: raw,
      );
    }

    expect(
      CrabLotInspectionValidator.validateActualDeadOnArrival(
        '0',
        actualQuantity: 110,
      ),
      isNull,
    );

    for (final raw in ['', '-1', '111', '1.5']) {
      expect(
        CrabLotInspectionValidator.validateActualDeadOnArrival(
          raw,
          actualQuantity: 110,
        ),
        isNotNull,
        reason: raw,
      );
    }

    expect(
      CrabLotInspectionValidator.validateRequest(_request()),
      isNull,
    );

    expect(
      CrabLotInspectionValidator.validateRequest(
        _request(quantity: 10, doa: 10),
      ),
      isNotNull,
    );

    expect(
      CrabLotInspectionValidator.validateRequest(
        _request(
          quantity: 10,
          doa: 10,
          result: CrabLotInspectionResult.bad,
        ),
      ),
      isNull,
    );

    expect(
      CrabLotInspectionValidator.validateRequest(
        _request(reason: 'Not allowed for Good'),
      ),
      isNotNull,
    );

    expect(
      CrabLotInspectionValidator.validateRequest(
        _request(notes: List.filled(2000, 'a').join()),
      ),
      isNull,
    );

    expect(
      CrabLotInspectionValidator.validateRequest(
        _request(notes: List.filled(2001, 'a').join()),
      ),
      isNotNull,
    );

    expect(
      CrabLotInspectionValidator.validateRequest(
        _request(evidence: [_evidence]),
        registeredLotImageUrls: [_evidence],
      ),
      isNull,
    );

    expect(
      CrabLotInspectionValidator.validateRequest(
        _request(evidence: [_evidence]),
        registeredLotImageUrls: [],
      ),
      isNotNull,
    );

    expect(
      CrabLotInspectionValidator.validateEvidenceUrls(
        ['http://example.invalid/image.png'],
      ),
      isNotNull,
    );

    expect(
      CrabLotInspectionValidator.validateEvidenceUrls(
        List.generate(
          11,
          (i) => 'https://example.invalid/$i.png',
        ),
      ),
      isNotNull,
    );

    expect(
      CrabLotInspectionValidator.distinctEvidenceUrls(
        [_evidence, _evidence],
      ),
      [_evidence],
    );
  });

  test('CT-04-02 exact dedicated POST wire contract', () async {
    var posts = 0;

    final api = _api((request) async {
      posts++;

      expect(request.method, 'POST');
      expect(
        request.url.path,
        '/api/crab-lots/$_lotId/inspections/direct',
      );

      expect(
        request.headers['authorization'],
        'Bearer $_token',
      );

      expect(
        request.headers['content-type'],
        startsWith('application/json'),
      );

      expect(request.followRedirects, isFalse);

      final body = jsonDecode(request.body) as Map<String, dynamic>;

      expect(body, {
        'actualQuantity': 110,
        'actualDeadOnArrival': 8,
        'result': 'Good',
        'conditionNotes': 'Healthy crabs',
        'evidenceUrls': [_evidence],
      });

      return _ok(
        _postResponse(
          evidence: [_evidence],
          overrides: {
            'conditionNotes': 'Healthy crabs',
          },
        ),
      );
    });

    final response = await api.createDirectCrabLotInspection(
      _token,
      _lotId,
      _request(
        notes: '  Healthy crabs  ',
        evidence: [_evidence],
      ),
    );

    expect(posts, 1);
    expect(response.id, _reportId);
    expect(response.isAccepted, isTrue);
    expect(response.crabLotStatus, 'PendingStocking');
    expect(response.declaredQuantity, 100);
    expect(response.actualQuantity, 110);
    expect(response.actualLiveQuantity, 102);
    expect(response.evidenceUrls, [_evidence]);
    expect(response.rejectionReason, isNull);
  });

  test('records 1020 received crabs while only accepting part of the lot', () async {
    final api = _api((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['result'], 'Bad');
      expect(body['actualQuantity'], 1020);
      expect(body['acceptedQuantity'], 80);
      expect(body['healthyQuantity'], 978);
      expect(body['weakQuantity'], 20);
      expect(body['injuredQuantity'], 2);
      return _ok(_postResponse(result: 'Bad', overrides: {
        'acceptedQuantity': 80,
        'actualQuantity': 1020,
        'actualDeadOnArrival': 20,
        'actualLiveQuantity': 1000,
        'crabLotStatus': 'PendingStocking',
      }));
    });
    final checked = await api.createDirectCrabLotInspection(
      _token, _lotId,
      CreateDirectCrabLotInspectionRequest(
        actualQuantity: 1020, actualDeadOnArrival: 20,
        result: CrabLotInspectionResult.bad,
        acceptedQuantity: 80, healthyQuantity: 978,
        weakQuantity: 20, injuredQuantity: 2,
      ),
    );
    expect(checked.actualQuantity, 1020);
    expect(checked.actualLiveQuantity, 1000);
    expect(checked.acceptedQuantity, 80);
    expect(checked.crabLotStatus, 'PendingStocking');
  });

  test('CT-04-03 strict canonical response parsing', () async {
    http.Response next = _ok(_details());

    final api = _api((request) async => next);

    final empty = await api.fetchCrabLotInspectionDetails(
      _token,
      _lotId,
    );

    expect(empty.isEmpty, isTrue);
    expect(empty.assignment, isNull);
    expect(empty.latestReport, isNull);
    expect(empty.reports, isEmpty);

    next = _ok(_details(accepted: true));

    final accepted = await api.fetchCrabLotInspectionDetails(
      _token,
      _lotId,
    );

    expect(accepted.assignment!.farmingAreaId, isNull);
    expect(accepted.assignment!.updatedAt, isNull);
    expect(accepted.latestReport!.isAccepted, isTrue);
    expect(accepted.latestReport!.reviewNotes, isNull);
    expect(accepted.latestReport!.actualLiveQuantity, 102);
    expect(accepted.reports.length, 1);

    final missingReports = _details()..remove('reports');

    next = _ok(missingReports);

    await expectLater(
      api.fetchCrabLotInspectionDetails(_token, _lotId),
      throwsA(isA<FormatException>()),
    );

    next = _json({'data': _details()});

    await expectLater(
      api.fetchCrabLotInspectionDetails(_token, _lotId),
      throwsA(isA<FormatException>()),
    );

    next = _ok({
      ..._details(),
      'crabLotId': 'different-lot',
    });

    await expectLater(
      api.fetchCrabLotInspectionDetails(_token, _lotId),
      throwsA(isA<FormatException>()),
    );

    next = _ok(_postResponse(
      overrides: {'actualLiveQuantity': 999},
    ));

    await expectLater(
      api.createDirectCrabLotInspection(
        _token,
        _lotId,
        _request(),
      ),
      throwsA(isA<FormatException>()),
    );

    next = _ok(_postResponse(
      overrides: {'crabLotStatus': 'Pending'},
    ));

    await expectLater(
      api.createDirectCrabLotInspection(
        _token,
        _lotId,
        _request(),
      ),
      throwsA(isA<FormatException>()),
    );
  });

  test('CT-04-04 eligibility and session isolation', () async {
    var assigned = false;
    var partial = false;
    var delayDetails = false;
    var reads = 0;

    final started = Completer<void>();
    final pending = Completer<http.Response>();

    final service = _service((request) async {
      expect(request.method, 'GET');

      if (request.url.path == '/api/crab-lots') {
        return _ok([
          _lotJson(
            areas: ['area-a', 'area-b'],
            partial: partial,
          ),
        ]);
      }

      if (request.url.path == '/api/crab-lots/$_lotId/inspections') {
        reads++;

        if (delayDetails) {
          if (!started.isCompleted) {
            started.complete();
          }
          return pending.future;
        }

        return _ok(_details(assigned: assigned));
      }

      fail('Unexpected HTTP request: ${request.url.path}');
    });

    await service.load();

    final lot = service.findById(_lotId)!;

    // A Pending lot alone does not authorize direct inspection.
    expect(service.canDirectInspectLot(lot), isFalse);

    expect(
      await service.loadInspectionDetails(_lotId),
      isNotNull,
    );

    expect(service.canDirectInspectLot(lot), isTrue);

    assigned = true;

    await service.loadInspectionDetails(
      _lotId,
      force: true,
    );

    expect(service.canDirectInspectLot(lot), isTrue,
        reason: 'The manager can take over an unsubmitted legacy task.');

    expect(
      service.inspectionStateFor(_lotId).details!.hasAssignment,
      isTrue,
    );

    partial = true;
    await service.load();

    final partialLot = service.findById(_lotId)!;
    expect(service.canManageLot(partialLot), isFalse);
    expect(service.canDirectInspectLot(partialLot), isFalse);

    final previousReads = reads;

    expect(
      await service.loadInspectionDetails(
        _lotId,
        force: true,
      ),
      isNull,
    );

    expect(reads, previousReads);

    partial = false;
    assigned = false;
    delayDetails = true;

    await service.load();

    final generation = service.inspectionScopeGeneration;

    final staleRead = service.loadInspectionDetails(
      _lotId,
      force: true,
    );

    await started.future.timeout(
      const Duration(seconds: 10),
    );

    service.updateSession(
      _session.copyWith(
        token: 'new-test-token',
        selectedFarm: _b,
      ),
    );

    pending.complete(_ok(_details()));

    expect(await staleRead, isNull);
    expect(service.isInspectionScopeCurrent(generation), isFalse);
    expect(service.lots, isEmpty);

    expect(
      service.inspectionStateFor(_lotId).status,
      CrabLotInspectionLoadStatus.notLoaded,
    );

    final staleMutation = await service.executeDirectInspection(
      _lotId,
      _request(),
      expectedScopeGeneration: generation,
    );

    expect(
      staleMutation.outcome,
      CrabLotDirectInspectionOutcome.scopeChanged,
    );

    // A Manager with incomplete assigned area coverage
    // cannot manage the full multi-area lot.
    final restricted = _service(
      (request) async {
        fail('Unauthorized scope must not send HTTP requests.');
      },
      session: _session.copyWith(farms: [_a]),
    );

    expect(
      restricted.canManageLot(
        FarmingBatchRecord.fromJson(
          _lotJson(areas: ['area-a', 'area-b']),
        ),
      ),
      isFalse,
    );
  });

  test('CT-04-05 execution, duplicate guard and refresh', () async {
    for (final scenario in [
      ('Good', false),
      ('Bad', false),
      ('Good', true),
    ]) {
      final wireResult = scenario.$1;
      final failRefresh = scenario.$2;

      final result = wireResult == 'Good'
          ? CrabLotInspectionResult.good
          : CrabLotInspectionResult.bad;

      final expectedStatus = wireResult == 'Good'
          ? CrabLotWorkflowStatus.allocating
          : CrabLotWorkflowStatus.cancelled;

      final status = wireResult == 'Good' ? 'PendingStocking' : 'Cancelled';

      var committed = false;
      var posts = 0;
      var lotReads = 0;
      var inspectionReads = 0;

      final postStarted = Completer<void>();
      final postRelease = Completer<void>();

      final service = _service((request) async {
        final path = request.url.path;

        if (request.method == 'POST') {
          expect(
            path,
            '/api/crab-lots/$_lotId/inspections/direct',
          );

          posts++;

          final body = jsonDecode(request.body) as Map<String, dynamic>;

          expect(body['result'], wireResult);
          expect(body['actualQuantity'], 110);
          expect(body['actualDeadOnArrival'], 8);

          if (!postStarted.isCompleted) {
            postStarted.complete();
          }

          await postRelease.future;

          committed = true;

          return _ok(_postResponse(result: wireResult));
        }

        expect(request.method, 'GET');

        if (path == '/api/crab-lots') {
          return _ok([_lotJson()]);
        }

        if (path == '/api/crab-lots/$_lotId') {
          lotReads++;

          if (committed && failRefresh) {
            return _failure();
          }

          return _ok(
            _lotJson(status: committed ? status : 'Pending'),
          );
        }

        if (path == '/api/crab-lots/$_lotId/inspections') {
          inspectionReads++;

          return _ok(
            _details(
              accepted: committed,
              result: wireResult,
            ),
          );
        }

        fail('Unexpected HTTP request: $path');
      });

      await service.load();

      await service.loadInspectionDetails(_lotId);

      expect(
        service.canDirectInspectLot(
          service.findById(_lotId)!,
        ),
        isTrue,
      );

      final generation = service.inspectionScopeGeneration;

      final execution = service.executeDirectInspection(
        _lotId,
        _request(result: result),
        expectedScopeGeneration: generation,
      );

      await postStarted.future.timeout(
        const Duration(seconds: 10),
      );

      try {
        expect(
          service.inspectionStateFor(_lotId).isSubmitting,
          isTrue,
        );

        final duplicate = await service.executeDirectInspection(
          _lotId,
          _request(result: result),
          expectedScopeGeneration: generation,
        );

        expect(
          duplicate.outcome,
          CrabLotDirectInspectionOutcome.alreadySubmitting,
        );

        expect(posts, 1);
      } finally {
        postRelease.complete();
      }

      final outcome = await execution.timeout(
        const Duration(seconds: 10),
      );

      expect(outcome.isConfirmed, isTrue);
      expect(outcome.response!.isAccepted, isTrue);
      expect(outcome.response!.crabLotStatus, status);
      expect(outcome.response!.actualLiveQuantity, 102);
      expect(outcome.refreshComplete, !failRefresh);

      final state = service.inspectionStateFor(_lotId);

      expect(state.hasAcceptedInspection, isTrue);
      expect(state.isSubmitting, isFalse);
      expect(state.confirmedResponse!.id, _reportId);

      final cached = service.findById(_lotId)!;

      expect(cached.initialQuantity, 100);
      expect(cached.deadOnArrival, 5);
      expect(cached.stockedAt, isNull);
      expect(cached.closedAt, isNull);
      expect(cached.registeredQuantity, 0);

      if (failRefresh) {
        expect(outcome.requiresRefresh, isTrue);
        expect(state.error, isNotNull);

        // No optimistic status transition is allowed.
        expect(
          cached.workflowStatus,
          CrabLotWorkflowStatus.pending,
        );
      } else {
        expect(outcome.requiresRefresh, isFalse);
        expect(state.error, isNull);
        expect(cached.workflowStatus, expectedStatus);
        expect(state.details!.latestReport!.isAccepted, isTrue);
        expect(state.details!.latestReport!.actualQuantity, 110);
      }

      expect(service.canDirectInspectLot(cached), isFalse);

      final repeated = await service.executeDirectInspection(
        _lotId,
        _request(result: result),
        expectedScopeGeneration: generation,
      );

      expect(
        repeated.outcome,
        CrabLotDirectInspectionOutcome.rejected,
      );

      expect(posts, 1);
      expect(lotReads, 2);
      expect(inspectionReads, failRefresh ? 2 : 3);
    }
  });
}
