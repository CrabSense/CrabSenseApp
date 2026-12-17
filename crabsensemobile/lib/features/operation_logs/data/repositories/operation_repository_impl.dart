// ignore_for_file: lines_longer_than_80_chars

import 'package:dartz/dartz.dart';
import 'package:logger/logger.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/errors/exceptions.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/network/network_info.dart';
import '../../domain/entities/operation_log.dart';
import '../../domain/entities/operation_type.dart';
import '../../domain/repositories/operation_repository.dart';
import '../datasources/operation_local_data_source.dart';
import '../datasources/operation_remote_data_source.dart';
import '../models/operation_log_model.dart';
import '../operation_outbox.dart';

/// Concrete implementation of [OperationRepository].
///
/// Follows an offline-first strategy:
/// - **Reads (online)**: fetch from remote, cache locally, return fresh data.
/// - **Reads (offline)**: return cached data; emit [NetworkFailure] when no
///   cached data exists.
/// - **Writes (online)**: save locally with isDirty=true, call remote,
///   mark as synced on success.
/// - **Writes (offline)**: save locally with isDirty=true, queue in
///   SyncQueue for deferred upload — returns QUEUED_OFFLINE so
///   the UI reflects the change immediately (Requirements 10.6-10.7).
///
/// The 24-hour edit window (Requirement 10.9) is enforced by checking
/// [OperationLog.isEditable] before calling remote or local updates.
///
/// All data-layer exceptions are mapped to domain [Failure] types:
/// - [ServerException]  → [ServerFailure]
/// - [NetworkException] → [NetworkFailure]
/// - [CacheException]   → [CacheFailure]
/// - [ParseException]   → [ParseFailure]
///
/// Requirements: 10.1-10.10
class OperationRepositoryImpl implements OperationRepository {
  const OperationRepositoryImpl({
    required this.remoteDataSource,
    required this.localDataSource,
    required this.networkInfo,
    required this.logger,
  });

  final OperationRemoteDataSource remoteDataSource;
  final OperationLocalDataSource localDataSource;
  final NetworkInfo networkInfo;
  final Logger logger;

  static const _uuid = Uuid();

  // ──────────────────────────────────────────────────────────────────────────
  // OperationRepository implementation
  // ──────────────────────────────────────────────────────────────────────────

  @override
  Future<Either<Failure, OperationLog>> createOperationLog(
    OperationLog log,
  ) async {
    // Requirements: 10.1, 10.3, 10.6, 10.7, 10.10

    // Assign a client-side UUID if the caller did not provide one.
    final logWithId = log.id.trim().isEmpty
        ? log.copyWith(id: _uuid.v4())
        : log;

    return _save(logWithId, creating: true);
  }

  @override
  Future<Either<Failure, List<OperationLog>>> getOperationHistory({
    required String boxId,
    DateTime? startDate,
    DateTime? endDate,
    OperationType? type,
    int page = 1,
    int pageSize = 50,
  }) async {
    // Requirements: 10.4, 10.7, 10.8
    if (await networkInfo.isConnected) {
      try {
        final before = await localDataSource.outbox.readAccess();
        if (before == null) return const Left(ServerFailure.unauthorized());
        final models = await remoteDataSource.getOperationHistory(
          boxId: boxId,
          page: page,
          limit: pageSize,
          startDate: startDate,
          endDate: endDate,
          type: type,
        );
        if (!await localDataSource.outbox.stillSignedIn(before)) {
          return const Left(ServerFailure.unauthorized());
        }
        await localDataSource.cacheOperationLogs(
          models.map((m) => m.toEntity()).toList(),
        );
        final dirty = (await localDataSource.getUnsyncedOperationLogs()).where(
          (log) =>
              log.boxIds.contains(boxId) &&
              (type == null || log.type == type) &&
              (startDate == null || !log.timestamp.isBefore(startDate)) &&
              (endDate == null || !log.timestamp.isAfter(endDate)),
        );
        return _merge(models, dirty, page);
      } on ServerException catch (e) {
        return Left(_mapServerException(e));
      } on CacheException catch (e) {
        return Left(CacheFailure(e.message, e.code));
      } on NetworkException {
        // Use only scoped records when the connection drops during a request.
      } on ParseException catch (e) {
        return Left(ParseFailure(e.message));
      }
    }

    // Offline — serve from cache (Requirement 10.7).
    logger.d(
      'OperationRepo: offline — serving cached history for boxId=$boxId',
    );
    return _getCachedHistory(
      boxId: boxId,
      startDate: startDate,
      endDate: endDate,
      type: type,
      page: page,
      pageSize: pageSize,
    );
  }

  @override
  Future<Either<Failure, List<OperationLog>>> getAllOperationLogs({
    int page = 1,
    int pageSize = 50,
  }) async {
    // Online: refresh the cache from the server first (best-effort — on any
    // remote error we still serve whatever is cached locally).
    if (await networkInfo.isConnected) {
      try {
        final before = await localDataSource.outbox.readAccess();
        if (before == null) return const Left(ServerFailure.unauthorized());
        final models = await remoteDataSource.getAllOperations(
          page: page,
          limit: pageSize,
        );
        if (!await localDataSource.outbox.stillSignedIn(before)) {
          return const Left(ServerFailure.unauthorized());
        }
        await localDataSource.cacheOperationLogs(
          models.map((m) => m.toEntity()).toList(),
        );
        final pending = await localDataSource.getUnsyncedOperationLogs();
        return _merge(models, pending, page);
      } on ServerException catch (e) {
        if (e.statusCode == 401 || e.statusCode == 403)
          return Left(_mapServerException(e));
        logger.w(
          'OperationRepo: remote getAllOperations failed — ${e.message}',
        );
      } on NetworkException catch (e) {
        logger.w(
          'OperationRepo: network error on getAllOperations — ${e.message}',
        );
      } on ParseException catch (e) {
        logger.w(
          'OperationRepo: parse error on getAllOperations — ${e.message}',
        );
      } on CacheException catch (e) {
        logger.w(
          'OperationRepo: failed to cache remote operations — ${e.message}',
        );
      }
    }

    // Always serve from the local cache so logs created offline and still
    // pending sync (isDirty) appear alongside server data.
    try {
      final cached = await localDataSource.getAllCachedOperationLogs(
        page: page,
        pageSize: pageSize,
      );
      return Right(cached.map((m) => m.toEntity()).toList());
    } on CacheException catch (e) {
      return Left(CacheFailure(e.message, e.code));
    }
  }

  @override
  Future<Either<Failure, OperationLog>> updateOperationLog(
    OperationLog log,
  ) async {
    // Requirements: 10.9

    // Enforce 24-hour editing window (Requirement 10.9).
    if (!log.isEditable) {
      return const Left(
        ValidationFailure(
          'Operation logs can only be edited within 24 hours of creation.',
          code: 'EDIT_WINDOW_EXPIRED',
        ),
      );
    }

    return _save(log, creating: false);
  }

  @override
  Future<Either<Failure, OperationLog>> getOperationById(String id) async {
    // Requirements: 10.8
    if (await networkInfo.isConnected) {
      try {
        // No dedicated single-item endpoint — fetch and filter locally.
        // This also refreshes the cached record.
        final cached = await localDataSource.getCachedOperationLogById(id);
        if (cached != null && !cached.isDirty) {
          return Right(cached.toEntity());
        }
      } on CacheException {
        // Fall through to remote if cache read fails.
      }
    }

    // Serve from cache (also handles offline case).
    try {
      final cached = await localDataSource.getCachedOperationLogById(id);
      if (cached == null) {
        return const Left(ServerFailure.notFound('Operation log'));
      }
      return Right(cached.toEntity());
    } on CacheException catch (e) {
      return Left(CacheFailure(e.message, e.code));
    }
  }

  Either<Failure, List<OperationLog>> _merge(
    List<OperationLogModel> models,
    Iterable<OperationLogModel> dirty,
    int page,
  ) {
    final merged = {for (final model in models) model.id: model.toEntity()};
    for (final model in dirty) {
      if (page == 1 || merged.containsKey(model.id)) {
        merged[model.id] = model.toEntity();
      }
    }
    return Right(
      merged.values.toList()
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp)),
    );
  }

  Future<Either<Failure, OperationLog>> _save(
    OperationLog log, {
    required bool creating,
  }) async {
    const queued = Left<Failure, OperationLog>(
      NetworkFailure(
        'Đã lưu trên thiết bị và đưa vào hàng đợi đồng bộ.',
        'QUEUED_OFFLINE',
      ),
    );
    final outbox = localDataSource.outbox;
    try {
      final item = await outbox.stage(
        OperationLogModel.fromEntity(log, isDirty: true),
        creating: creating,
      );
      if (!await networkInfo.isConnected || !await outbox.claim(item))
        return queued;
      try {
        final prepared = await outbox.prepare(item, remoteDataSource);
        final model = OperationLogModel.fromJson(prepared.payload);
        final response = item.operationType == OperationOutbox.create
            ? await remoteDataSource.createOperationLog(model)
            : await remoteDataSource.updateOperationLog(model.id, model);
        await outbox.complete(prepared, server: response);
        return Right(response.toEntity());
      } on NetworkException catch (e) {
        await outbox.defer(item, e.message);
        return queued;
      } on ServerException catch (e) {
        final status = e.statusCode ?? 0;
        final retry = status >= 500 || status == 408 || status == 429;
        await outbox.defer(item, e.message, rejected: !retry);
        if (retry) return queued;
        return Left(_mapServerException(e));
      } on Exception {
        await outbox.defer(item, 'Chưa xác nhận kết quả ghi phiếu.');
        return const Left(
          ParseFailure(
            'Chưa xác nhận kết quả ghi phiếu. Kiểm tra lịch sử đồng bộ.',
          ),
        );
      }
    } on CacheException catch (e) {
      return Left(CacheFailure(e.message, e.code));
    } on Exception catch (e) {
      logger.w('Operation queue write failed: $e');
      return const Left(
        CacheFailure(
          'Không thể xác nhận lưu phiếu. Kiểm tra lịch sử và thử lại.',
        ),
      );
    }
  }

  /// Reads cached operation history from the local data source.
  Future<Either<Failure, List<OperationLog>>> _getCachedHistory({
    required String boxId,
    DateTime? startDate,
    DateTime? endDate,
    OperationType? type,
    int page = 1,
    int pageSize = 50,
  }) async {
    try {
      final cached = await localDataSource.getCachedOperationLogs(
        boxId,
        startDate: startDate,
        endDate: endDate,
        type: type,
        page: page,
        pageSize: pageSize,
      );
      return Right(cached.map((m) => m.toEntity()).toList());
    } on CacheException catch (e) {
      return Left(CacheFailure(e.message, e.code));
    }
  }

  /// Converts a [ServerException] to the most specific [Failure] subtype.
  Failure _mapServerException(ServerException e) {
    switch (e.statusCode) {
      case 401:
        return const ServerFailure.unauthorized();
      case 403:
        return const ServerFailure.forbidden();
      case 404:
        return const ServerFailure.notFound('Operation log');
      case 500:
      case 502:
      case 503:
        return const ServerFailure.internal();
      default:
        return ServerFailure(e.message, statusCode: e.statusCode, code: e.code);
    }
  }
}
