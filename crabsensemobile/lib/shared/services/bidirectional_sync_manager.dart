import 'dart:convert';
import 'dart:async';
import '../../core/device_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:logger/logger.dart';

import '../../core/network/network_info.dart';
import '../../features/box/data/datasources/box_local_data_source.dart';
import '../../features/box/data/models/box_model.dart';
import '../../features/box/data/models/crab_model.dart';
import '../../features/operation_logs/data/datasources/operation_local_data_source.dart';
import '../../features/operation_logs/data/datasources/operation_remote_data_source.dart';
import '../../features/operation_logs/data/operation_outbox.dart';
import '../../core/errors/exceptions.dart';
import 'conflict_resolver.dart';
import 'sync_progress.dart';
import 'sync_pull_page.dart';
import 'sync_queue_item.dart';
import 'sync_remote_data_source.dart';
import 'sync_service.dart';
import 'sync_conflict_store.dart';

/// Key for storing last successful sync timestamp in secure storage.
const String kLastSyncTimestampKey = 'last_sync_timestamp';

/// Calculates exponential backoff duration based on retry count.
///
/// Delay sequence:
/// - Retry 1: 1 second  (2^0)
/// - Retry 2: 2 seconds (2^1)
/// - Retry 3: 4 seconds (2^2)
/// - Retry 4: 8 seconds (2^3)
/// - Retry 5+: 16 seconds (max cap)
///
/// Requirements: 13.7
Duration calculateExponentialBackoff(int retryCount) {
  if (retryCount <= 0) return Duration.zero;
  if (retryCount >= 5) return const Duration(seconds: 16);
  final seconds = 1 << (retryCount - 1);
  return Duration(seconds: seconds);
}

/// Abstract interface for Bidirectional Synchronization Logic.
///
/// Requirements: 13.5-13.8
abstract class BidirectionalSyncManager {
  /// Stream emitting real-time sync progress updates.
  Stream<SyncProgress> get syncProgressStream;

  /// Current sync progress state.
  SyncProgress get currentProgress;

  /// Returns whether a sync is currently in progress.
  bool get isSyncing;

  /// Triggers a full bidirectional synchronization pass.
  ///
  /// Uploads queued local changes in batch and downloads server changes since last sync.
  Future<SyncProgress> syncNow();

  /// Starts listening for network connectivity changes to automatically trigger sync when restored.
  ///
  /// Detects connectivity within 10 seconds of network restoration.
  /// Requirements: 13.5
  void startAutoSyncListener();

  /// Stops auto-sync connectivity listener.
  void stopAutoSyncListener();

  /// Retrieves the last recorded successful sync timestamp.
  Future<DateTime?> getLastSyncTimestamp();

  /// Optional conflict resolver service.
  ConflictResolverService? get conflictResolver;

  /// Disposes active streams and listeners.
  void dispose();
}

/// Implementation of [BidirectionalSyncManager].
class BidirectionalSyncManagerImpl implements BidirectionalSyncManager {
  BidirectionalSyncManagerImpl({
    required this.readAccess,
    required this.syncService,
    required this.remoteDataSource,
    required this.networkInfo,
    required this.secureStorage,
    required this.logger,
    required this.localDataSource,
    this.conflictResolver,
    this.conflictStore,
    this.operationLocalDataSource,
    this.operationRemoteDataSource,
    this.retryHarvestPhotos,
    this.batchSize = 10,
  }) {
    _initLastSyncTime();
  }

  final Future<OperationAccess?> Function() readAccess;
  final SyncService syncService;
  final SyncRemoteDataSource remoteDataSource;
  final NetworkInfo networkInfo;
  final FlutterSecureStorage secureStorage;
  final Logger logger;
  @override
  final ConflictResolverService? conflictResolver;
  final SyncConflictStore? conflictStore;
  final BoxLocalDataSource localDataSource;
  final OperationLocalDataSource? operationLocalDataSource;
  final OperationRemoteDataSource? operationRemoteDataSource;
  final Future<void> Function()? retryHarvestPhotos;
  final int batchSize;

  final StreamController<SyncProgress> _progressController =
      StreamController<SyncProgress>.broadcast();
  StreamSubscription<bool>? _connectivitySubscription;

  SyncProgress _currentProgress = SyncProgress.idle();
  bool _isSyncing = false;
  bool _wasOffline = false;

  @override
  Stream<SyncProgress> get syncProgressStream => _progressController.stream;

  @override
  SyncProgress get currentProgress => _currentProgress;

  @override
  bool get isSyncing => _isSyncing;

  Future<void> _initLastSyncTime() async {
    final timestamp = await getLastSyncTimestamp();
    if (_isSyncing || _currentProgress.status != SyncStatusEnum.idle) {
      return;
    }
    _currentProgress = SyncProgress.idle(lastSyncTime: timestamp);
    _emitProgress(_currentProgress);
  }

  void _emitProgress(SyncProgress progress) {
    _currentProgress = progress;
    if (!_progressController.isClosed) {
      _progressController.add(progress);
    }
  }

  @override
  void startAutoSyncListener() {
    stopAutoSyncListener();
    _connectivitySubscription = networkInfo.onConnectivityChanged.listen((
      isConnected,
    ) async {
      logger.d(
        'BidirectionalSyncManager: Connectivity changed (connected=$isConnected)',
      );
      if (isConnected && DevicePreferences.instance.autoSync) {
        if (_wasOffline || !_isSyncing) {
          _wasOffline = false;
          logger.i(
            'BidirectionalSyncManager: Network restored, triggering auto-sync',
          );
          await syncNow();
        }
      } else {
        _wasOffline = true;
      }
    });
  }

  @override
  void stopAutoSyncListener() {
    _connectivitySubscription?.cancel();
    _connectivitySubscription = null;
  }

  @override
  Future<DateTime?> getLastSyncTimestamp() async {
    final scope = await readAccess();
    return scope == null ? null : _readMarker(_scopeKey(scope));
  }

  String _scopeKey(OperationAccess access) {
    final areas = access.areas.toSet().toList()..sort();
    final scope = utf8.encode(jsonEncode([access.owner, areas]));
    return '$kLastSyncTimestampKey.v2.${base64Url.encode(scope)}';
  }

  Future<void> _checkScope(String key) async {
    final current = await readAccess();
    if (current == null || key != _scopeKey(current)) {
      throw const FormatException('Sync account or area changed');
    }
  }

  Future<DateTime?> _readMarker(String key) async {
    try {
      final rawStr = await secureStorage.read(key: key);
      if (rawStr != null && rawStr.isNotEmpty) {
        return DateTime.tryParse(rawStr);
      }
    } catch (e) {
      logger.w(
        'BidirectionalSyncManager: Error reading last sync timestamp: $e',
      );
    }
    return null;
  }

  /// Checks if an item with retries is ready based on exponential backoff requirement.
  bool isItemReadyForRetry(SyncQueueItem item) {
    if (item.retryCount == 0 || item.lastAttemptAt == null) {
      return true;
    }
    final backoffDelay = calculateExponentialBackoff(item.retryCount);
    final elapsed = DateTime.now().difference(item.lastAttemptAt!);
    return elapsed >= backoffDelay;
  }

  @override
  Future<SyncProgress> syncNow() {
    final active = _inFlight;
    if (active != null) {
      return active;
    }
    _isSyncing = true;
    return _inFlight = _runSync().whenComplete(() {
      _inFlight = null;
      _isSyncing = false;
    });
  }

  Future<SyncProgress>? _inFlight;

  Future<SyncProgress> _runSync() async {
    DateTime? lastSyncTime;
    try {
      final access = await readAccess();
      if (access == null ||
          access.owner.trim().isEmpty ||
          access.areas.isEmpty ||
          access.areas.any((a) => a.trim().isEmpty)) {
        throw const FormatException('No active sync account or farming area');
      }
      final key = _scopeKey(access);
      lastSyncTime = await _readMarker(key);
      if (!await networkInfo.isConnected) {
        throw Exception('Network unavailable');
      }
      await _checkScope(key);
      try {
        await retryHarvestPhotos?.call();
      } on Exception {
        logger.w('Ảnh thu hoạch chờ đồng bộ lại.');
      }
      // 1. Fetch pending items
      final allPending = await syncService.getPendingItems(limit: 100);
      final readyItems = allPending.where(isItemReadyForRetry).toList();

      final totalCount = readyItems.length + 1; // +1 for server download step
      var processedCount = 0;

      _emitProgress(
        SyncProgress.syncing(
          totalItems: totalCount,
          processedItems: processedCount,
          currentStep:
              'Preparing batch upload (${readyItems.length} items queued)',
          lastSyncTime: lastSyncTime,
        ),
      );

      // 2. Batch Upload queued items
      if (readyItems.isNotEmpty) {
        for (var i = 0; i < readyItems.length; i += batchSize) {
          final end = (i + batchSize < readyItems.length)
              ? i + batchSize
              : readyItems.length;
          await _checkScope(key);
          final candidates = readyItems.sublist(i, end);
          final batch = <SyncQueueItem>[];

          _emitProgress(
            SyncProgress.syncing(
              totalItems: totalCount,
              processedItems: processedCount,
              currentStep:
                  'Uploading batch (${i + 1}-${end} of ${readyItems.length})...',
              lastSyncTime: lastSyncTime,
            ),
          );

          for (final item in candidates) {
            if (!OperationOutbox.handles(item)) {
              await syncService.markProcessing(item.id);
              batch.add(item);
              continue;
            }
            final outbox = operationLocalDataSource?.outbox;
            final remote = operationRemoteDataSource;
            if (outbox == null || remote == null || !await outbox.claim(item))
              continue;
            try {
              batch.add(await outbox.prepare(item, remote));
            } on ServerException catch (e) {
              await outbox.defer(
                item,
                e.message,
                rejected:
                    (e.statusCode ?? 500) < 500 &&
                    e.statusCode != 408 &&
                    e.statusCode != 429,
              );
            } on Exception catch (e) {
              await syncService.markFailed(item.id, e.toString());
            }
          }
          if (batch.isEmpty) continue;

          try {
            if (batch.any(OperationOutbox.handles)) {
              final access = await operationLocalDataSource!.outbox.scope();
              for (final item
                  in batch.where(OperationOutbox.handles).toList()) {
                if (!access.permits(item)) {
                  batch.remove(item);
                  await syncService.markFailed(
                    item.id,
                    'Phiên làm việc đã thay đổi.',
                  );
                }
              }
              if (batch.isEmpty) continue;
            }
            await _checkScope(key);
            final result = await remoteDataSource.uploadBatch(batch);
            final failedIds = <String>{};
            final conflictIds = <String>{};
            final acceptedIds = <String>{};
            if (result['acceptedItemIds'] is List) {
              acceptedIds.addAll(
                (result['acceptedItemIds'] as List).map((id) => id.toString()),
              );
            }
            if (result['processedItemIds'] is List) {
              acceptedIds.addAll(
                (result['processedItemIds'] as List).map((id) => id.toString()),
              );
            }

            // Process response item failures if specified in API response
            if (result['failedItemIds'] is List) {
              failedIds.addAll(
                (result['failedItemIds'] as List).map((id) => id.toString()),
              );
            }
            if (result['conflictItemIds'] is List) {
              conflictIds.addAll(
                (result['conflictItemIds'] as List).map((id) => id.toString()),
              );
              failedIds.addAll(conflictIds);
            }
            if (result['conflicts'] is List && conflictStore != null) {
              for (final rawConflict in result['conflicts'] as List) {
                if (rawConflict is! Map) continue;
                final queueId = rawConflict['queueItemId']?.toString();
                final item = batch.cast<SyncQueueItem?>().firstWhere(
                  (candidate) => candidate?.id == queueId,
                  orElse: () => null,
                );
                final serverVersion = rawConflict['serverVersion'];
                if (item != null && serverVersion is Map) {
                  await conflictStore!.save(
                    item: item,
                    serverVersion: Map<String, dynamic>.from(serverVersion),
                  );
                }
              }
            }

            for (final item in batch) {
              if (OperationOutbox.handles(item)) {
                await operationLocalDataSource!.outbox.acknowledge(
                  item,
                  result,
                );
              } else if (conflictIds.contains(item.id)) {
                await syncService.markFailed(
                  item.id,
                  'Conflict: server version changed; user resolution required',
                );
              } else if (failedIds.contains(item.id)) {
                await syncService.markFailed(
                  item.id,
                  'Server returned item error',
                );
              } else if (result.containsKey('acceptedItemIds') &&
                  !acceptedIds.contains(item.id)) {
                await syncService.markFailed(
                  item.id,
                  'Server did not accept sync item',
                );
              } else {
                await syncService.markCompleted(item.id);
              }
            }
          } on Exception catch (e) {
            logger.e('BidirectionalSyncManager: Error uploading batch: $e');
            for (final item in batch) {
              await syncService.markFailed(item.id, e.toString());
            }
          }

          processedCount += batch.length;
          _emitProgress(
            SyncProgress.syncing(
              totalItems: totalCount,
              processedItems: processedCount,
              currentStep:
                  'Batch processed ($processedCount/${readyItems.length})',
              lastSyncTime: lastSyncTime,
            ),
          );
        }
      }

      // 3. Download Server Changes
      _emitProgress(
        SyncProgress.syncing(
          totalItems: totalCount,
          processedItems: processedCount,
          currentStep: 'Downloading server changes since last sync...',
          lastSyncTime: lastSyncTime,
        ),
      );

      final newSyncTime = await _pull(access, key, lastSyncTime);
      await _checkScope(key);
      await secureStorage.write(key: key, value: newSyncTime.toIso8601String());

      processedCount += 1;

      final completedProgress = SyncProgress.completed(
        lastSyncTime: newSyncTime,
        totalItems: totalCount,
      );

      _emitProgress(completedProgress);
      logger.i(
        'BidirectionalSyncManager: Sync completed successfully at $newSyncTime',
      );
      return completedProgress;
    } catch (e) {
      logger.e('BidirectionalSyncManager: Sync failed: $e');
      final failedProgress = SyncProgress.failed(
        errorMessage: e.toString(),
        lastSyncTime: lastSyncTime,
      );
      _emitProgress(failedProgress);
      return failedProgress;
    }
  }

  Future<DateTime> _pull(
    OperationAccess access,
    String key,
    DateTime? since,
  ) async {
    final area = access.areas.length == 1 ? access.areas.single : null;
    final cursors = <String>{};
    final boxes = <PullRow>[];
    final crabs = <PullRow>[];
    DateTime? until;
    String? cursor;
    while (true) {
      await _checkScope(key);
      final response = await remoteDataSource.downloadServerChanges(
        since: since,
        cursor: cursor,
        until: until,
        farmingAreaId: area,
      );
      await _checkScope(key);
      final page = SyncPullPage.parse(response, access.areas);
      if ((until != null && until != page.until) ||
          (since != null && page.until.isBefore(since)) ||
          (page.next != null && !cursors.add(page.next!))) {
        throw const FormatException(
          'Inconsistent sync window or repeated cursor',
        );
      }
      until = page.until;
      for (final row in page.rows) {
        (row.type == SyncEntityType.box ? boxes : crabs).add(row);
      }
      if (page.next == null) break;
      cursor = page.next;
    }
    // The server orders by update time, so a crab may precede its parent box.
    // Finish all network reads before opening the SQLite transaction.
    final rows = boxes.followedBy(crabs);
    final store = localDataSource;
    if (store is BoxLocalDataSourceImpl) {
      await store.db.transaction(() => _applyRows(rows, key));
    } else {
      await _applyRows(rows, key);
    }
    return until;
  }

  Future<void> _applyRows(Iterable<PullRow> rows, String key) async {
    // Read after upload and inside the cache transaction, independently of the upload limit.
    final queue = syncService;
    final guards = queue is SyncServiceImpl
        ? await queue.pendingEntityWrites()
        : await queue.getPendingItems(limit: 0x7fffffff);
    final pending = <(SyncEntityType, String), SyncQueueItem>{};
    for (final item in guards) {
      final type = item.entityType == SyncEntityType.transfer
          ? SyncEntityType.crab
          : item.entityType;
      pending.putIfAbsent((type, item.entityId), () => item);
      if (type == SyncEntityType.crab) {
        for (final field in ['boxId', 'sourceBoxId', 'destinationBoxId']) {
          final id = item.payload[field];
          if (id is String) {
            pending.putIfAbsent((SyncEntityType.box, id), () => item);
          }
        }
      }
    }
    await _checkScope(key);
    for (final change in rows) {
      final item = pending[(change.type, change.id)];
      if (item != null) {
        if (item.entityType != change.type) {
          continue;
        }
        await conflictResolver?.processIncomingEntityChange(
          entityType: change.type,
          entityId: change.id,
          localVersion: item.payload,
          localTimestamp: item.createdAt,
          serverVersion: change.data,
          serverTimestamp: change.updatedAt,
        );
        continue;
      }
      if (change.type == SyncEntityType.box) {
        await localDataSource.cacheBox(BoxModel.fromJson(change.data));
      } else {
        await localDataSource.cacheCrab(CrabModel.fromJson(change.data));
      }
    }
    await _checkScope(key);
  }

  @override
  void dispose() {
    stopAutoSyncListener();
    _progressController.close();
  }
}
