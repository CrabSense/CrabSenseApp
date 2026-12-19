// ignore_for_file: lines_longer_than_80_chars

import '../operation_outbox.dart';

import 'package:drift/drift.dart';

import '../../../../core/database/database.dart' as db;
import '../../../../core/errors/exceptions.dart';
import '../../domain/entities/operation_log.dart';
import '../../domain/entities/operation_type.dart';
import '../models/operation_log_model.dart';

/// Contract for operation log cache operations on the local database.
///
/// All reads and writes go through the Drift SQLite database.
/// The offline-first strategy requires every create/update to persist
/// locally first with [isDirty] = true, then be synced to the server.
///
/// Throws [CacheException] on any storage failure.
///
/// Requirements: 10.1-10.10
abstract class OperationLocalDataSource {
  /// Returns cached operation logs for a specific box.
  ///
  /// Results are sorted by timestamp descending (newest first).
  /// Supports optional date-range and type filtering (Requirement 10.8).
  ///
  /// Requirements: 10.4, 10.7, 10.8
  Future<List<OperationLogModel>> getCachedOperationLogs(
    String boxId, {
    DateTime? startDate,
    DateTime? endDate,
    OperationType? type,
    int page = 1,
    int pageSize = 50,
  });

  /// Returns all cached operation logs regardless of box, paginated and
  /// sorted by timestamp descending (newest first).
  ///
  /// Used by the operation history screen to show every log recorded on
  /// this device (offline-first: every created log lands here first).
  Future<List<OperationLogModel>> getAllCachedOperationLogs({
    int page = 1,
    int pageSize = 50,
  });

  /// Returns a single cached operation log by ID, or null if not found.
  ///
  /// Requirements: 10.9
  Future<OperationLogModel?> getCachedOperationLogById(String id);

  /// Persists a batch of remote operation logs to the local database.
  ///
  /// Uses insert-or-replace semantics so existing rows are updated.
  /// Sets [isDirty] = false and records [syncedAt] for all cached rows.
  ///
  /// Requirements: 10.7
  Future<void> cacheOperationLogs(List<OperationLog> logs);

  OperationOutbox get outbox;

  /// Removes cached operation logs that belong to the current session.
  /// Dirty records are retained by default so an offline change is not lost.
  Future<void> clearCachedOperationLogs({bool includeDirty = false});

  /// Returns all locally created or modified logs not yet synced.
  ///
  /// Used by the sync service to identify pending uploads (Req 10.6).
  ///
  /// Requirements: 10.6, 10.7
  Future<List<OperationLogModel>> getUnsyncedOperationLogs();
}

/// Drift-based implementation of [OperationLocalDataSource].
class OperationLocalDataSourceImpl implements OperationLocalDataSource {
  OperationLocalDataSourceImpl({required this.database, required this.outbox});
  final db.AppDatabase database;
  @override
  final OperationOutbox outbox;

  // ──────────────────────────────────────────────────────────────────────────
  // OperationLocalDataSource implementation
  // ──────────────────────────────────────────────────────────────────────────

  @override
  Future<List<OperationLogModel>> getCachedOperationLogs(
    String boxId, {
    DateTime? startDate,
    DateTime? endDate,
    OperationType? type,
    int page = 1,
    int pageSize = 50,
  }) async {
    try {
      final access = await outbox.scope();
      final offset = (page - 1) * pageSize;

      final query = database.select(database.operationLogs)
        ..where(
          (t) =>
              t.operatorId.equals(access.owner) &
              _buildWhereExpression(t, boxId, startDate, endDate, type),
        )
        ..orderBy([
          (t) => OrderingTerm(expression: t.timestamp, mode: OrderingMode.desc),
        ]);

      final rows = await query.get();
      return rows
          .map(OperationLogModel.fromDrift)
          .where((log) => access.allows(log.operatorId, log.boxIds))
          .skip(offset)
          .take(pageSize)
          .toList(growable: false);
    } on Exception catch (e) {
      throw CacheException(
        message: 'Failed to read cached operation logs: $e',
        code: 'CACHE_READ_ERROR',
      );
    }
  }

  @override
  Future<List<OperationLogModel>> getAllCachedOperationLogs({
    int page = 1,
    int pageSize = 50,
  }) async {
    try {
      final access = await outbox.scope();
      final offset = (page - 1) * pageSize;

      final query = database.select(database.operationLogs)
        ..where((t) => t.operatorId.equals(access.owner))
        ..orderBy([
          (t) => OrderingTerm(expression: t.timestamp, mode: OrderingMode.desc),
        ]);

      final rows = await query.get();
      return rows
          .map(OperationLogModel.fromDrift)
          .where((log) => access.allows(log.operatorId, log.boxIds))
          .skip(offset)
          .take(pageSize)
          .toList(growable: false);
    } on Exception catch (e) {
      throw CacheException(
        message: 'Failed to read all cached operation logs: $e',
        code: 'CACHE_READ_ERROR',
      );
    }
  }

  @override
  Future<OperationLogModel?> getCachedOperationLogById(String id) async {
    try {
      final access = await outbox.scope();
      final query = database.select(database.operationLogs)
        ..where((t) => t.id.equals(id) & t.operatorId.equals(access.owner))
        ..limit(1);

      final rows = await query.get();
      if (rows.isEmpty) return null;
      final log = OperationLogModel.fromDrift(rows.first);
      return access.allows(log.operatorId, log.boxIds) ? log : null;
    } on Exception catch (e) {
      throw CacheException(
        message: 'Failed to read cached operation log $id: $e',
        code: 'CACHE_READ_ERROR',
      );
    }
  }

  @override
  Future<void> cacheOperationLogs(List<OperationLog> logs) async {
    try {
      await database.transaction(() async {
        final now = DateTime.now();
        for (final log in logs) {
          final existing =
              await (database.select(database.operationLogs)
                    ..where((t) => t.id.equals(log.id))
                    ..limit(1))
                  .getSingleOrNull();
          if (existing?.isDirty == true) {
            // A server refresh must not overwrite a local edit waiting for
            // upload. The sync pass reconciles it after the server accepts it.
            continue;
          }
          // Mark as clean since these come directly from the server.
          final model = OperationLogModel.fromEntity(
            log,
            isDirty: false,
            syncedAt: now,
          );
          final companion = model.toDriftCompanion();
          await database
              .into(database.operationLogs)
              .insertOnConflictUpdate(companion);
        }
      });
    } on Exception catch (e) {
      throw CacheException(
        message: 'Failed to cache operation logs: $e',
        code: 'CACHE_WRITE_ERROR',
      );
    }
  }

  @override
  Future<void> clearCachedOperationLogs({bool includeDirty = false}) async {
    try {
      final owner = (await outbox.scope()).owner;
      if (owner.isEmpty) return;
      final query = database.delete(database.operationLogs)
        ..where((t) => t.operatorId.equals(owner));
      if (!includeDirty) {
        query.where((t) => t.isDirty.equals(false));
      }
      await query.go();
    } on Exception catch (e) {
      throw CacheException(
        message: 'Failed to clear cached operation logs: $e',
        code: 'CACHE_DELETE_ERROR',
      );
    }
  }

  @override
  Future<List<OperationLogModel>> getUnsyncedOperationLogs() async {
    try {
      final access = await outbox.scope();
      final query = database.select(database.operationLogs)
        ..where(
          (t) => t.isDirty.equals(true) & t.operatorId.equals(access.owner),
        )
        ..orderBy([
          (t) => OrderingTerm(expression: t.timestamp, mode: OrderingMode.asc),
        ]);

      final rows = await query.get();
      return rows
          .map(OperationLogModel.fromDrift)
          .where((log) => access.allows(log.operatorId, log.boxIds))
          .toList(growable: false);
    } on Exception catch (e) {
      throw CacheException(
        message: 'Failed to read unsynced operation logs: $e',
        code: 'CACHE_READ_ERROR',
      );
    }
  }

  Expression<bool> _buildWhereExpression(
    db.$OperationLogsTable t,
    String boxId,
    DateTime? startDate,
    DateTime? endDate,
    OperationType? type,
  ) {
    // Filter by box ID: the JSON array contains the quoted string.
    Expression<bool> expr = t.boxIds.like('%"$boxId"%');

    if (startDate != null) {
      expr = expr & t.timestamp.isBiggerOrEqualValue(startDate);
    }
    if (endDate != null) {
      expr = expr & t.timestamp.isSmallerOrEqualValue(endDate);
    }
    if (type != null) {
      expr = expr & t.type.equals(type.name);
    }

    return expr;
  }
}
