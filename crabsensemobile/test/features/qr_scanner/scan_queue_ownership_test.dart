import 'dart:convert';
import 'package:crabsensemobile/core/database/database.dart';
import 'package:crabsensemobile/features/qr_scanner/data/datasources/scanner_local_data_source.dart';
import 'package:crabsensemobile/features/qr_scanner/domain/entities/scan_result.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('offline box code awaits server identity and is private to its owner', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    var owner = 'staff-a';
    final store = ScannerLocalDataSourceImpl(database: db, readOwner: () async => owner);
    await store.queueScan(ScanResult(
      rawValue: 'https://example.org/visit/box/BOX-0003',
      boxId: '', isValid: true, scannedAt: DateTime.now(),
    ));
    final row = await db.select(db.syncQueue).getSingle();
    final data = jsonDecode(row.payload);
    expect(data['box_id'], isNull);
    expect(data['box_code'], 'BOX-0003');
    owner = 'staff-b';
    expect(await store.getPendingScans(), isEmpty);
    await expectLater(store.markScanSynced(row.id), throwsException);
    owner = 'staff-a';
    expect(await store.getPendingScans(), hasLength(1));
    await store.markScanSynced(row.id);
    expect(await store.getPendingScans(), isEmpty);
  });
}
