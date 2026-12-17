import 'dart:async';
import 'package:crabsensemobile/core/database/database.dart';
import 'package:crabsensemobile/features/box/data/datasources/box_local_data_source.dart';
import 'package:crabsensemobile/features/operation_logs/data/operation_outbox.dart';
import 'package:crabsensemobile/shared/services/bidirectional_sync_manager.dart';
import 'package:crabsensemobile/shared/services/sync_progress.dart';
import 'package:crabsensemobile/shared/services/sync_queue_item.dart';
import 'package:crabsensemobile/shared/services/sync_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'bidirectional_sync_manager_test.dart'
    show FakeNetworkInfo, FakeSecureStorage, FakeSyncRemoteDataSource;

final boundary = DateTime.utc(2026, 12, 14, 5, 4, 3, 9, 77);
Map<String, dynamic> box(int id, {bool occupied = true}) => {
  'id': 'b$id',
  'code': 'BOX-$id',
  'farmingAreaId': 'area',
  'isOccupied': occupied,
  'createdAt': boundary.toIso8601String(),
  'updatedAt': boundary.toIso8601String(),
};
Map<String, dynamic> page({
  List<Map<String, dynamic>> boxes = const [],
  String? next,
  DateTime? until,
}) => {
  'syncUntil': (until ?? boundary).toIso8601String(),
  'changes': {'box': boxes, 'crab': []},
  'nextCursor': next,
  'hasMore': next != null,
};

class Remote extends FakeSyncRemoteDataSource {
  final calls =
      <({String? cursor, DateTime? since, DateTime? until, String? area})>[];
  FutureOr<Map<String, dynamic>> Function(int) respond = (_) => page();
  @override
  Future<Map<String, dynamic>> downloadServerChanges({
    DateTime? since,
    String? cursor,
    DateTime? until,
    String? farmingAreaId,
  }) async {
    calls.add((
      cursor: cursor,
      since: since,
      until: until,
      area: farmingAreaId,
    ));
    return respond(calls.length);
  }
}

void main() {
  late AppDatabase db;
  late SyncServiceImpl queue;
  late Remote remote;
  late FakeSecureStorage storage;
  late FakeNetworkInfo network;
  late BidirectionalSyncManagerImpl manager;
  late OperationAccess? access;
  late BoxLocalDataSourceImpl cache;
  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final log = Logger(level: Level.off);
    queue = SyncServiceImpl(database: db, logger: log);
    cache = BoxLocalDataSourceImpl(db: db);
    remote = Remote();
    network = FakeNetworkInfo();
    storage = FakeSecureStorage();
    access = (owner: 'one', areas: ['area']);
    manager = BidirectionalSyncManagerImpl(
      readAccess: () async => access,
      syncService: queue,
      remoteDataSource: remote,
      networkInfo: network,
      secureStorage: storage,
      localDataSource: cache,
      logger: log,
    );
  });
  tearDown(() async {
    manager.dispose();
    await db.close();
  });
  Future<void> succeeds() async {
    final r = await manager.syncNow();
    expect(r.status, SyncStatusEnum.completed, reason: r.errorMessage);
  }

  for (final count in [201, 500, 1001]) {
    test(
      'LC01-02 downloads $count tied changes with a fixed server boundary',
      () async {
        remote.respond = (n) {
          final start = (n - 1) * 200;
          final size = (count - start).clamp(0, 200);
          return page(
            boxes: List.generate(size, (i) => box(start + i)),
            next: start + size < count ? 'c$n' : null,
          );
        };
        await succeeds();
        expect(remote.calls.length, (count / 200).ceil());
        for (var i = 0; i < remote.calls.length; i++) {
          expect(remote.calls[i].cursor, i == 0 ? null : 'c$i');
          expect(remote.calls[i].until, i == 0 ? null : boundary);
          expect(remote.calls[i].area, 'area');
        }
        expect(await db.select(db.boxes).get(), hasLength(count));
        expect(await manager.getLastSyncTimestamp(), boundary);
        remote.respond = (_) => page();
        await succeeds();
        expect(remote.calls.last.since, boundary);
      },
    );
  }
  test(
    'LC02 failure on second page keeps marker and permits idempotent replay',
    () async {
      final earlier = boundary.subtract(const Duration(hours: 1));
      remote.respond = (_) => page(until: earlier);
      await succeeds();
      remote.respond = (n) => n == 2
          ? page(boxes: [box(1)], next: 'two')
          : throw Exception('offline');
      expect((await manager.syncNow()).status, SyncStatusEnum.failed);
      expect(await manager.getLastSyncTimestamp(), earlier);
      remote.respond = (n) =>
          n == 4 ? page(boxes: [box(1)], next: 'two') : page(boxes: [box(2)]);
      await succeeds();
      expect(remote.calls[3].since, earlier);
      expect(remote.calls[3].cursor, isNull);
      expect(await db.select(db.boxes).get(), hasLength(2));
    },
  );
  test(
    'LC03 ignores shared legacy key and isolates account and assignment',
    () async {
      await storage.write(
        key: kLastSyncTimestampKey,
        value: DateTime.utc(2035).toIso8601String(),
      );
      await succeeds();
      expect(remote.calls.single.since, isNull);
      access = (owner: 'two', areas: ['area']);
      expect(await manager.getLastSyncTimestamp(), isNull);
      access = (owner: 'one', areas: ['other']);
      expect(await manager.getLastSyncTimestamp(), isNull);
      access = (owner: 'one', areas: ['area']);
      expect(await manager.getLastSyncTimestamp(), boundary);
    },
  );
  test('LC03 changed session rejects in-flight data', () async {
    remote.respond = (_) {
      access = (owner: 'two', areas: ['area']);
      return page(boxes: [box(1)]);
    };
    expect((await manager.syncNow()).status, SyncStatusEnum.failed);
    expect(await db.select(db.boxes).get(), isEmpty);
    expect(await manager.getLastSyncTimestamp(), isNull);
  });
  test(
    'LC04-05 occupied and empty boxes have capacity one on partial data',
    () async {
      remote.respond = (_) => page(
        boxes: [
          box(1),
          box(2, occupied: false),
          {...box(3), 'capacity': 1, 'currentCrabCount': 1},
        ],
      );
      await succeeds();
      for (final i in [1, 2, 3]) {
        final b = await cache.getCachedBox('b$i');
        expect(b.capacity, 1);
        expect(b.currentCrabCount, i == 2 ? 0 : 1);
        expect(b.hasCapacity, i == 2);
      }
    },
  );
  test('LC06 protects queued edits beyond 100 and processing rows', () async {
    for (var i = 0; i < 102; i++) {
      final item = await queue.enqueue(
        entityType: SyncEntityType.box,
        operationType: 'update_box',
        entityId: 'b$i',
        payload: {},
      );
      if (i == 101) {
        await queue.markProcessing(item.id);
      }
    }
    remote.respond = (_) => page(boxes: [box(100), box(101), box(102)]);
    await succeeds();
    expect((await db.select(db.boxes).get()).map((b) => b.id), ['b102']);
  });
  for (final invalid in <String, Map<String, dynamic>>{
    'missing changes': {...page()}..remove('changes'),
    'missing boundary': {...page()}..remove('syncUntil'),
    'missing list': {
      ...page(),
      'changes': {'box': []},
    },
    'bad item': page(boxes: [{}]),
    'contradiction': page(
      boxes: [
        {...box(1), 'currentCrabCount': 0},
      ],
    ),
    'unknown area': page(
      boxes: [
        {...box(1), 'farmingAreaId': 'other'},
      ],
    ),
    'no cursor': {
      ...page(boxes: [box(1)]),
      'hasMore': true,
    },
    'repeated cursor': page(boxes: [box(1)], next: 'x'),
    'empty page with cursor': page(next: 'x'),
  }.entries) {
    test('LC07 rejects ${invalid.key} without advancing marker', () async {
      remote.respond = (_) => invalid.value;
      expect((await manager.syncNow()).status, SyncStatusEnum.failed);
      expect(await manager.getLastSyncTimestamp(), isNull);
    });
  }
  test(
    'LC07 changing boundary on the second page does not advance sync',
    () async {
      remote.respond = (n) => n == 1
          ? page(boxes: [box(1)], next: 'two')
          : page(until: boundary.add(const Duration(seconds: 1)));
      expect((await manager.syncNow()).status, SyncStatusEnum.failed);
      expect(await manager.getLastSyncTimestamp(), isNull);
    },
  );
  test('LC07 invalid cache row rolls back the page', () async {
    remote.respond = (_) => page(
      boxes: [
        box(1),
        {...box(2), 'status': 42},
      ],
    );
    expect((await manager.syncNow()).status, SyncStatusEnum.failed);
    expect(await db.select(db.boxes).get(), isEmpty);
    expect(await manager.getLastSyncTimestamp(), isNull);
  });
  test('LC01 pages from box to crab at the same time', () async {
    remote.respond = (n) => n == 1
        ? page(boxes: [box(1)], next: 'two')
        : {
            ...page(),
            'changes': {
              'box': [],
              'crab': [
                {
                  'id': 'crab',
                  'boxId': 'b1',
                  'farmingAreaId': 'area',
                  'stockedAt': boundary.toIso8601String(),
                  'updatedAt': boundary.toIso8601String(),
                  'weightGram': 72,
                },
              ],
            },
          };
    await succeeds();
    expect((await db.select(db.crabs).getSingle()).boxId, 'b1');
  });
  test(
    'LC01 a crab arriving before its parent is cached after all boxes',
    () async {
      remote.respond = (n) => n == 1
          ? {
              ...page(next: 'second'),
              'changes': {
                'box': [],
                'crab': [
                  {
                    'id': 'crab',
                    'boxId': 'b1',
                    'farmingAreaId': 'area',
                    'stockedAt': boundary.toIso8601String(),
                    'updatedAt': boundary.toIso8601String(),
                    'weightGram': 72,
                  },
                ],
              },
            }
          : page(boxes: [box(1)]);
      await succeeds();
      expect((await db.select(db.crabs).getSingle()).boxId, 'b1');
    },
  );
  test(
    'LC06 transfer keeps local crab and both box states until acknowledged',
    () async {
      remote.respond = (_) => {
        ...page(),
        'changes': {
          'box': [box(1, occupied: false), box(2)],
          'crab': [
            {
              'id': 'crab',
              'boxId': 'b2',
              'farmingAreaId': 'area',
              'stockedAt': boundary.toIso8601String(),
              'updatedAt': boundary.toIso8601String(),
              'weightGram': 72,
            },
          ],
        },
      };
      await succeeds();
      final transfer = await queue.enqueue(
        entityType: SyncEntityType.transfer,
        operationType: 'transfer_crab',
        entityId: 'crab',
        payload: {'sourceBoxId': 'b1', 'destinationBoxId': 'b2'},
      );
      await queue.markProcessing(transfer.id);
      remote.respond = (_) => {
        ...page(),
        'changes': {
          'box': [box(1), box(2, occupied: false)],
          'crab': [
            {
              'id': 'crab',
              'boxId': 'b1',
              'farmingAreaId': 'area',
              'stockedAt': boundary.toIso8601String(),
              'updatedAt': boundary.toIso8601String(),
              'weightGram': 72,
            },
          ],
        },
      };
      await succeeds();
      expect((await db.select(db.crabs).getSingle()).boxId, 'b2');
      expect((await cache.getCachedBox('b1')).currentCrabCount, 0);
      expect((await cache.getCachedBox('b2')).currentCrabCount, 1);
    },
  );
  test('LC03 no assigned area blocks network and marker writes', () async {
    access = (owner: 'one', areas: []);
    expect((await manager.syncNow()).status, SyncStatusEnum.failed);
    expect(remote.calls, isEmpty);
    expect(await manager.getLastSyncTimestamp(), isNull);
  });
  test(
    'LC08 concurrent sync joins the same request, unlocks after error',
    () async {
      final gate = Completer<Map<String, dynamic>>();
      remote.respond = (_) => gate.future;
      final first = manager.syncNow();
      final other = manager.syncNow();
      expect(identical(first, other), isTrue);
      expect(manager.isSyncing, isTrue);
      gate.complete({});
      expect((await first).status, SyncStatusEnum.failed);
      expect(remote.calls, hasLength(1));
      expect(manager.isSyncing, isFalse);
      remote.respond = (_) => page();
      await succeeds();
      expect(remote.calls, hasLength(2));
    },
  );
}
