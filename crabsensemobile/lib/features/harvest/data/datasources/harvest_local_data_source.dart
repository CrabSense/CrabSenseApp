// ignore_for_file: lines_longer_than_80_chars

import 'dart:math';

import 'package:drift/drift.dart';

import '../../../../core/database/database.dart' as db;
import '../../../../core/errors/exceptions.dart';
import '../../domain/entities/harvest.dart';
import '../models/harvest_model.dart';
import '../harvest_store.dart';

/// Contract for harvest record caching and local database operations.
///
/// All operations interact directly with the Drift SQLite database.
///
/// Throws [CacheException] on storage failure.
///
/// Requirements: 11.1-11.10
abstract class HarvestLocalDataSource {
  /// Returns cached harvest records with optional filters and pagination.
  ///
  /// Requirements: 11.9
  Future<List<HarvestModel>> getCachedHarvestHistory({
    String? farmId,
    String? boxId,
    DateTime? startDate,
    DateTime? endDate,
    QualityGrade? qualityGrade,
    int page = 1,
    int pageSize = 50,
  });

  /// Returns a single cached harvest record by ID, or null if not found.
  Future<HarvestModel?> getCachedHarvestById(String id);

  /// Persists a batch of remote harvest records locally.
  Future<void> cacheHarvests(List<Harvest> harvests);

  /// Caches a server-confirmed voucher.
  ///
  /// Requirements: 11.7, 11.8
  Future<HarvestModel> createLocalHarvest(HarvestModel model);

  /// Updates box inventory by reducing crab count (Requirement 11.4).
  Future<void> updateBoxCrabCountAfterHarvest({
    required String boxId,
    required int harvestedCount,
  });

  /// Calculates cumulative harvest metrics for a farm locally.
  ///
  /// Requirements: 11.10
  Future<HarvestSummaryModel> getLocalHarvestSummary({
    required String farmId,
    required DateTime startDate,
    required DateTime endDate,
  });
}

/// Drift-backed implementation of [HarvestLocalDataSource].
class HarvestLocalDataSourceImpl implements HarvestLocalDataSource {
  HarvestLocalDataSourceImpl({required this.database, required this.store});
  final HarvestStore store;

  final db.AppDatabase database;

  @override
  Future<List<HarvestModel>> getCachedHarvestHistory({
    String? farmId,
    String? boxId,
    DateTime? startDate,
    DateTime? endDate,
    QualityGrade? qualityGrade,
    int page = 1,
    int pageSize = 50,
  }) async {
    try {
      final offset = (page - 1) * pageSize;

      final rows = await store.cached(area: farmId);
      return rows
          .where(
            (r) =>
                (boxId == null || boxId.isEmpty || r.boxId == boxId) &&
                (startDate == null || !r.harvestDate.isBefore(startDate)) &&
                (endDate == null || r.harvestDate.isBefore(endDate)) &&
                (qualityGrade == null || qualityGrade == r.qualityGrade),
          )
          .skip(offset)
          .take(pageSize)
          .toList();
    } on Exception catch (e) {
      throw CacheException(
        message: 'Failed to read cached harvest history: $e',
        code: 'CACHE_READ_ERROR',
      );
    }
  }

  @override
  Future<HarvestModel?> getCachedHarvestById(String id) async {
    try {
      return (await store.cached(id: id)).firstOrNull;
    } on Exception catch (e) {
      throw CacheException(
        message: 'Failed to read cached harvest $id: $e',
        code: 'CACHE_READ_ERROR',
      );
    }
  }

  @override
  Future<void> cacheHarvests(List<Harvest> harvests) async {
    try {
      await store.save(
        harvests.map((r) => HarvestModel.fromEntity(r)).toList(),
      );
    } on Exception catch (e) {
      throw CacheException(
        message: 'Failed to cache harvest records: $e',
        code: 'CACHE_WRITE_ERROR',
      );
    }
  }

  @override
  Future<HarvestModel> createLocalHarvest(HarvestModel model) async {
    try {
      final existing = await store.cached(id: model.id);
      await database.transaction(() async {
        await store.save([model]);
        if (existing.isEmpty) {
          await updateBoxCrabCountAfterHarvest(
            boxId: model.boxId,
            harvestedCount: model.crabCount,
          );
        }
      });
      return model;
    } on Exception catch (e) {
      throw CacheException(
        message: 'Failed to create local harvest record: $e',
        code: 'CACHE_WRITE_ERROR',
      );
    }
  }

  @override
  Future<void> updateBoxCrabCountAfterHarvest({
    required String boxId,
    required int harvestedCount,
  }) async {
    try {
      final query = database.select(database.boxes)
        ..where((t) => t.id.equals(boxId));
      final rows = await query.get();

      if (rows.isNotEmpty) {
        final box = rows.first;
        final newCount = max(0, box.currentCrabCount - harvestedCount);
        final newStatus = newCount == 0 ? 'empty' : box.status;

        await (database.update(
          database.boxes,
        )..where((t) => t.id.equals(boxId))).write(
          db.BoxesCompanion(
            currentCrabCount: Value(newCount),
            status: Value(newStatus),
            isDirty: Value(box.isDirty),
          ),
        );
      }
    } on Exception catch (e) {
      throw CacheException(
        message: 'Failed to update box crab count for box $boxId: $e',
        code: 'CACHE_WRITE_ERROR',
      );
    }
  }

  @override
  Future<HarvestSummaryModel> getLocalHarvestSummary({
    required String farmId,
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    try {
      final rows = (await store.cached(area: farmId))
          .where(
            (r) =>
                !r.harvestDate.isBefore(startDate) &&
                r.harvestDate.isBefore(endDate),
          )
          .toList();

      double totalWeight = 0.0;
      int totalCrabCount = 0;
      final gradeBreakdown = <QualityGrade, double>{
        QualityGrade.gradeA: 0.0,
        QualityGrade.gradeB: 0.0,
        QualityGrade.gradeC: 0.0,
      };

      for (final row in rows) {
        totalWeight += row.totalWeight;
        totalCrabCount += row.crabCount;
        final grade = row.qualityGrade;
        gradeBreakdown[grade] =
            (gradeBreakdown[grade] ?? 0.0) + row.totalWeight;
      }

      return HarvestSummaryModel(
        farmId: farmId,
        startDate: startDate,
        endDate: endDate,
        totalWeight: totalWeight,
        totalCrabCount: totalCrabCount,
        totalHarvestsCount: rows.length,
        gradeBreakdown: gradeBreakdown,
      );
    } on Exception catch (e) {
      throw CacheException(
        message:
            'Failed to calculate local harvest summary for farm $farmId: $e',
        code: 'CACHE_READ_ERROR',
      );
    }
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Private helpers
  // ──────────────────────────────────────────────────────────────────────────
}
