import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:crab_farm_monitor_desktop/services/pending_crab_lot_store.dart';

void main() {
  setUpAll(() => dotenv.testLoad(fileInput: 'CLOUD_API_URL=http://localhost:5080'));
  test('encrypted pending request survives store recreation and cannot be replaced', () async {
    final dir = await Directory.systemTemp.createTemp('crabsense-journal-test-');
    try {
      final first = PendingCrabLotStore('user-1', directory: dir);
      await first.save('key-1', {'name': 'Lô thử', 'quantity': 2});
      final raw = await File('${dir.path}/user-1.json').readAsString();
      expect(raw, isNot(contains('Lô thử')));
      final restored = PendingCrabLotStore('user-1', directory: dir);
      expect((await restored.load())?['key'], 'key-1');
      await expectLater(restored.save('key-2', {'quantity': 3}), throwsA(isA<FileSystemException>()));
      expect(await PendingCrabLotStore('user-2', directory: dir).load(), isNull);
      await restored.clear('key-2');
      expect(await restored.load(), isNotNull);
      await restored.clear('key-1');
      expect(await restored.load(), isNull);
    } finally {
      await dir.delete(recursive: true);
    }
  }, skip: !Platform.isWindows);
}
