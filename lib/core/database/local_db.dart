import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../data/repositories/unified_music_repo.dart';

class LocalDb {
  LocalDb._();

  static Database? _db;

  static Future<Database> get instance async {
    if (_db != null) return _db!;
    final dbDir = await getDatabasesPath();
    final path = p.join(dbDir, 'kuroasae.db');
    _db = await openDatabase(
      path,
      version: 3,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE tracks_cache (
            unique_key TEXT PRIMARY KEY,
            id TEXT NOT NULL,
            provider TEXT NOT NULL,
            title TEXT NOT NULL,
            artist TEXT NOT NULL,
            album TEXT,
            artwork_url TEXT,
            duration_ms INTEGER NOT NULL DEFAULT 0,
            track_url TEXT,
            local_path TEXT
          )
        ''');

        await db.execute('''
          CREATE TABLE favorites (
            unique_key TEXT PRIMARY KEY,
            created_at INTEGER NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE playlists (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            cover_url TEXT,
            created_at INTEGER NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE playlist_tracks (
            playlist_id INTEGER NOT NULL,
            unique_key TEXT NOT NULL,
            position INTEGER NOT NULL DEFAULT 0,
            added_at INTEGER NOT NULL,
            PRIMARY KEY (playlist_id, unique_key)
          )
        ''');

        await db.execute('''
          CREATE TABLE listening_history (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            unique_key TEXT NOT NULL,
            played_at INTEGER NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE server_configs (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            subtitle TEXT NOT NULL,
            priority INTEGER NOT NULL,
            is_enabled INTEGER NOT NULL DEFAULT 1,
            custom_base_url TEXT
          )
        ''');

        await _createStreamCacheTable(db);

        for (final cfg in UnifiedMusicRepository.defaultConfigs) {
          await db.insert(
            'server_configs',
            cfg.toDbMap(),
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createStreamCacheTable(db);
        }
        if (oldVersion < 3) {
          await db.delete('stream_cache');
        }
      },
    );
    return _db!;
  }

  static Future<void> _createStreamCacheTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS stream_cache (
        unique_key TEXT PRIMARY KEY,
        stream_url TEXT NOT NULL,
        provider_id TEXT NOT NULL,
        provider_name TEXT NOT NULL,
        headers_json TEXT,
        expires_at_ms INTEGER NOT NULL
      )
    ''');
  }
}
