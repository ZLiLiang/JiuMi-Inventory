import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:path/path.dart' as p;

import 'fake_clock.dart';

const String kTestDeviceId = '11111111-1111-4111-8111-111111111111';

/// Creates an in-memory [AppDatabase] backed by real `sqlite3` for fast tests.
AppDatabase createInMemoryTestDatabase({
  String deviceId = kTestDeviceId,
  Clock? clock,
}) {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  return AppDatabase.inMemory(
    deviceId: deviceId,
    clock: clock ?? FakeClock(DateTime.utc(2026, 12, 15, 12, 0, 0)),
  );
}

class TempFileTestDatabase {
  TempFileTestDatabase._({
    required this.directory,
    required this.file,
    required this.db,
  });

  final Directory directory;
  final File file;
  final AppDatabase db;

  Future<void> dispose() async {
    await db.close();
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  }
}

/// Creates a file-backed [AppDatabase] in a temporary directory for testing
/// WAL mode, reopen persistence, and real SQLite file behavior.
Future<TempFileTestDatabase> createTempFileTestDatabase({
  String deviceId = kTestDeviceId,
  Clock? clock,
  String fileName = 'inventory.sqlite',
}) async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final dir = await Directory.systemTemp.createTemp('jiumi_db_test_');
  final file = File(p.join(dir.path, fileName));
  final executor = NativeDatabase(
    file,
    setup: (rawDb) {
      rawDb.execute('PRAGMA foreign_keys = ON;');
      rawDb.execute('PRAGMA journal_mode = WAL;');
    },
  );
  final db = AppDatabase(
    executor,
    deviceId: deviceId,
    clock: clock ?? FakeClock(DateTime.utc(2026, 12, 15, 12, 0, 0)),
  );
  return TempFileTestDatabase._(directory: dir, file: file, db: db);
}
