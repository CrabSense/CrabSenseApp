import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crab_farm_monitor_desktop/models/production_models.dart';
import 'package:crab_farm_monitor_desktop/services/crab_lot_stocking_service.dart';
import 'package:crab_farm_monitor_desktop/widgets/lot/crab_lot_stocking_summary_monitor.dart';
import 'package:crab_farm_monitor_desktop/models/crab_lot_stocking_summary_models.dart';

const id = '11111111-1111-4111-8111-111111111111';
const sid = '22222222-2222-4222-8222-222222222222';
const manager = '33333333-3333-4333-8333-333333333333';
const ts = '2026-12-07T00:00:00Z';
const reviewedTs = '2026-12-07T01:00:00Z';
Map<String, dynamic> fixture({bool submitted = false, bool valid = true}) {
  final source = <String, dynamic>{
    'crabLotId': id,
    'stockingAssignmentId': id,
    'inspectionReportId': id,
    'farmingAreaId': id,
    'responsibleManagerId': manager,
    'assignedStaffUserId': id,
    'lotCode': 'TEST-LOT',
    'stockedAt': ts,
    'targetQuantity': 1,
    'registeredQuantity': 1,
    'remainingQuantity': 0,
  };
  final metadata = <String, dynamic>{
    'summaryId': sid,
    'revision': 1,
    'status': submitted ? 'Submitted' : 'Draft',
    'concurrencyVersion': 9,
    'generatedByUserId': id,
    'generatedAt': ts,
    'createdAt': ts,
    if (submitted) 'submittedByUserId': id,
    if (submitted) 'submittedAt': ts,
  };
  final lifecycle = <String, dynamic>{
    'lotStatus': submitted ? 'PendingApproval' : 'Allocating',
    'assignmentStatus': submitted ? 'SummarySubmitted' : 'InProgress',
    'lotConcurrencyVersion': 3,
    'assignmentConcurrencyVersion': 7,
    'stockedAt': ts,
    'closedAt': null,
  };
  return {
    ...source,
    ...lifecycle,
    'hasSummary': true,
    'historyCount': 1,
    'currentSummaryMetadata': metadata,
    'validity': {
      'status': valid ? 'Valid' : 'Stale',
      'isValid': valid,
      'isStale': !valid,
      'requiresRegeneration': !valid,
      'evaluatedAt': ts,
      'findings': []
    },
    'summary': {
      ...source,
      ...lifecycle,
      ...metadata,
      'id': sid,
      'registeredCount': 1,
      'boxCount': 1,
      'totalInitialWeightGram': 100,
      'sourceFingerprint': 'test-fingerprint',
      'isStale': !valid,
      'summaryConcurrencyVersion': 9,
      'snapshot': {
        'schemaVersion': 1,
        'distinctInitialBoxCount': 1,
        'source': {
          ...source,
          'crabs': [
            {
              'crabId': id,
              'initialAllocationId': id,
              'initialBoxId': id,
              'initialMeasurementId': id,
              'crabCode': 'C1',
              'qrCode': 'QR-C1',
              'initialGender': 'Unknown',
              'registeredAt': ts,
              'registrationDataVersion': 1,
              'initialWeightGram': 100,
              'initialCarapaceWidthMm': 50,
              'initialCarapaceLengthMm': 60
            }
          ]
        },
        'measurements': {
          'totalInitialWeightGram': 100,
          'averageInitialWeightGram': 100,
          'minimumInitialWeightGram': 100,
          'maximumInitialWeightGram': 100,
          'averageInitialCarapaceWidthMm': 50,
          'averageInitialCarapaceLengthMm': 60
        },
        'genderDistribution': [],
        'crabTypeDistribution': [],
        'initialConditionDistribution': []
      },
    },
  };
}

CrabLotStockingSummaryReviewDto parse(Map<String, dynamic> j) =>
    CrabLotStockingSummaryReviewDto.fromJson(j);
Map<String, dynamic> result(String status, String lot, String assignment) => {
      'crabLotId': id,
      'stockingAssignmentId': id,
      'summaryId': sid,
      'revision': 1,
      'summaryStatus': status,
      'lotStatus': lot,
      'assignmentStatus': assignment,
      'submittedByUserId': id,
      'submittedAt': ts,
      'stockedAt': ts,
      'closedAt': null,
      'lotConcurrencyVersion': 4,
      'assignmentConcurrencyVersion': 8,
      'summaryConcurrencyVersion': 10,
      'updatedAt': reviewedTs,
    };

class _LegacySummaryService implements CrabLotStockingService {
  @override
  int get scopeGeneration => 1;

  @override
  bool isScopeCurrent(int generation) => generation == scopeGeneration;

  @override
  bool canManageLot(FarmingBatchRecord lot) => true;

  @override
  bool canReviewSummary(
          FarmingBatchRecord lot, CrabLotStockingSummaryReviewDto r,
          {required bool approve}) =>
      false;

  @override
  Future<
          ({
            CrabLotStockingSummaryReviewDto review,
            CrabLotStockingSummaryHistoryDto history
          })>
      readSummaryMonitor(FarmingBatchRecord lot,
          {required bool Function() viewCurrent}) async {
    final data = fixture(submitted: true);
    final metadata = {
      ...Map<String, dynamic>.from(data['currentSummaryMetadata'] as Map),
      'status': 'Approved',
      'reviewedByUserId': manager,
      'reviewedAt': reviewedTs,
      'reviewNotes': 'Đã đối chiếu số cua',
    };
    final approved = {
      ...Map<String, dynamic>.from(data['summary'] as Map),
      ...metadata,
      'lotStatus': 'Completed',
      'assignmentStatus': 'Completed',
    };
    data['lotStatus'] = 'Completed';
    data['assignmentStatus'] = 'Completed';
    data['summary'] = null;
    data['approvedSummary'] = approved;
    data['currentSummaryMetadata'] = metadata;
    return (
      review: parse(data),
      history: CrabLotStockingSummaryHistoryDto.fromJson({
        ...data,
        'currentSummaryId': sid,
        'revisions': [metadata],
      }),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('Desktop opens an approved legacy summary revision',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: CrabLotStockingSummaryMonitor(
            service: _LegacySummaryService(),
            lot: FarmingBatchRecord(
              id: id,
              boxId: '',
              batchCode: 'TEST-LOT',
              startDate: DateTime.utc(2026),
              initialQuantity: 1,
              currentQuantity: 1,
              status: 'Completed',
            ),
            staffName: 'Nhân viên',
            managerName: 'Quản lý',
            areaName: 'Khu 1',
            scopeCurrent: () => true,
            onWorkflowRefresh: () async {},
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Tổng kết thả cua'), findsOneWidget);
    final history = find.text('Lịch sử phiên bản (1)');
    await tester.ensureVisible(history);
    await tester.tap(history);
    await tester.pumpAndSettle();
    final revision = find.text('Phiên bản 1 · Đã duyệt');
    await tester.ensureVisible(revision);
    await tester.tap(revision);
    await tester.pumpAndSettle();
    expect(
        find.descendant(
          of: find
              .ancestor(of: revision, matching: find.byType(ExpansionTile))
              .first,
          matching: find.text('Đã đối chiếu số cua'),
        ),
        findsOneWidget);
  });

  test('Approved snapshot is read separately from the working summary', () {
    final data = fixture(submitted: true);
    final approved = Map<String, dynamic>.from(data['summary'] as Map);
    approved['status'] = 'Approved';
    data['summary'] = null;
    data['approvedSummary'] = approved;
    final review = parse(data);
    expect(review.summary, isNull);
    expect(review.approvedSummary?.status, 'Approved');
    expect(review.approvedSummary?.registeredCount, 1);
  });
  test('CT09-04 approve validates readiness, payload, reviewer and completion',
      () {
    final r = parse(fixture(submitted: true));
    final req = StockingReviewRequest(r, approve: true, notes: '  verified  ');
    expect(req.toJson(), {
      'expectedLotVersion': 3,
      'expectedAssignmentVersion': 7,
      'expectedSummaryVersion': 9,
      'reviewNotes': 'verified'
    });
    final j = {
      ...result('Approved', 'Completed', 'Completed'),
      'reviewedByUserId': manager,
      'reviewedAt': reviewedTs,
      'reviewNotes': 'verified'
    };
    expect(() => StockingReviewResult.verify(j, req), returnsNormally);
    for (final bad in <Map<String, dynamic>>[
      {'reviewedByUserId': id},
      {'closedAt': reviewedTs},
      {'assignmentStatus': 'InProgress'},
      {'lotConcurrencyVersion': 3}
    ]) {
      expect(() => StockingReviewResult.verify({...j, ...bad}, req),
          throwsFormatException);
    }
    expect(
        () => StockingReviewRequest(
            parse(fixture(submitted: true, valid: false)),
            approve: true),
        throwsStateError);
  });
  test(
      'CT09-05 reject permits stale submitted revision and requires nonblank reason',
      () {
    final r = parse(fixture(submitted: true, valid: false));
    expect(() => StockingReviewRequest(r, approve: false, notes: '  '),
        throwsStateError);
    expect(
        () => StockingReviewRequest(r,
            approve: false, notes: List.filled(2001, 'x').join()),
        throwsStateError);
    final req = StockingReviewRequest(r, approve: false, notes: ' revise ');
    expect(req.toJson(), {
      'expectedLotVersion': 3,
      'expectedAssignmentVersion': 7,
      'expectedSummaryVersion': 9,
      'rejectionReason': 'revise'
    });
    final j = {
      ...result('Rejected', 'Allocating', 'InProgress'),
      'reviewedByUserId': manager,
      'reviewedAt': reviewedTs,
      'reviewNotes': 'revise'
    };
    expect(() => StockingReviewResult.verify(j, req), returnsNormally);
    expect(() => StockingReviewResult.verify({...j, 'summaryId': manager}, req),
        throwsFormatException);
    expect(() => StockingReviewResult.verify({...j, 'reviewNotes': null}, req),
        throwsFormatException);
  });
}
