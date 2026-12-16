import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart';
import '../../../core/database/database.dart' as db;
import '../../../core/errors/exceptions.dart';
import '../../../core/platform/io_export.dart';
import '../../operation_logs/data/operation_outbox.dart';
import 'models/harvest_model.dart';

/// Only confirmed vouchers are cached. Photos are retried independently.
class HarvestStore {
  HarvestStore(this.database, this.session);
  final db.AppDatabase database;
  final OperationOutbox session;
  late final Future<void> _ready = _init();
  bool _retrying = false;

  Future<void> _init() async {
    await database.customStatement(
      '''CREATE TABLE IF NOT EXISTS harvest_scope_v1 (
      owner TEXT NOT NULL, area TEXT NOT NULL, voucher TEXT NOT NULL,
      content TEXT NOT NULL, PRIMARY KEY(owner,area,voucher))''',
    );
    await database.customStatement(
      '''CREATE TABLE IF NOT EXISTS harvest_evidence_v1 (
      owner TEXT NOT NULL, area TEXT NOT NULL, voucher TEXT NOT NULL,
      filename TEXT NOT NULL, image BLOB NOT NULL, PRIMARY KEY(owner,area,voucher,filename))''',
    );
  }

  Future<OperationAccess> access() async {
    final a = await session.readAccess();
    if (a == null || a.owner.isEmpty || a.areas.isEmpty) {
      throw const CacheException(message: 'Phiên làm việc không hợp lệ.');
    }
    return a;
  }

  Future<List<HarvestModel>> cached({String? area, String? id}) async {
    await _ready;
    final a = await access();
    if (area != null && !a.areas.contains(area)) return [];
    final rows = await database
        .customSelect(
          'SELECT area, content FROM harvest_scope_v1 WHERE owner = ?',
          variables: [Variable(a.owner)],
        )
        .get();
    final result = <HarvestModel>[];
    for (final row in rows) {
      final farm = row.read<String>('area');
      if (!a.areas.contains(farm) || area != null && farm != area) continue;
      final model = HarvestModel.fromJson(
        jsonDecode(row.read<String>('content')) as Map<String, dynamic>,
      );
      if (id == null || id == model.id) result.add(model);
    }
    if (!await session.stillSignedIn(a)) return [];
    return result..sort((a, b) => b.harvestDate.compareTo(a.harvestDate));
  }

  Future<void> save(List<HarvestModel> records) async {
    await _ready;
    final a = await access();
    await database.transaction(() async {
      for (final r in records) {
        if (!a.areas.contains(r.farmId) || r.id.isEmpty) continue;
        await database.customStatement(
          'INSERT OR REPLACE INTO harvest_scope_v1 VALUES (?,?,?,?)',
          [
            a.owner,
            r.farmId,
            r.id,
            jsonEncode({
              ...r.toJson(),
              if (await pending(r.id, a.owner)) 'isSynced': false,
            }),
          ],
        );
      }
    });
  }

  Future<void> enqueue(
    String owner,
    String area,
    String voucher,
    List<String> paths,
  ) async {
    await _ready;
    await database.transaction(() async {
      for (final (index, path) in paths.indexed) {
        final bytes = Uint8List.fromList(await File(path).readAsBytes());
        if (bytes.isEmpty)
          throw const CacheException(message: 'Ảnh không hợp lệ.');
        await database.customStatement(
          'INSERT OR IGNORE INTO harvest_evidence_v1 VALUES (?,?,?,?,?)',
          [
            owner,
            area,
            voucher,
            '$index-${Uri.file(path).pathSegments.last}',
            bytes,
          ],
        );
      }
    });
  }

  Future<Map<String, List<String>>> retry(
    Future<String> Function(String, String, Uint8List) upload,
  ) async {
    final sent = <String, List<String>>{};
    if (_retrying) return sent;
    _retrying = true;
    try {
      await _ready;
      final a = await access();
      final rows = await database
          .customSelect(
            'SELECT rowid,area,voucher,filename FROM harvest_evidence_v1 WHERE owner=?',
            variables: [Variable(a.owner)],
          )
          .get();
      for (final row in rows) {
        if (!a.areas.contains(row.read<String>('area'))) continue;
        if (!await session.stillSignedIn(a)) break;
        final key = row.read<int>('rowid');
        final image = await database
            .customSelect(
              'SELECT image FROM harvest_evidence_v1 WHERE rowid=? AND owner=?',
              variables: [Variable(key), Variable(a.owner)],
            )
            .getSingle();
        final voucher = row.read<String>('voucher');
        String url;
        try {
          url = await upload(
            voucher,
            row.read<String>('filename'),
            image.read<Uint8List>('image'),
          );
        } on Exception {
          continue;
        }
        if (url.isEmpty) continue;
        (sent[voucher] ??= []).add(url);
        await database.transaction(() async {
          await database.customStatement(
            'DELETE FROM harvest_evidence_v1 WHERE rowid=? AND owner=?',
            [key, a.owner],
          );
          final current = await database
              .customSelect(
                'SELECT content FROM harvest_scope_v1 WHERE owner=? AND voucher=?',
                variables: [Variable(a.owner), Variable(voucher)],
              )
              .getSingleOrNull();
          if (current == null) return;
          final data =
              jsonDecode(current.read<String>('content'))
                  as Map<String, dynamic>;
          data['photoUrls'] = [
            ...(data['photoUrls'] as List).where(
              (u) =>
                  u.toString().startsWith('http') ||
                  u.toString().startsWith('/api/'),
            ),
            url,
          ];
          data['isSynced'] = !await pending(voucher, a.owner);
          await database.customStatement(
            'UPDATE harvest_scope_v1 SET content=? WHERE owner=? AND voucher=?',
            [jsonEncode(data), a.owner, voucher],
          );
        });
      }
      return sent;
    } finally {
      _retrying = false;
    }
  }

  Future<bool> pending(String voucher, String owner) async {
    await _ready;
    return (await database
            .customSelect(
              'SELECT 1 FROM harvest_evidence_v1 WHERE voucher=? AND owner=? LIMIT 1',
              variables: [Variable(voucher), Variable(owner)],
            )
            .get())
        .isNotEmpty;
  }
}
