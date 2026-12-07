import 'package:flutter_test/flutter_test.dart';
import 'package:crabsensemobile/features/crab_lot_stocking/domain/models/crab_lot_stocking_summary_models.dart';

const id = '11111111-1111-4111-8111-111111111111';
const sid = '22222222-2222-4222-8222-222222222222';
const ts = '2026-12-07T00:00:00Z';
Map<String, dynamic> metadata({String status = 'Draft'}) => {
  'summaryId': sid, 'revision': 1, 'status': status,
  'concurrencyVersion': 9, 'generatedByUserId': id,
  'generatedAt': ts, 'createdAt': ts,
};
Map<String, dynamic> contextJson() => {
  'crabLotId': id, 'stockingAssignmentId': id, 'inspectionReportId': id,
  'farmingAreaId': id, 'responsibleManagerId': id, 'assignedStaffUserId': id,
  'targetQuantity': 6, 'registeredQuantity': 6, 'remainingQuantity': 0,
  'hasSummary': false, 'summary': null, 'lotStatus': 'Allocating',
  'assignmentStatus': 'InProgress', 'stockedAt': ts, 'closedAt': null,
  'lotConcurrencyVersion': 3, 'assignmentConcurrencyVersion': 7,
  'historyCount': 0,
  'validity': {'status': 'Missing', 'isValid': false, 'isStale': false,
    'requiresRegeneration': false, 'evaluatedAt': ts,
    'findings': [{'code': 'Missing', 'message': 'Summary missing'}]},
};
CrabLotStockingSummaryReviewDto parse(Map<String,dynamic> j) =>
    CrabLotStockingSummaryReviewDto.fromJson(j);
void main() {
  test('CT08-01 generate uses canonical versions and rejects incomplete registration', () {
    final j = contextJson();
    final r = parse(j);
    expect(GenerateCrabLotStockingSummaryRequest.fromReview(r, notes: 'review').toJson(), {
      'expectedLotVersion': 3, 'expectedAssignmentVersion': 7,
      'expectedSummaryVersion': null, 'notes': 'review',
    });
    j['registeredQuantity'] = 5; j['remainingQuantity'] = 1;
    expect(() => GenerateCrabLotStockingSummaryRequest.fromReview(parse(j)), throwsStateError);
  });
  test('CT08-02 regenerate uses draft metadata and rejects historical revision', () {
    final j = contextJson();
    j['hasSummary'] = true;
    j['historyCount'] = 1;
    j['currentSummaryMetadata'] = metadata();
    final r = parse(j);
    expect(r.currentSummaryMetadata!.summaryId, sid);
    expect(r.currentSummaryMetadata!.revision, 1);
    expect(GenerateCrabLotStockingSummaryRequest.fromReview(r).toJson()['expectedSummaryVersion'], 9);
    j['currentSummaryMetadata'] = metadata(status: 'Submitted');
    expect(() => GenerateCrabLotStockingSummaryRequest.fromReview(parse(j)), throwsStateError);
    expect(() => GenerateCrabLotStockingSummaryRequest.fromReview(r, notes: List.filled(2001, 'x').join()), throwsArgumentError);
  });
  test('CT08-03 strict concurrency and STEP09 boundary', () {
    final j = contextJson();
    j['assignmentConcurrencyVersion'] = 9007199254740991 + 1;
    expect(() => parse(j), throwsFormatException);
    j['assignmentConcurrencyVersion'] = 7;
    j['lotConcurrencyVersion'] = -1;
    expect(() => parse(j), throwsFormatException);
    j['lotConcurrencyVersion'] = 3;
    j['lotStatus'] = 'PendingApproval';
    j['assignmentStatus'] = 'SummarySubmitted';
    expect(() => GenerateCrabLotStockingSummaryRequest.fromReview(parse(j)), throwsStateError);
  });
  test('CT08-04 readiness is server supplied and history collections immutable', () {
    final j = contextJson();
    final r = parse(j);
    expect(r.remainingQuantity, 0);
    expect(r.validity.isValid, false);
    expect(r.validity.findings.single.code, 'Missing');
    expect(() => r.validity.findings.clear(), throwsUnsupportedError);
    final h = CrabLotStockingSummaryHistoryDto.fromJson({
      ...j, 'currentSummaryId': sid, 'historyCount': 1,
      'revisions': [metadata()],
    });
    expect(h.revisions.single.summaryId, sid);
    expect(() => h.revisions.clear(), throwsUnsupportedError);
  });
}
