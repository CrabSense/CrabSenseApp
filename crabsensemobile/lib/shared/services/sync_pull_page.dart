import 'sync_queue_item.dart';

typedef PullRow = ({
  SyncEntityType type,
  String id,
  Map<String, dynamic> data,
  DateTime updatedAt,
});

class SyncPullPage {
  SyncPullPage(this.until, this.next, this.rows);
  final DateTime until;
  final String? next;
  final List<PullRow> rows;

  static DateTime _time(Object? value) {
    final time = value is String ? DateTime.tryParse(value) : null;
    if (time == null || !time.isUtc) {
      throw const FormatException('Missing UTC sync time');
    }
    return time;
  }

  factory SyncPullPage.parse(Map<String, dynamic> body, List<String> areas) {
    final until = _time(body['syncUntil']);
    final more = body['hasMore'];
    final changes = body['changes'];
    final cursor = body['nextCursor'];
    if (body['success'] == false ||
        more is! bool ||
        changes is! Map ||
        (more && (cursor is! String || cursor.trim().isEmpty)) ||
        (body['farmingAreaId'] != null &&
            !areas.contains(body['farmingAreaId']))) {
      throw const FormatException('Invalid sync page');
    }
    final rows = <PullRow>[];
    for (final type in [SyncEntityType.box, SyncEntityType.crab]) {
      final items = changes[type.code];
      if (items is! List) {
        throw FormatException('Missing ${type.code} list');
      }
      for (final item in items) {
        if (item is! Map<String, dynamic>) {
          throw const FormatException('Invalid sync row');
        }
        final id = item['id'];
        final at = _time(item['updatedAt']);
        if (id is! String ||
            id.trim().isEmpty ||
            at.isAfter(until) ||
            !areas.contains(item['farmingAreaId'])) {
          throw const FormatException('Invalid sync id or time');
        }
        if (type == SyncEntityType.box) {
          final occupied = item['isOccupied'];
          if (occupied is! bool ||
              (item['currentCrabCount'] != null &&
                  item['currentCrabCount'] != (occupied ? 1 : 0)) ||
              (item['capacity'] != null && item['capacity'] != 1)) {
            throw const FormatException('Invalid box scope or occupancy');
          }
        } else if (item['boxId'] is! String ||
            (item['boxId'] as String).trim().isEmpty) {
          throw const FormatException('Crab without box');
        }
        rows.add((type: type, id: id, data: item, updatedAt: at));
      }
    }
    if (more && rows.isEmpty) {
      throw const FormatException('Empty non-terminal sync page');
    }
    return SyncPullPage(until, more ? cursor as String : null, rows);
  }
}
