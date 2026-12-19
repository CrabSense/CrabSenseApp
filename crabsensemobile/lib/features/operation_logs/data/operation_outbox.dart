import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/database.dart' as db;
import '../../../core/errors/exceptions.dart';
import '../../../shared/services/sync_queue_item.dart';
import 'datasources/operation_remote_data_source.dart';
import 'models/operation_log_model.dart';

typedef OperationAccess = ({String owner, List<String> areas});

class OperationScope {
  const OperationScope(this.owner, this.boxes, [this.aliases = const {}]);
  final Map<String, String> aliases;
  final String owner;
  final Set<String> boxes;

  bool allows(String operatorId, Iterable<Object?> ids) =>
      owner.isNotEmpty &&
      owner == operatorId &&
      ids.isNotEmpty &&
      ids.every(boxes.contains);

  bool permits(SyncQueueItem item) {
    final ids = item.payload['boxIds'];
    return item.payload['operatorId'] == owner &&
        item.payload['id'] == item.entityId &&
        ids is List &&
        allows(owner, ids);
  }
}

class OperationOutbox {
  OperationOutbox(this.database, this.readAccess);
  final db.AppDatabase database;
  final Future<OperationAccess?> Function() readAccess;
  static const create = 'create_operation_log';
  static const update = 'update_operation_log';
  static const kinds = [create, update];
  static const _uuid = Uuid();
  static bool handles(SyncQueueItem item) => kinds.contains(item.operationType);

  Future<OperationScope> scope() async {
    final access = await readAccess();
    if (access == null || access.owner.isEmpty || access.areas.isEmpty) {
      return const OperationScope('', {});
    }
    final boxes =
        await (database.select(database.boxes)..where(
              (b) =>
                  b.farmId.isIn(access.areas.where((area) => area.isNotEmpty)),
            ))
            .get();
    final aliases = <String, String>{};
    for (final b in boxes) {
      final code = b.qrCode.trim().toLowerCase();
      if (code.isNotEmpty)
        aliases[code] = aliases.containsKey(code) ? '' : b.id;
    }
    return OperationScope(
      access.owner,
      boxes.map((b) => b.id).toSet(),
      aliases,
    );
  }

  Future<bool> stillSignedIn(OperationAccess? previous) async {
    final current = await readAccess();
    return previous != null &&
        current != null &&
        previous.owner == current.owner &&
        previous.areas.toSet().containsAll(current.areas) &&
        current.areas.toSet().containsAll(previous.areas);
  }

  Future<List<SyncQueueItem>> visible(List<SyncQueueItem> items) async {
    if (!items.any(handles)) return items;
    final access = await scope();
    return items.where((i) => !handles(i) || access.permits(i)).toList();
  }

  Future<SyncQueueItem> stage(
    OperationLogModel input, {
    required bool creating,
  }) async {
    final access = await scope();
    final ids = input.boxIds
        .map((raw) {
          final id = raw.trim();
          return access.boxes.contains(id)
              ? id
              : access.aliases[id.toLowerCase()] ?? id;
        })
        .toSet()
        .toList();
    final log = input.copyWith(boxIds: ids);
    if (!access.allows(log.operatorId, log.boxIds)) {
      throw const CacheException(
        message:
            'Kiểm tra tài khoản và tải lại danh sách hộp thuộc khu được phân công.',
      );
    }
    return database.transaction(() async {
      final old = await (database.select(
        database.operationLogs,
      )..where((t) => t.id.equals(log.id))).getSingleOrNull();
      if (old != null &&
          (old.operatorId != access.owner || creating && !old.isDirty)) {
        throw const CacheException(message: 'Không thể ghi đè phiếu đã lưu.');
      }
      final prior =
          await (database.select(database.syncQueue)..where(
                (t) => t.entityId.equals(log.id) & t.operationType.isIn(kinds),
              ))
              .get();
      if (prior.any(
        (row) =>
            !access.permits(SyncQueueItem.fromDrift(row)) ||
            row.status == 'processing' && !expired(row.lastAttemptAt),
      )) {
        throw const CacheException(
          message: 'Phiếu đang đồng bộ hoặc nằm ngoài phạm vi được phép.',
        );
      }
      final isCreate =
          creating || prior.any((row) => row.operationType == create);
      final id = _uuid.v4();
      final now = DateTime.now().toUtc();
      final payload = {
        ...log.toJson(),
        'clientUpdatedAt': now.toIso8601String(),
      };
      await database
          .into(database.operationLogs)
          .insertOnConflictUpdate(
            log.copyWith(isDirty: true).toDriftCompanion(),
          );
      await (database.delete(
        database.syncQueue,
      )..where((t) => t.id.isIn(prior.map((r) => r.id)))).go();
      await database
          .into(database.syncQueue)
          .insert(
            db.SyncQueueCompanion.insert(
              id: id,
              entityId: log.id,
              operationType: isCreate ? create : update,
              entityType: 'operation_log',
              payload: jsonEncode(payload),
              createdAt: now,
            ),
          );
      return SyncQueueItem.fromDrift(
        await (database.select(
          database.syncQueue,
        )..where((t) => t.id.equals(id))).getSingle(),
      );
    });
  }

  static bool expired(DateTime? last) =>
      last == null ||
      last.isBefore(DateTime.now().subtract(const Duration(minutes: 15)));

  Future<bool> claim(SyncQueueItem item) async {
    if (!(await scope()).permits(item)) return false;
    final now = DateTime.now();
    final count =
        await (database.update(database.syncQueue)..where(
              (t) =>
                  t.id.equals(item.id) &
                  t.payload.equals(jsonEncode(item.payload)) &
                  (t.status.isIn(['pending', 'failed']) |
                      (t.status.equals('processing') &
                          (t.lastAttemptAt.isNull() |
                              t.lastAttemptAt.isSmallerThanValue(
                                now.subtract(const Duration(minutes: 15)),
                              )))),
            ))
            .write(
              db.SyncQueueCompanion(
                status: const Value('processing'),
                lastAttemptAt: Value(now),
              ),
            );
    return count == 1;
  }

  Future<SyncQueueItem> prepare(
    SyncQueueItem item,
    OperationRemoteDataSource remote,
  ) async {
    if (!(await scope()).permits(item))
      throw const CacheException(message: 'Phiên làm việc đã thay đổi.');
    final log = OperationLogModel.fromJson(item.payload);
    final urls = await remote.uploadOperationPhotos(log.photoUrls, log.boxIds);
    final prepared = item.copyWith(
      payload: {...item.payload, 'photoUrls': urls},
    );
    if (!(await scope()).permits(prepared))
      throw const CacheException(message: 'Phiên làm việc đã thay đổi.');
    await database.transaction(() async {
      final count =
          await (database.update(database.syncQueue)..where(
                (t) => t.id.equals(item.id) & t.status.equals('processing'),
              ))
              .write(
                db.SyncQueueCompanion(
                  payload: Value(jsonEncode(prepared.payload)),
                ),
              );
      if (count != 1) throw const CacheException(message: 'Phiếu đã thay đổi.');
      await (database.update(database.operationLogs)..where(
            (t) =>
                t.id.equals(item.entityId) &
                t.operatorId.equals(log.operatorId) &
                t.isDirty.equals(true),
          ))
          .write(db.OperationLogsCompanion(photoUrls: Value(jsonEncode(urls))));
    });
    return prepared;
  }

  Future<void> defer(
    SyncQueueItem item,
    String reason, {
    bool rejected = false,
  }) async {
    await (database.update(
      database.syncQueue,
    )..where((t) => t.id.equals(item.id))).write(
      db.SyncQueueCompanion(
        status: Value(rejected ? 'rejected' : 'failed'),
        retryCount: Value(item.retryCount + 1),
        errorMessage: Value(reason),
        lastAttemptAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> complete(SyncQueueItem item, {OperationLogModel? server}) async {
    if (server != null &&
        (server.id != item.entityId ||
            server.operatorId != item.payload['operatorId'])) {
      throw const ParseException(
        message: 'Máy chủ trả về sai mã phiếu hoặc người ghi.',
      );
    }
    await database.transaction(() async {
      final removed =
          await (database.delete(database.syncQueue)..where(
                (t) =>
                    t.id.equals(item.id) &
                    t.status.equals('processing') &
                    t.payload.equals(jsonEncode(item.payload)),
              ))
              .go();
      if (removed != 1) return;
      final remaining =
          await (database.select(database.syncQueue)
                ..where(
                  (t) =>
                      t.entityId.equals(item.entityId) &
                      t.operationType.isIn(kinds),
                )
                ..limit(1))
              .get();
      if (remaining.isNotEmpty) return;
      final now = DateTime.now();
      await (database.update(database.operationLogs)..where(
            (t) =>
                t.id.equals(item.entityId) &
                t.operatorId.equals(item.payload['operatorId'] as String) &
                t.isDirty.equals(true),
          ))
          .write(
            server
                    ?.copyWith(isDirty: false, syncedAt: now)
                    .toDriftCompanion() ??
                db.OperationLogsCompanion(
                  isDirty: const Value(false),
                  syncedAt: Value(now),
                ),
          );
    });
  }

  Future<void> acknowledge(
    SyncQueueItem item,
    Map<String, dynamic> result,
  ) async {
    bool contains(String key) =>
        result[key] is List && (result[key] as List).contains(item.id);
    if (contains('failedItemIds') || contains('conflictItemIds')) {
      await defer(
        item,
        'Máy chủ từ chối phiếu. Kiểm tra dữ liệu trước khi gửi lại.',
        rejected: true,
      );
    } else if (contains('processedItemIds') && result['success'] != false) {
      await complete(item);
    } else {
      await defer(item, 'Chưa nhận xác nhận ghi phiếu.');
    }
  }

  Future<Map<String, String>> statuses() async {
    final access = await scope();
    final rows = await (database.select(
      database.syncQueue,
    )..where((t) => t.operationType.isIn(kinds))).get();
    return {
      for (final row in rows)
        if (access.permits(SyncQueueItem.fromDrift(row)))
          row.entityId: row.status == 'rejected'
              ? row.errorMessage ?? 'Bị từ chối'
              : row.status == 'processing'
              ? 'Đang gửi'
              : 'Chờ đồng bộ',
    };
  }
}
