import 'package:flutter_test/flutter_test.dart';
import 'package:crabsensemobile/features/crab_lot_stocking/domain/models/crab_lot_stocking_summary_models.dart';

const id = '11111111-1111-4111-8111-111111111111';
const sid = '22222222-2222-4222-8222-222222222222';
const manager = '33333333-3333-4333-8333-333333333333';
const ts = '2026-12-07T00:00:00Z';
const reviewedTs = '2026-12-07T01:00:00Z';
Map<String,dynamic> fixture({bool submitted = false, bool valid = true}) {
  final source = <String,dynamic>{
    'crabLotId': id, 'stockingAssignmentId': id, 'inspectionReportId': id,
    'farmingAreaId': id, 'responsibleManagerId': manager, 'assignedStaffUserId': id,
    'lotCode': 'TEST-LOT', 'stockedAt': ts, 'targetQuantity': 1,
    'registeredQuantity': 1, 'remainingQuantity': 0,
  };
  final metadata = <String,dynamic>{
    'summaryId': sid, 'revision': 1, 'status': submitted ? 'Submitted' : 'Draft',
    'concurrencyVersion': 9, 'generatedByUserId': id, 'generatedAt': ts, 'createdAt': ts,
    if (submitted) 'submittedByUserId': id, if (submitted) 'submittedAt': ts,
  };
  final lifecycle = <String,dynamic>{
    'lotStatus': submitted ? 'PendingApproval' : 'Allocating',
    'assignmentStatus': submitted ? 'SummarySubmitted' : 'InProgress',
    'lotConcurrencyVersion': 3, 'assignmentConcurrencyVersion': 7,
    'stockedAt': ts, 'closedAt': null,
  };
  return {...source, ...lifecycle, 'hasSummary': true, 'historyCount': 1,
    'currentSummaryMetadata': metadata,
    'validity': {'status': valid ? 'Valid' : 'Stale', 'isValid': valid,
      'isStale': !valid, 'requiresRegeneration': !valid, 'evaluatedAt': ts, 'findings': []},
    'summary': {...source, ...lifecycle, ...metadata, 'id': sid, 'registeredCount': 1,
      'boxCount': 1, 'totalInitialWeightGram': 100, 'sourceFingerprint': 'test-fingerprint',
      'isStale': !valid, 'summaryConcurrencyVersion': 9,
      'snapshot': {'schemaVersion': 1, 'distinctInitialBoxCount': 1,
        'source': {...source, 'crabs': [{'crabId': id, 'initialAllocationId': id, 'initialBoxId': id,
          'initialMeasurementId': id, 'crabCode': 'C1', 'qrCode': 'QR-C1',
          'initialGender': 'Unknown', 'registeredAt': ts, 'registrationDataVersion': 1,
          'initialWeightGram': 100, 'initialCarapaceWidthMm': 50, 'initialCarapaceLengthMm': 60}]},
        'measurements': {'totalInitialWeightGram': 100, 'averageInitialWeightGram': 100,
          'minimumInitialWeightGram': 100, 'maximumInitialWeightGram': 100,
          'averageInitialCarapaceWidthMm': 50, 'averageInitialCarapaceLengthMm': 60},
        'genderDistribution': [], 'crabTypeDistribution': [], 'initialConditionDistribution': []},
    },
  };
}
CrabLotStockingSummaryReviewDto parse(Map<String,dynamic> j) =>
    CrabLotStockingSummaryReviewDto.fromJson(j);
Map<String,dynamic> result(String status, String lot, String assignment) => {
  'crabLotId': id, 'stockingAssignmentId': id, 'summaryId': sid, 'revision': 1,
  'summaryStatus': status, 'lotStatus': lot, 'assignmentStatus': assignment,
  'submittedByUserId': id, 'submittedAt': ts, 'stockedAt': ts, 'closedAt': null,
  'lotConcurrencyVersion': 4, 'assignmentConcurrencyVersion': 8,
  'summaryConcurrencyVersion': 10, 'updatedAt': reviewedTs,
};

void main() {
  test('CT09-01 submission request requires canonical draft readiness and versions', () {
    expect(SubmitStockingSummaryRequest.fromReview(parse(fixture())).toJson(),
      {'expectedLotVersion': 3, 'expectedAssignmentVersion': 7, 'expectedSummaryVersion': 9});
    expect(() => SubmitStockingSummaryRequest.fromReview(parse(fixture(valid: false))), throwsStateError);
    expect(() => SubmitStockingSummaryRequest.fromReview(parse(fixture(submitted: true))), throwsStateError);
    final incomplete = fixture()..['remainingQuantity'] = 1;
    expect(() => SubmitStockingSummaryRequest.fromReview(parse(incomplete)), throwsStateError);
  });
  test('CT09-02 submission result enforces identity, transition and versions', () {
    final r = parse(fixture());
    final j = result('Submitted', 'PendingApproval', 'SummarySubmitted');
    final verified = StockingSubmissionResult.verify(j, r);
    expect(verified.summaryId, sid);
    expect(verified.summaryVersion, 10);
    for (final bad in <Map<String,dynamic>>[
      {'summaryId': manager}, {'lotStatus': 'Completed'}, {'summaryConcurrencyVersion': 9},
      {'stockedAt': reviewedTs}, {'closedAt': reviewedTs}, {'reviewedByUserId': manager},
    ]) {
      expect(() => StockingSubmissionResult.verify({...j, ...bad}, r), throwsFormatException);
    }
  });
  test('CT09-03 resubmission binds new draft rather than rejected revision', () {
    final j = fixture();
    final meta = Map<String,dynamic>.from(j['currentSummaryMetadata'] as Map);
    j['latestRejectedSummaryMetadata'] = {...meta, 'status': 'Rejected', 'submittedByUserId': id,
      'submittedAt': ts, 'reviewedByUserId': manager, 'reviewedAt': reviewedTs, 'reviewNotes': 'revise'};
    j['currentSummaryMetadata'] = {...meta, 'summaryId': manager, 'revision': 2, 'concurrencyVersion': 1};
    j['summary'] = {...(j['summary'] as Map<String,dynamic>), 'id': manager, 'revision': 2,
      'summaryConcurrencyVersion': 1};
    j['historyCount'] = 2;
    final r = parse(j);
    expect(r.latestRejectedSummaryMetadata!.summaryId, sid);
    expect(SubmitStockingSummaryRequest.fromReview(r).toJson()['expectedSummaryVersion'], 1);
    expect(() => StockingSubmissionResult.verify(result('Submitted', 'PendingApproval', 'SummarySubmitted'), r), throwsFormatException);
  });
}
