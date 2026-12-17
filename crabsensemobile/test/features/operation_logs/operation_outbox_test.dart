import 'dart:convert';

import 'package:crabsensemobile/core/database/database.dart' as db;
import 'package:crabsensemobile/core/errors/exceptions.dart';
import 'package:crabsensemobile/core/network/api_client.dart';
import 'package:crabsensemobile/features/operation_logs/data/datasources/operation_local_data_source.dart';
import 'package:crabsensemobile/features/operation_logs/data/datasources/operation_remote_data_source.dart';
import 'package:crabsensemobile/features/operation_logs/data/models/operation_log_model.dart';
import 'package:crabsensemobile/features/operation_logs/data/operation_outbox.dart';
import 'package:crabsensemobile/features/operation_logs/domain/entities/operation_type.dart';
import 'package:crabsensemobile/shared/services/sync_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';

class _Client extends Fake implements ApiClient {}

class Photos extends Fake implements OperationRemoteDataSource {
  bool missing = false;
  void Function()? onUpload;
  @override
  Future<List<String>> uploadOperationPhotos(
    List<String> paths,
    List<String> boxIds,
  ) async {
    expect(boxIds, ['box']);
    onUpload?.call();
    if (missing)
      throw const ServerException(message: 'Missing', statusCode: 422);
    return paths.map((path) => '/api/media/123/content').toList();
  }
}

void main() {
  late db.AppDatabase database;
  late OperationOutbox outbox;
  late OperationLocalDataSourceImpl local;
  late SyncServiceImpl queue;
  late OperationLogModel log;
  OperationAccess? access;
  setUp(() async {
    database = db.AppDatabase.forTesting(NativeDatabase.memory());
    access = (owner: 'alice', areas: ['A']);
    outbox = OperationOutbox(database, () async => access);
    local = OperationLocalDataSourceImpl(database: database, outbox: outbox);
    queue = SyncServiceImpl(
      database: database,
      logger: Logger(),
      operationOutbox: outbox,
    );
    await database
        .into(database.boxes)
        .insert(
          db.BoxesCompanion.insert(
            id: 'box',
            qrCode: 'BOX-01',
            farmId: 'A',
            species: 'mudCrab',
            createdAt: DateTime.now(),
          ),
        );
    log = OperationLogModel(
      id: 'log',
      operatorId: 'alice',
      operatorName: 'Alice',
      boxIds: const ['BOX-01'],
      type: OperationType.feeding,
      timestamp: DateTime.now(),
      photoUrls: const [],
      notes: 'feed',
    );
  });
  tearDown(() => database.close());

  test('R401 account switch during upload prevents submission', () async {
    final item = await outbox.stage(
      log.copyWith(photoUrls: ['photo.jpg']),
      creating: true,
    );
    expect(await outbox.claim(item), isTrue);
    final before = access;
    final remote = Photos()
      ..onUpload = () => access = (owner: 'bob', areas: ['A']);
    await expectLater(
      outbox.prepare(item, remote),
      throwsA(isA<CacheException>()),
    );
    expect(await outbox.stillSignedIn(before), isFalse);
    expect(await local.getUnsyncedOperationLogs(), isEmpty);
  });

  test(
    'R404 real client preserves BE relative URLs and rejects missing files',
    () async {
      final remote = OperationRemoteDataSourceImpl(
        apiClient: _Client(),
        logger: Logger(),
      );
      const url = '/api/media/123/content';
      expect(await remote.uploadOperationPhotos([url], ['box']), [url]);
      await expectLater(
        remote.uploadOperationPhotos(['missing-r4-photo.jpg'], ['box']),
        throwsA(
          isA<ServerException>().having((e) => e.statusCode, 'status', 422),
        ),
      );
    },
  );

  test(
    'R401 account, area and logout isolate reads and queued uploads',
    () async {
      final item = await outbox.stage(log, creating: true);
      expect(item.payload['boxIds'], ['box']);
      expect(await local.getAllCachedOperationLogs(), hasLength(1));
      for (final next in <OperationAccess?>[
        (owner: 'bob', areas: ['A']),
        (owner: 'alice', areas: ['B']),
        null,
      ]) {
        access = next;
        expect(await local.getCachedOperationLogById('log'), isNull);
        expect(await local.getCachedOperationLogs('box'), isEmpty);
        expect(await local.getAllCachedOperationLogs(), isEmpty);
        expect(await local.getUnsyncedOperationLogs(), isEmpty);
        expect(await queue.getPendingItems(), isEmpty);
        expect(await queue.getPendingCount(), 0);
        expect(await outbox.claim(item), isFalse);
      }
      access = (owner: 'alice', areas: ['A']);
      expect(await queue.getPendingCount(), 1);
      await expectLater(
        outbox.stage(log.copyWith(boxIds: ['box', 'foreign']), creating: false),
        throwsA(isA<CacheException>()),
      );
    },
  );

  test(
    'R404 photo URL survives network loss and replaces the local path',
    () async {
      final item = await outbox.stage(
        log.copyWith(photoUrls: ['camera.jpg']),
        creating: true,
      );
      expect(await outbox.claim(item), isTrue);
      final prepared = await outbox.prepare(item, Photos());
      await outbox.defer(prepared, 'lost connection');
      final retry = (await queue.getPendingItems()).single;
      expect(retry.id, item.id);
      expect(retry.payload['photoUrls'], ['/api/media/123/content']);
      expect(jsonEncode(retry.payload), isNot(contains('camera.jpg')));
      expect(
        (await local.getCachedOperationLogById('log'))!.photoUrls,
        retry.payload['photoUrls'],
      );
      expect((retry.payload['timestamp'] as String).endsWith('Z'), isTrue);
    },
  );

  test(
    'R404 missing photo prevents submission and allows corrected creation',
    () async {
      final item = await outbox.stage(
        log.copyWith(photoUrls: ['missing.jpg']),
        creating: true,
      );
      expect(await outbox.claim(item), isTrue);
      await expectLater(
        outbox.prepare(item, Photos()..missing = true),
        throwsA(isA<ServerException>()),
      );
      await outbox.defer(item, 'missing', rejected: true);
      expect(await queue.getPendingItems(), isEmpty);
      expect((await outbox.statuses())['log'], 'missing');
      final fixed = await outbox.stage(log, creating: false);
      expect(fixed.operationType, OperationOutbox.create);
      expect(fixed.id, isNot(item.id));
    },
  );

  test(
    'R406 accepted is insufficient, failed takes precedence and stale ACK cannot clear a newer edit',
    () async {
      final item = await outbox.stage(log, creating: true);
      expect(await outbox.claim(item), isTrue);
      expect(await outbox.claim(item), isFalse);
      await outbox.acknowledge(item, {
        'acceptedItemIds': [item.id],
      });
      expect(await queue.getPendingCount(), 1);
      expect(await local.getUnsyncedOperationLogs(), hasLength(1));
      expect(await outbox.claim(item), isTrue);
      await outbox.acknowledge(item, {
        'processedItemIds': [item.id],
        'failedItemIds': [item.id],
      });
      expect(await local.getUnsyncedOperationLogs(), hasLength(1));
      final latest = await outbox.stage(
        log.copyWith(notes: 'fresh'),
        creating: false,
      );
      await outbox.acknowledge(item, {
        'processedItemIds': [item.id],
      });
      expect((await local.getUnsyncedOperationLogs()).single.notes, 'fresh');
      expect(await outbox.claim(latest), isTrue);
      await outbox.acknowledge(latest, {
        'processedItemIds': [latest.id],
      });
      expect(await local.getUnsyncedOperationLogs(), isEmpty);
      expect(await queue.getPendingCount(), 0);
    },
  );

  test(
    'R408 queue insert failure rolls back log and preserves existing queued edits',
    () async {
      await outbox.stage(log, creating: true);
      await database.customStatement(
        "CREATE TRIGGER fail_queue BEFORE INSERT ON sync_queue BEGIN SELECT RAISE(ABORT, 'full'); END",
      );
      await expectLater(
        outbox.stage(log.copyWith(notes: 'new'), creating: false),
        throwsA(anything),
      );
      expect((await local.getUnsyncedOperationLogs()).single.notes, 'feed');
      expect((await queue.getPendingItems()).single.payload['notes'], 'feed');
    },
  );
}
