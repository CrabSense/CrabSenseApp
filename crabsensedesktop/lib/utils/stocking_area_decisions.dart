/// Resolves the approved quantity without replacing the original plan.
class StockingAreaDecisions {
  StockingAreaDecisions.fromRows(List<Map<String, dynamic>> rows,
      {Iterable<String>? expectedAreas})
      : _expected = expectedAreas?.map((id) => id.toLowerCase()).toSet() {
    for (final row in rows) {
      final id = row['farmingAreaId'];
      if (id is! String || id.isEmpty || _rows.containsKey(id.toLowerCase())) {
        throw const FormatException('Dữ liệu kiểm tra theo khu không hợp lệ.');
      }
      _rows[id.toLowerCase()] = row;
    }
  }

  final Set<String>? _expected;
  final Map<String, Map<String, dynamic>> _rows = {};
  bool get hasInspections => _rows.isNotEmpty;
  bool get hasRecordedDecision =>
      _rows.values.any((row) => row['disposition'] != null);
  bool get allDecided =>
      (_expected == null ||
          (_expected.length == _rows.length &&
              _expected.every(_rows.containsKey))) &&
      _rows.values.every((r) =>
          r['status'] == 'Accepted' &&
          r['disposition'] is String &&
          r['acceptedLiveQuantity'] is int &&
          (r['acceptedLiveQuantity'] as int) >= 0 &&
          (r['disposition'] == 'RejectArea' || r['disposition'] == 'RejectLot'
              ? r['acceptedLiveQuantity'] == 0
              : const ['Accepted', 'Accept', 'Partial']
                  .contains(r['disposition'])));
  Map<String, dynamic>? forArea(String area) => _rows[area.toLowerCase()];

  int target(String area, int originalPlan) {
    if (!hasInspections) return originalPlan;
    if (!allDecided) return 0;
    return forArea(area)?['acceptedLiveQuantity'] as int? ?? 0;
  }

  String? label(String area) {
    final row = forArea(area);
    if (row == null) return null;
    return switch (row['disposition']) {
      'RejectArea' => 'Không tiếp nhận cua ở khu này',
      'RejectLot' => 'Từ chối toàn lô',
      'Partial' => 'Tiếp nhận một phần',
      'Accepted' || 'Accept' => 'Tiếp nhận',
      _ => 'Chờ chốt kiểm tra',
    };
  }
}
