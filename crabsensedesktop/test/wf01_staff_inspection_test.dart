import 'dart:convert';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../lib/models/auth_models.dart';
import '../lib/models/crab_lot_inspection_models.dart';
import '../lib/models/crab_lot_status.dart';
import '../lib/services/cloud_api_client.dart';
import '../lib/services/crab_lot_inbound_service.dart';
import '../lib/services/crab_service.dart';

const _lotId = '00000000-0000-0000-0000-000000000101';
const _managerId = '00000000-0000-0000-0000-000000000102';
const _staffId = '00000000-0000-0000-0000-000000000103';
const _otherStaffId = '00000000-0000-0000-0000-000000000104';
const _assignmentId = '00000000-0000-0000-0000-000000000105';
const _reportId = '00000000-0000-0000-0000-000000000106';

const _timestamp = '2026-12-06T08:00:00Z';
const _reviewTimestamp = '2026-12-06T09:00:00Z';
const _token = 'wf01-fixture-token';

const _areaA = FarmSummary(
  id: 'area-a',
  code: 'A',
  name: 'Area A',
);

const _areaB = FarmSummary(
  id: 'area-b',
  code: 'B',
  name: 'Area B',
);

const _session = AuthSession(
  token: _token,
  user: AuthUser(
    id: _managerId,
    email: '',
    displayName: 'Fixture Manager',
    role: UserRoles.farmManager,
  ),
  farms: [_areaA, _areaB],
  selectedFarm: _areaA,
  isOrgAdmin: false,
);

const _lotPath = '/api/crab-lots/$_lotId';
const _inspectionPath = '$_lotPath/inspections';
const _assignPath = '$_inspectionPath/assign';
const _reviewPath = '$_inspectionPath/reports/$_reportId/review';

enum _Stage {
  empty,
  assigned,
  submitted,
  accepted,
}

/// In-memory server fixture. No real Backend connection is used.
class _InspectionServer {
  _InspectionServer({
    required this.stage,
    this.result = 'Good',
  });

  _Stage stage;
  final String result;

  final requests = <http.Request>[];
  final unexpected = <String>[];

  int assignmentPosts = 0;
  int reviewPosts = 0;
  int lotReads = 0;
  int inspectionReads = 0;
  int listReads = 0;

  final candidateAreas = <String>[];

  bool get accepted => stage == _Stage.accepted;

  bool get hasReport => stage == _Stage.submitted || accepted;

  String get lotStatus {
    if (!accepted) {
      return 'Inspecting';
    }

    return result == 'Good' ? 'PendingStocking' : 'Cancelled';
  }

  int get lotVersion => switch (stage) {
        _Stage.empty => 0,
        _Stage.assigned => 1,
        _Stage.submitted => 2,
        _Stage.accepted => 3,
      };

  int get assignmentVersion => switch (stage) {
        _Stage.empty => 0,
        _Stage.assigned => 0,
        _Stage.submitted => 1,
        _Stage.accepted => 2,
      };

  Map<String, dynamic> lot() => {
        'id': _lotId,
        'lotCode': 'LOT-WF01-STAFF',
        'name': 'WF-01 Staff Inspection',
        'quantity': 100,
        'deadOnArrival': 5,
        'placedCount': 0,
        'registeredQuantity': 0,
        'registrationTargetQuantity': 95,
        'remainingQuantity': 95,
        'importDate': _timestamp,
        'status': lotStatus,
        'workflowStatus': lotStatus,
        'farmingAreaIds': [_areaA.id, _areaB.id],
        'isPartialScope': false,
      };

  Map<String, dynamic> assignment() => {
        'id': _assignmentId,
        'crabLotId': _lotId,
        'farmingAreaId': _areaA.id,
        'responsibleManagerId': _managerId,
        'inspectorUserId': _staffId,
        'inspectionMode': 'StaffInspection',
        'status': accepted ? 'Completed' : 'Assigned',
        'assignedAt': _timestamp,
        'concurrencyVersion': assignmentVersion,
        'createdAt': _timestamp,
      };

  Map<String, dynamic> report() => {
        'id': _reportId,
        'inspectionAssignmentId': _assignmentId,
        'inspectorUserId': _staffId,
        'revisionNumber': 1,
        'declaredQuantity': 100,
        'declaredDeadOnArrival': 5,
        'actualQuantity': 110,
        'actualDeadOnArrival': result == 'Good' ? 8 : 110,
        'actualLiveQuantity': result == 'Good' ? 102 : 0,
        'result': result,
        'conditionNotes': 'Fixture inspection',
        if (result == 'Bad') 'rejectionReason': 'No live crabs',
        'evidenceUrls': <String>[],
        'status': accepted ? 'Accepted' : 'Submitted',
        'inspectedAt': _timestamp,
        'submittedAt': _timestamp,
        'createdAt': _timestamp,
        'concurrencyVersion': accepted ? 1 : 0,
        if (accepted) ...{
          'reviewedByUserId': _managerId,
          'reviewedAt': _reviewTimestamp,
          'reviewNotes': 'Accepted fixture',
          'updatedAt': _reviewTimestamp,
        },
      };

  Map<String, dynamic> details() => {
        'crabLotId': _lotId,
        'lotCode': 'LOT-WF01-STAFF',
        'crabLotStatus': lotStatus,
        'declaredQuantity': 100,
        'declaredDeadOnArrival': 5,
        if (stage != _Stage.empty) 'assignment': assignment(),
        if (hasReport) 'latestReport': report(),
        'reports': [
          if (hasReport) report(),
        ],
        'crabLotConcurrencyVersion': lotVersion,
      };

  http.Response ok(Object data) => http.Response(
        jsonEncode({
          'success': true,
          'data': data,
        }),
        200,
        headers: {'content-type': 'application/json'},
      );

  http.Response unexpectedRequest(http.Request request) {
    final description = '${request.method} ${request.url.path}';

    unexpected.add(description);

    return http.Response(
      jsonEncode({
        'success': false,
        'message': 'Unexpected fixture request',
      }),
      500,
      headers: {'content-type': 'application/json'},
    );
  }

  Future<http.Response> handle(http.Request request) async {
    requests.add(request);

    if (request.headers['authorization'] != 'Bearer $_token') {
      unexpected.add('Incorrect authorization header');
      return unexpectedRequest(request);
    }

    final path = request.url.path;

    if (request.method == 'GET') {
      if (path == '/api/crab-lots') {
        listReads++;
        return ok([lot()]);
      }

      if (path == _lotPath) {
        lotReads++;
        return ok(lot());
      }

      if (path == _inspectionPath) {
        inspectionReads++;
        return ok(details());
      }

      if (path == '/api/harvest-assignments/staff') {
        final area = request.url.queryParameters['farmingAreaId'];

        if (area != _areaA.id && area != _areaB.id) {
          return unexpectedRequest(request);
        }

        candidateAreas.add(area!);

        // Shared Staff occurs in both candidate responses.
        // The invalid candidate must never reach the selection list.
        return ok([
          {
            'id': _staffId,
            'fullName': 'Alpha Staff',
            'userCode': 'STAFF-001',
          },
          if (area == _areaB.id)
            {
              'id': _otherStaffId,
              'fullName': 'Beta Staff',
            },
          {
            'id': 'invalid-staff-id',
            'fullName': 'Invalid Staff',
          },
        ]);
      }
    }

    if (request.method == 'POST' && path == _assignPath) {
      assignmentPosts++;

      if (stage != _Stage.empty) {
        return unexpectedRequest(request);
      }

      stage = _Stage.assigned;
      return ok(details());
    }

    if (request.method == 'POST' && path == _reviewPath) {
      reviewPosts++;

      if (stage != _Stage.submitted) {
        return unexpectedRequest(request);
      }

      stage = _Stage.accepted;
      return ok(details());
    }

    return unexpectedRequest(request);
  }
}

void main() {
  setUp(() {
    dotenv.testLoad(
      fileInput: 'CLOUD_API_URL=http://localhost:5080',
    );
  });

  test('CT-01 Staff candidate lookup and confirmed assignment', () async {
    final server = _InspectionServer(
      stage: _Stage.empty,
    );

    final client = MockClient(server.handle);
    final api = CloudApiClient(client: client);

    final service = CrabLotInboundService(
      session: _session,
      api: api,
    );

    addTearDown(client.close);
    addTearDown(service.dispose);

    await service.load();

    final lot = service.findById(_lotId)!;

    expect(service.canAssignStaffInspection(lot), isFalse);

    final empty = await service.loadInspectionDetails(_lotId);

    expect(empty, isNotNull);
    expect(empty!.isEmpty, isTrue);
    expect(service.canAssignStaffInspection(lot), isTrue);

    final generation = service.inspectionScopeGeneration;

    final candidates = await service.loadInspectionStaffCandidates(
      _lotId,
      expectedScopeGeneration: generation,
    );

    expect(
      candidates.map((item) => item.id).toList(),
      [_staffId, _otherStaffId],
    );

    expect(
      server.candidateAreas,
      unorderedEquals([_areaA.id, _areaB.id]),
    );

    final outcome = await service.assignStaffInspection(
      _lotId,
      const AssignCrabLotInspectionRequest(
        staffUserId: _staffId,
        notes: '  Inspect this lot  ',
      ),
      expectedScopeGeneration: generation,
    );

    expect(
      outcome.outcome,
      CrabLotStaffAssignmentOutcome.confirmed,
      reason: outcome.message,
    );

    expect(outcome.isConfirmed, isTrue);
    expect(outcome.refreshComplete, isTrue);
    expect(outcome.response!.assignment!.id, _assignmentId);
    expect(outcome.response!.assignment!.inspectorUserId, _staffId);

    expect(
      outcome.response!.assignment!.responsibleManagerId,
      _managerId,
    );

    expect(
      outcome.response!.assignment!.status,
      'Assigned',
    );

    expect(outcome.response!.latestReport, isNull);
    expect(outcome.response!.reports, isEmpty);

    final state = service.inspectionStateFor(_lotId);

    expect(state.confirmedStaffAssignment, isNotNull);
    expect(state.details!.assignment!.id, _assignmentId);
    expect(state.isSubmitting, isFalse);
    expect(state.error, isNull);

    final cached = service.findById(_lotId)!;

    expect(cached.workflowStatus, CrabLotWorkflowStatus.pending);
    expect(cached.initialQuantity, 100);
    expect(cached.deadOnArrival, 5);
    expect(cached.registeredQuantity, 0);
    expect(cached.stockedAt, isNull);

    expect(service.canAssignStaffInspection(cached), isFalse);
    expect(service.canDirectInspectLot(cached), isTrue);

    final writes =
        server.requests.where((request) => request.method == 'POST').toList();

    expect(writes, hasLength(1));
    expect(writes.single.url.path, _assignPath);

    expect(
      jsonDecode(writes.single.body),
      {
        'staffUserId': _staffId,
        'notes': 'Inspect this lot',
      },
    );

    expect(server.assignmentPosts, 1);
    expect(server.reviewPosts, 0);
    expect(server.lotReads, 2);
    expect(server.inspectionReads, 3);

    // Every authorized area is checked again during mutation.
    expect(
      server.candidateAreas,
      unorderedEquals([
        _areaA.id,
        _areaB.id,
        _areaA.id,
        _areaB.id,
      ]),
    );

    expect(server.unexpected, isEmpty);
  });

  test('CT-02 Accept Good and Bad reports with authoritative caches', () async {
    for (final wireResult in ['Good', 'Bad']) {
      final server = _InspectionServer(
        stage: _Stage.submitted,
        result: wireResult,
      );

      final client = MockClient(server.handle);
      final api = CloudApiClient(client: client);

      final inbound = CrabLotInboundService(
        session: _session,
        api: api,
      );

      final crabs = CrabService(
        session: _session,
        api: api,
      );

      try {
        await inbound.load();
        await inbound.loadInspectionDetails(_lotId);

        expect(
          await crabs.refreshLotsWithResult(),
          isTrue,
        );

        final original = inbound.findById(_lotId)!;

        expect(
          original.workflowStatus,
          CrabLotWorkflowStatus.pending,
        );

        expect(
          crabs.lots.single.workflowStatus,
          CrabLotWorkflowStatus.pending,
        );

        expect(
          inbound.canReviewStaffInspection(original),
          isTrue,
          reason: wireResult,
        );

        final beforeReview =
            inbound.inspectionStateFor(_lotId).details!.latestReport!;

        expect(beforeReview.status, 'Submitted');
        expect(beforeReview.concurrencyVersion, 0);

        final generation = inbound.inspectionScopeGeneration;

        final outcome = await inbound.reviewStaffInspection(
          _lotId,
          _reportId,
          ReviewCrabLotInspectionReportRequest(
            expectedReportVersion: beforeReview.concurrencyVersion,
            reviewNotes: '  Accepted fixture  ',
          ),
          expectedScopeGeneration: generation,
        );

        expect(
          outcome.outcome,
          CrabLotStaffReviewOutcome.confirmed,
          reason: '${outcome.message} ($wireResult)',
        );

        expect(outcome.isConfirmed, isTrue);
        expect(outcome.refreshComplete, isTrue);

        final accepted = outcome.response!;

        final expectedStatus = wireResult == 'Good'
            ? CrabLotWorkflowStatus.allocating
            : CrabLotWorkflowStatus.cancelled;

        final expectedWireStatus =
            wireResult == 'Good' ? 'PendingStocking' : 'Cancelled';

        expect(accepted.crabLotStatus, expectedWireStatus);
        expect(accepted.assignment!.status, 'Completed');
        expect(accepted.assignment!.concurrencyVersion, 2);

        expect(accepted.latestReport!.id, _reportId);
        expect(accepted.latestReport!.isAccepted, isTrue);
        expect(accepted.latestReport!.revisionNumber, 1);
        expect(accepted.latestReport!.concurrencyVersion, 1);

        expect(
          accepted.latestReport!.reviewedByUserId,
          _managerId,
        );

        expect(
          accepted.latestReport!.actualQuantity,
          beforeReview.actualQuantity,
        );

        expect(
          accepted.latestReport!.actualDeadOnArrival,
          beforeReview.actualDeadOnArrival,
        );

        expect(
          accepted.latestReport!.result,
          beforeReview.result,
        );

        final initialState = inbound.inspectionStateFor(_lotId);

        expect(
          initialState.confirmedStaffAssignment!.latestReport!.isAccepted,
          isTrue,
        );

        expect(initialState.isSubmitting, isFalse);
        expect(initialState.error, isNull);

        // The service refreshes Inbound data from authoritative GET.
        expect(
          inbound.findById(_lotId)!.workflowStatus,
          expectedStatus,
        );

        // CrabService remains independent until its own refresh.
        expect(
          crabs.lots.single.workflowStatus,
          CrabLotWorkflowStatus.pending,
        );

        final lotReadsBeforeSync = server.lotReads;
        final reportReadsBeforeSync = server.inspectionReads;
        final listReadsBeforeSync = server.listReads;

        // Exercise the public GET sequence used by the UI.
        final refreshedLot = await inbound.refreshOne(_lotId);

        final refreshedDetails = await inbound.loadInspectionDetails(
          _lotId,
          force: true,
        );

        final productionRefreshed = await crabs.refreshLotsWithResult();

        expect(refreshedLot, isNotNull);
        expect(refreshedDetails, isNotNull);
        expect(productionRefreshed, isTrue);

        expect(server.lotReads, lotReadsBeforeSync + 1);

        expect(
          server.inspectionReads,
          reportReadsBeforeSync + 1,
        );

        expect(
          server.listReads,
          listReadsBeforeSync + 1,
        );

        final inboundLot = inbound.findById(_lotId)!;
        final productionLot = crabs.lots.single;

        expect(inboundLot.id, productionLot.id);
        expect(inboundLot.workflowStatus, expectedStatus);

        expect(
          productionLot.workflowStatus,
          expectedStatus,
        );

        expect(inboundLot.initialQuantity, 100);
        expect(productionLot.initialQuantity, 100);
        expect(inboundLot.deadOnArrival, 5);
        expect(productionLot.deadOnArrival, 5);
        expect(inboundLot.registeredQuantity, 0);
        expect(productionLot.registeredQuantity, 0);
        expect(inboundLot.stockedAt, isNull);
        expect(productionLot.stockedAt, isNull);
        expect(inboundLot.isClosed, isFalse);

        expect(refreshedDetails!.latestReport!.isAccepted, isTrue);

        expect(
          inbound.inspectionStateFor(_lotId).error,
          isNull,
        );

        expect(
          inbound.canReviewStaffInspection(inboundLot),
          isFalse,
        );

        final repeated = await inbound.reviewStaffInspection(
          _lotId,
          _reportId,
          const ReviewCrabLotInspectionReportRequest(
            expectedReportVersion: 0,
          ),
          expectedScopeGeneration: generation,
        );

        expect(
          repeated.outcome,
          CrabLotStaffReviewOutcome.rejected,
        );

        final writes = server.requests
            .where((request) => request.method == 'POST')
            .toList();

        expect(writes, hasLength(1));
        expect(writes.single.url.path, _reviewPath);

        expect(
          jsonDecode(writes.single.body),
          {
            'action': 'Accept',
            'expectedReportVersion': 0,
            'reviewNotes': 'Accepted fixture',
          },
        );

        expect(server.reviewPosts, 1);
        expect(server.assignmentPosts, 0);
        expect(server.candidateAreas, isEmpty);
        expect(server.unexpected, isEmpty);
      } finally {
        crabs.dispose();
        inbound.dispose();
        client.close();
      }
    }
  });
}
