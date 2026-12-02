import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// SQLite database wrapper managing schema, migrations, and lifecycle (Section 11).
class AppDatabase {
  AppDatabase._(this._db);

  final Database _db;

  static const int schemaVersion = 1;
  static const String dbFileName = 'naksha_ai.db';

  Database get raw => _db;

  /// Opens (or creates) the on-device database at [customPath] or default DB dir.
  static Future<AppDatabase> open({String? customPath}) async {
    final String path;
    if (customPath != null) {
      path = customPath;
    } else {
      final dir = await getDatabasesPath();
      path = p.join(dir, dbFileName);
    }

    final db = await openDatabase(
      path,
      version: schemaVersion,
      onConfigure: (database) async {
        await database.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (database, version) async {
        await createSchema(database);
      },
    );
    return AppDatabase._(db);
  }

  /// Wraps an already-opened [Database] (useful for unit tests).
  factory AppDatabase.fromExisting(Database db) => AppDatabase._(db);

  /// Creates all tables and indexes defined in Sections 11 and 12.
  static Future<void> createSchema(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sites (
        id TEXT PRIMARY KEY,
        nameJson TEXT NOT NULL,
        city TEXT NOT NULL,
        state TEXT NOT NULL,
        lat REAL NOT NULL,
        lng REAL NOT NULL,
        radiusM REAL NOT NULL,
        type TEXT NOT NULL,
        unesco INTEGER NOT NULL DEFAULT 0,
        timings TEXT NOT NULL DEFAULT '',
        feesJson TEXT NOT NULL DEFAULT '{}',
        bestTimeToVisit TEXT NOT NULL DEFAULT '',
        durationMin INTEGER NOT NULL DEFAULT 60,
        summaryJson TEXT NOT NULL DEFAULT '{}',
        thumbnail TEXT NOT NULL DEFAULT '',
        imageAttribution TEXT NOT NULL DEFAULT '',
        sourcesJson TEXT NOT NULL DEFAULT '[]',
        packVersion INTEGER NOT NULL DEFAULT 1,
        installed INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS pois (
        id TEXT PRIMARY KEY,
        siteId TEXT NOT NULL,
        ord INTEGER NOT NULL,
        nameJson TEXT NOT NULL,
        lat REAL NOT NULL,
        lng REAL NOT NULL,
        triggerRadiusM REAL NOT NULL DEFAULT 25.0,
        durationSec INTEGER NOT NULL DEFAULT 60,
        shortFactJson TEXT NOT NULL DEFAULT '{}',
        factsJson TEXT NOT NULL DEFAULT '{}',
        imagesJson TEXT NOT NULL DEFAULT '[]',
        FOREIGN KEY (siteId) REFERENCES sites(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS segments (
        id TEXT PRIMARY KEY,
        poiId TEXT NOT NULL,
        ord INTEGER NOT NULL,
        textJson TEXT NOT NULL,
        audioJson TEXT NOT NULL DEFAULT '{}',
        FOREIGN KEY (poiId) REFERENCES pois(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS qa (
        id TEXT PRIMARY KEY,
        poiId TEXT,
        siteId TEXT NOT NULL,
        intentsJson TEXT NOT NULL,
        answerJson TEXT NOT NULL,
        source TEXT NOT NULL DEFAULT 'Wikipedia',
        FOREIGN KEY (siteId) REFERENCES sites(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS packs (
        siteId TEXT PRIMARY KEY,
        version INTEGER NOT NULL DEFAULT 1,
        sizeMB REAL NOT NULL DEFAULT 0.0,
        languagesJson TEXT NOT NULL DEFAULT '[]',
        status TEXT NOT NULL DEFAULT 'not_downloaded',
        downloadUrl TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS visits (
        id TEXT PRIMARY KEY,
        siteId TEXT NOT NULL,
        startedAt INTEGER NOT NULL,
        poisVisitedJson TEXT NOT NULL DEFAULT '[]',
        completed INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS qa_misses (
        id TEXT PRIMARY KEY,
        siteId TEXT NOT NULL,
        poiId TEXT,
        question TEXT NOT NULL,
        language TEXT NOT NULL,
        createdAt INTEGER NOT NULL
      )
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_pois_site_ord ON pois(siteId, ord)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_segments_poi_ord ON segments(poiId, ord)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_qa_site_poi ON qa(siteId, poiId)',
    );
  }

  Future<String?> getSetting(String key) async {
    final rows = await _db.query(
      'settings',
      columns: const ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> setSetting(String key, String value) async {
    await _db.insert(
      'settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> close() => _db.close();
}
