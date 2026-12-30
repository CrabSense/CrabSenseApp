import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import '../lib/models/auth_models.dart';
import '../lib/models/crab_lot_status.dart';
import '../lib/models/production_models.dart';
import '../lib/services/cloud_api_client.dart';
import '../lib/services/crab_lot_inbound_service.dart';

Map<String, dynamic> lotJson([
  Map<String, dynamic> overrides = const {},
]) =>
    {
      'id': 'lot-1',
      'lotCode': 'LOT-001',
      'name': 'WF-01 test lot',
      'importDate': '2026-12-01T09:30:00Z',
      'farmingAreaIds': ['area-a'],
      'isPartialScope': false,
      'quantity': 10,
      'placedCount': 0,
      'deadOnArrival': 1,
      'status': 'Pending',
      ...overrides,
    };

FarmingBatchRecord lot([
  Map<String, dynamic> overrides = const {},
]) =>
    FarmingBatchRecord.fromJson(lotJson(overrides));

void main() {
  setUp(() {
    dotenv.testLoad(
      fileInput: 'CLOUD_API_URL=http://127.0.0.1:1',
    );
  });

  test('direct inspection stepper skips the unused inspection stage', () {
    const steps = [
      CrabLotWorkflowStatus.pending,
      CrabLotWorkflowStatus.pendingStocking,
      CrabLotWorkflowStatus.pendingAssignment,
      CrabLotWorkflowStatus.waitingStocking,
      CrabLotWorkflowStatus.allocating,
      CrabLotWorkflowStatus.completed,
    ];
    for (final status in steps) {
      expect(status.detailProgressSteps, steps);
    }
    expect(CrabLotWorkflowStatus.cancelled.detailProgressSteps, [
      CrabLotWorkflowStatus.pending,
      CrabLotWorkflowStatus.cancelled,
    ]);
  });

  test('a legacy lot still in inspection shows the active inspection stage', () {
    final status = lot({'status': 'Inspecting'}).displayWorkflowStatus;
    expect(status, CrabLotWorkflowStatus.inspecting);
    expect(status.detailProgressSteps.indexOf(status), 1);
    expect(status.detailProgressSteps[1].label, 'Đang kiểm tra');
  });

  test('inbound stages label the lot without changing operation eligibility', () {
    final item = lot({'status': 'Allocating', 'inboundStage': 'PENDING_ASSIGNMENT'});
    expect(item.inboundDisplayStatus.label, 'Chờ phân công');
    expect(item.workflowStatus, CrabLotWorkflowStatus.allocating);
    final rejected = lot({'status': 'Cancelled', 'inboundStage': 'REJECTED'});
    expect(rejected.inboundDisplayStatus.label, 'Không tiếp nhận');
    expect(rejected.workflowStatus, CrabLotWorkflowStatus.cancelled);
  });

  // CT-01
  test('canonical workflow states and supported aliases normalize correctly',
      () {
    const expected = <String, CrabLotWorkflowStatus>{
      'Pending': CrabLotWorkflowStatus.pending,
      'Allocating': CrabLotWorkflowStatus.allocating,
      'PendingApproval': CrabLotWorkflowStatus.pendingApproval,
      'Completed': CrabLotWorkflowStatus.completed,
      'Cancelled': CrabLotWorkflowStatus.cancelled,
      ' InProgress ': CrabLotWorkflowStatus.allocating,
      'DONE': CrabLotWorkflowStatus.completed,
      'Canceled': CrabLotWorkflowStatus.cancelled,
      'cho xu ly': CrabLotWorkflowStatus.pending,
      'dang phan hop': CrabLotWorkflowStatus.allocating,
      'hoan tat': CrabLotWorkflowStatus.completed,
      'da huy': CrabLotWorkflowStatus.cancelled,
      'ch\u1EDD x\u1EED l\u00FD': CrabLotWorkflowStatus.pending,
      '\u0111ang ph\u00E2n h\u1ED9p': CrabLotWorkflowStatus.allocating,
      '\u0111\u00E3 ho\u00E0n t\u1EA5t': CrabLotWorkflowStatus.completed,
      '\u0111\u00E3 h\u1EE7y': CrabLotWorkflowStatus.cancelled,
    };

    for (final entry in expected.entries) {
      final status = CrabLotWorkflowStatusX.normalize(entry.key);

      expect(status, entry.value, reason: entry.key);
      expect(status.isCanonical, isTrue);
    }

    for (final raw in <String?>[
      null,
      '',
      'Unknown',
      'Closed',
      'UnexpectedState',
    ]) {
      final status = CrabLotWorkflowStatusX.normalize(raw);

      expect(
        status,
        CrabLotWorkflowStatus.unknown,
        reason: 'Unsupported state: $raw',
      );

      expect(status.isCanonical, isFalse);
    }

    expect(
      CrabLotWorkflowStatus.values.where((status) => status.isCanonical).length,
      5,
    );

    expect(CrabLotWorkflowStatus.completed.isTerminal, isTrue);
    expect(CrabLotWorkflowStatus.cancelled.isTerminal, isTrue);
    expect(CrabLotWorkflowStatus.pendingApproval.isTerminal, isFalse);
  });

  test('display stages follow workflow without changing the permission state',
      () {
    for (final (workflow, stage, expected) in [
      ('PendingInspection', 'PendingInspection', CrabLotWorkflowStatus.pending),
      ('PendingInspection', 'Inspecting', CrabLotWorkflowStatus.inspecting),
      ('Allocating', 'PendingStocking', CrabLotWorkflowStatus.pendingStocking),
      ('Allocating', 'Allocating', CrabLotWorkflowStatus.allocating),
      ('Completed', 'Completed', CrabLotWorkflowStatus.completed),
      ('Cancelled', 'Cancelled', CrabLotWorkflowStatus.cancelled),
    ]) {
      final record = lot({'workflowStatus': stage});
      expect(record.workflowStatus.api, workflow);
      expect(record.displayWorkflowStatus, expected);
      expect(expected.isFilterable, isTrue);
    }
  });

  // CT-02
  test('workflow status is authoritative and independent of crab quantities',
      () {
    expect(
      CrabLotWorkflowStatusX.resolve(
        raw: 'Pending',
        placed: 10,
        quantity: 10,
      ),
      CrabLotWorkflowStatus.pending,
    );

    expect(
      CrabLotWorkflowStatusX.resolve(
        raw: 'Allocating',
        placed: 10,
        quantity: 10,
      ),
      CrabLotWorkflowStatus.allocating,
    );

    expect(
      lot({
        'status': 'Completed',
        'workflowStatus': 'PendingApproval',
        'placedCount': 10,
      }).workflowStatus,
      CrabLotWorkflowStatus.pendingApproval,
    );

    expect(
      lot({
        'status': 'Pending',
        'workflowStatus': 'Completed',
        'placedCount': 0,
      }).workflowStatus,
      CrabLotWorkflowStatus.completed,
    );

    expect(
      lot({
        'status': 'Pending',
        'workflowStatus': 'UnsupportedState',
        'placedCount': 0,
      }).workflowStatus,
      CrabLotWorkflowStatus.unknown,
    );

    expect(
      lot({
        'status': 'Allocating',
        'placedCount': 10,
      }).workflowStatus,
      CrabLotWorkflowStatus.allocating,
    );
  });

  // CT-03
  test('DTO preserves scope, registration progress and lifecycle timestamps',
      () {
    final stockedAt = DateTime.utc(2026, 12, 5, 8, 30, 45, 123);
    final closedAt = DateTime.utc(2026, 12, 6, 9, 45, 12);

    final completed = lot({
      'status': 'Completed',
      'workflowStatus': 'Completed',
      'stockedAt': '2026-12-05T15:30:45.123+07:00',
      'registrationTargetQuantity': 9,
      'registeredQuantity': 9,
      'remainingQuantity': 0,
    });

    expect(completed.stockedAt, stockedAt);
    expect(completed.stockedAt!.isUtc, isTrue);
    expect(completed.closedAt, isNull);
    expect(completed.isClosed, isFalse);
    expect(completed.workflowStatus, CrabLotWorkflowStatus.completed);
    expect(completed.registrationTargetQuantity, 9);
    expect(completed.registeredQuantity, 9);
    expect(completed.remainingQuantity, 0);

    // ImportDate remains a date-only field.
    expect(completed.startDate, DateTime(2026, 12, 1));

    final closed = lot({
      'status': 'Closed',
      'workflowStatus': 'Completed',
      'closedAt': '2026-12-06T09:45:12Z',
    });

    expect(closed.closedAt, closedAt);
    expect(closed.isClosed, isTrue);
    expect(closed.workflowStatus, CrabLotWorkflowStatus.completed);

    final partial = lot({
      'status': 'Allocating',
      'workflowStatus': null,
      'isPartialScope': true,
      'quantity': 3,
      'placedCount': 3,
      'remainingQuantity': null,
    });

    expect(partial.isPartialScope, isTrue);
    expect(partial.workflowStatus, CrabLotWorkflowStatus.unknown);
    expect(
      partial.displayWorkflowStatus,
      CrabLotWorkflowStatus.allocating,
    );
    expect(partial.hasKnownWorkflowStatus, isFalse);
    expect(partial.remainingQuantity, isNull);

    final pascalCase = FarmingBatchRecord.fromJson({
      'Id': 'lot-2',
      'LotCode': 'LOT-002',
      'ImportDate': '2026-12-01',
      'FarmingAreaIds': ['area-a'],
      'Status': 'Allocating',
      'WorkflowStatus': 'Allocating',
      'StockedAt': '2026-12-05T08:30:45.123Z',
      'Quantity': 10,
      'PlacedCount': 2,
      'RegistrationTargetQuantity': 9,
      'RegisteredQuantity': 2,
      'RemainingQuantity': 7,
    });

    expect(pascalCase.stockedAt, stockedAt);
    expect(pascalCase.workflowStatus, CrabLotWorkflowStatus.allocating);
    expect(pascalCase.registrationTargetQuantity, 9);
    expect(pascalCase.registeredQuantity, 2);
    expect(pascalCase.remainingQuantity, 7);

    final malformed = lot({
      'stockedAt': 'invalid-timestamp',
      'closedAt': '',
      'registrationTargetQuantity': -1,
      'registeredQuantity': '2',
      'remainingQuantity': 1.5,
    });

    expect(malformed.stockedAt, isNull);
    expect(malformed.closedAt, isNull);
    expect(malformed.registrationTargetQuantity, isNull);
    expect(malformed.registeredQuantity, isNull);
    expect(malformed.remainingQuantity, isNull);
  });

  // CT-04
  test('Desktop eligibility and generic mutation guards protect WF-01',
      () async {
    var requests = 0;

    final api = CloudApiClient(
      client: MockClient((request) async {
        requests++;
        fail('Unexpected HTTP request: ${request.method} ${request.url}');
      }),
    );

    const farm = FarmSummary(
      id: 'area-a',
      code: 'A',
      name: 'Test area',
    );

    const session = AuthSession(
      token: 'test-token',
      user: AuthUser(
        id: 'manager',
        email: '',
        displayName: 'Manager',
        role: UserRoles.farmManager,
      ),
      farms: [farm],
      selectedFarm: farm,
      isOrgAdmin: false,
    );

    final service = CrabLotInboundService(
      session: session,
      api: api,
    );

    addTearDown(service.dispose);

    final pending = lot({
      'registeredQuantity': 0,
    });

    expect(service.canManageLot(pending), isTrue);
    // Pending alone does not prove that the inspection lookup is empty.
    expect(service.canEditLot(pending), isFalse);
    expect(service.canUploadLotPhotos(pending), isFalse);
    expect(service.canDeleteLot(pending), isFalse);
    expect(service.canCloseLot(pending), isFalse);

    expect(
      service.canDeleteLot(lot({'registeredQuantity': 1})),
      isFalse,
    );

    expect(
      service.canDeleteLot(lot({'registeredQuantity': null})),
      isFalse,
    );

    final completed = lot({
      'status': 'Completed',
      'workflowStatus': 'Completed',
      'stockedAt': '2026-12-05T08:30:45Z',
      'registeredQuantity': 9,
    });

    expect(service.canCloseLot(completed), isTrue);
    expect(service.canEditLot(completed), isFalse);
    expect(service.canDeleteLot(completed), isFalse);

    for (final status in ['PendingInspection', 'Inspecting', 'PendingStocking', 'Allocating']) {
      final incomplete = lot({'status': status, 'workflowStatus': status});
      expect(service.canCloseLot(incomplete), isFalse, reason: status);
    }

    final unknown = lot({
      'status': 'Unknown',
      'stockedAt': '2026-12-05T08:30:45Z',
      'registeredQuantity': 0,
    });

    expect(service.canCloseLot(unknown), isFalse);
    expect(service.canDeleteLot(unknown), isFalse);

    for (final restricted in [
      lot({'isPartialScope': true}),
      lot({
        'farmingAreaIds': ['area-b']
      }),
      lot({
        'farmingAreaIds': ['area-a', 'area-b']
      }),
    ]) {
      expect(service.canManageLot(restricted), isFalse);
      expect(service.canEditLot(restricted), isFalse);
      expect(service.canUploadLotPhotos(restricted), isFalse);
      expect(service.canCloseLot(restricted), isFalse);
      expect(service.canDeleteLot(restricted), isFalse);
    }

    final closed = lot({
      'status': 'Closed',
      'workflowStatus': 'Completed',
      'stockedAt': '2026-12-05T08:30:45Z',
      'closedAt': '2026-12-06T09:45:12Z',
      'registeredQuantity': 0,
    });

    expect(service.canEditLot(closed), isFalse);
    expect(service.canUploadLotPhotos(closed), isFalse);
    expect(service.canCloseLot(closed), isFalse);
    expect(service.canDeleteLot(closed), isFalse);

    // A generic update must never send workflow status over HTTP.
    for (final status in [
      'PendingInspection',
      'Inspecting',
      'PendingStocking',
      'Allocating',
      'Completed',
      'Cancelled',
      '',
    ]) {
      await expectLater(
        api.updateCrabLot(
          'test-token',
          'lot-1',
          status: status,
        ),
        throwsA(isA<ArgumentError>()),
      );
    }

    expect(requests, 0);
  });
}
