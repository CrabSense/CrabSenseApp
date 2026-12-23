import '../models/crab_lot_inspection_models.dart';
import 'stocking_area_decisions.dart';

/// Whole-lot inspection totals. Missing or incomplete reports remain unknown.
class LotInspectionStatistics {
  const LotInspectionStatistics({this.received, this.dead, this.eligible});
  final int? received;
  final int? dead;
  final int? eligible;

  int? get liveNotAccepted {
    final r = received, d = dead, e = eligible;
    if (r == null || d == null || e == null || d > r || e > r - d) return null;
    return r - d - e;
  }

  factory LotInspectionStatistics.fromReports({
    required List<Map<String, dynamic>>? rows,
    required List<String> areaIds,
    CrabLotInspectionReport? legacyReport,
  }) {
    if (rows == null) return const LotInspectionStatistics();
    if (rows.isEmpty) {
      if (legacyReport == null) return const LotInspectionStatistics();
      return LotInspectionStatistics(
        received: legacyReport.actualQuantity,
        dead: legacyReport.actualDeadOnArrival,
        eligible: legacyReport.isAccepted
            ? (legacyReport.result == CrabLotInspectionResult.good
                ? legacyReport.actualLiveQuantity
                : 0)
            : null,
      );
    }
    final expected = areaIds.map((id) => id.toLowerCase()).toSet();
    final byArea = <String, Map<String, dynamic>>{};
    if (expected.isEmpty || expected.length != areaIds.length) {
      return const LotInspectionStatistics();
    }
    for (final row in rows) {
      final id = row['farmingAreaId'];
      if (id is! String ||
          !expected.contains(id.toLowerCase()) ||
          byArea.containsKey(id.toLowerCase())) {
        return const LotInspectionStatistics();
      }
      byArea[id.toLowerCase()] = row;
    }
    if (byArea.length != expected.length)
      return const LotInspectionStatistics();
    var received = 0, dead = 0;
    for (final row in byArea.values) {
      final r = row['actualQuantity'], d = row['deadQuantity'];
      if (!const ['Submitted', 'Accepted'].contains(row['status']) ||
          r is! int ||
          d is! int ||
          r <= 0 ||
          d < 0 ||
          d > r) {
        return const LotInspectionStatistics();
      }
      received += r;
      dead += d;
    }
    int? eligible;
    final decisions =
        StockingAreaDecisions.fromRows(rows, expectedAreas: areaIds);
    if (decisions.allDecided &&
        byArea.values.every((row) =>
            (row['acceptedLiveQuantity'] as int) <=
            (row['actualQuantity'] as int) - (row['deadQuantity'] as int))) {
      eligible = byArea.values.fold<int>(
          0, (sum, row) => sum + (row['acceptedLiveQuantity'] as int));
    }
    return LotInspectionStatistics(
        received: received, dead: dead, eligible: eligible);
  }
}
