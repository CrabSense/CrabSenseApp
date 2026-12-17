import 'package:drift/drift.dart';

import '../database.dart';

/// Some v4 builds used generated tables without the declared REFERENCES.
/// Drift copies existing rows, indexes and triggers when rebuilding a table.
/// Keep unsynced rows even if their parent has not been cached yet.
class MigrationV5 {
  const MigrationV5._();

  static Future<void> apply(Migrator m, AppDatabase db) async {
    for (final table in <TableInfo<Table, dynamic>>[
      db.crabs,
      db.harvests,
      db.inspections,
      db.videos,
      db.aiDetections,
    ]) {
      final referencesVideo = table == db.aiDetections;
      final parent = referencesVideo ? 'videos' : 'boxes';
      final key = referencesVideo ? 'video_id' : 'box_id';
      final keys = await db
          .customSelect('PRAGMA foreign_key_list(${table.actualTableName})')
          .get();
      if (!keys.any(
        (row) =>
            row.read<String>('table') == parent &&
            row.read<String>('from') == key &&
            row.read<String>('to') == 'id',
      )) {
        await m.alterTable(TableMigration(table));
      }
    }
  }
}
