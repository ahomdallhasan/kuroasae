import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/database/local_db.dart';
import '../../core/network/dio_client.dart';
import '../../domain/models/playlist.dart';
import '../../domain/models/track.dart';

class LibraryRepository {
  final Dio _dio = DioClient.instance;

  Future<void> upsertTrack(Track track) async {
    final db = await LocalDb.instance;
    final existing = await db.query(
      'tracks_cache',
      columns: ['local_path'],
      where: 'unique_key = ?',
      whereArgs: [track.uniqueKey],
      limit: 1,
    );
    final preservedLocalPath = existing.isNotEmpty
        ? existing.first['local_path'] as String?
        : null;
    final map = track.toDbMap();
    if (track.localPath == null && preservedLocalPath != null) {
      map['local_path'] = preservedLocalPath;
    }
    await db.insert(
      'tracks_cache',
      map,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Set<String>> getFavoriteKeys() async {
    final db = await LocalDb.instance;
    final rows = await db.query('favorites', columns: ['unique_key']);
    return rows.map((r) => r['unique_key'] as String).toSet();
  }

  Future<List<Track>> getFavorites() async {
    final db = await LocalDb.instance;
    final rows = await db.rawQuery('''
      SELECT t.* FROM tracks_cache t
      INNER JOIN favorites f ON t.unique_key = f.unique_key
      ORDER BY f.created_at DESC
    ''');
    return rows.map(Track.fromDbMap).toList();
  }

  Future<bool> toggleFavorite(Track track) async {
    await upsertTrack(track);
    final db = await LocalDb.instance;
    final exists = await db.query(
      'favorites',
      where: 'unique_key = ?',
      whereArgs: [track.uniqueKey],
      limit: 1,
    );
    if (exists.isNotEmpty) {
      await db.delete(
        'favorites',
        where: 'unique_key = ?',
        whereArgs: [track.uniqueKey],
      );
      return false;
    } else {
      await db.insert('favorites', {
        'unique_key': track.uniqueKey,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      });
      return true;
    }
  }

  Future<void> recordPlay(Track track) async {
    await upsertTrack(track);
    final db = await LocalDb.instance;
    await db.insert('listening_history', {
      'unique_key': track.uniqueKey,
      'played_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<List<Track>> getRecentTracks({int limit = 25}) async {
    final db = await LocalDb.instance;
    final rows = await db.rawQuery('''
      SELECT t.*, MAX(h.played_at) AS last_played
      FROM listening_history h
      INNER JOIN tracks_cache t ON t.unique_key = h.unique_key
      GROUP BY t.unique_key
      ORDER BY last_played DESC
      LIMIT ?
    ''', [limit]);
    return rows.map(Track.fromDbMap).toList();
  }

  Future<List<UserPlaylist>> getPlaylists() async {
    final db = await LocalDb.instance;
    final rows = await db.rawQuery('''
      SELECT p.*, COUNT(pt.unique_key) AS track_count
      FROM playlists p
      LEFT JOIN playlist_tracks pt ON p.id = pt.playlist_id
      GROUP BY p.id
      ORDER BY p.created_at DESC
    ''');
    return rows.map(UserPlaylist.fromDbMap).toList();
  }

  Future<int> createPlaylist(String name, {String? coverUrl}) async {
    final db = await LocalDb.instance;
    return db.insert('playlists', {
      'name': name.trim(),
      'cover_url': coverUrl,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> deletePlaylist(int playlistId) async {
    final db = await LocalDb.instance;
    await db.delete(
      'playlist_tracks',
      where: 'playlist_id = ?',
      whereArgs: [playlistId],
    );
    await db.delete('playlists', where: 'id = ?', whereArgs: [playlistId]);
  }

  Future<void> addTrackToPlaylist(int playlistId, Track track) async {
    await upsertTrack(track);
    final db = await LocalDb.instance;
    await db.insert(
      'playlist_tracks',
      {
        'playlist_id': playlistId,
        'unique_key': track.uniqueKey,
        'position': 0,
        'added_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    if (track.artworkUrl.isNotEmpty) {
      await db.rawUpdate(
        'UPDATE playlists SET cover_url = COALESCE(cover_url, ?) WHERE id = ?',
        [track.artworkUrl, playlistId],
      );
    }
  }

  Future<int> saveImportedPlaylist({
    required String name,
    required List<Track> tracks,
  }) async {
    final cover = tracks
        .map((t) => t.artworkUrl)
        .firstWhere((u) => u.isNotEmpty, orElse: () => '');
    final playlistId = await createPlaylist(
      name,
      coverUrl: cover.isEmpty ? null : cover,
    );
    final db = await LocalDb.instance;
    final baseTime = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < tracks.length; i++) {
      final track = tracks[i];
      await upsertTrack(track);
      await db.insert(
        'playlist_tracks',
        {
          'playlist_id': playlistId,
          'unique_key': track.uniqueKey,
          'position': i,
          'added_at': baseTime - i,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
    return playlistId;
  }

  Future<void> removeTrackFromPlaylist(int playlistId, String uniqueKey) async {
    final db = await LocalDb.instance;
    await db.delete(
      'playlist_tracks',
      where: 'playlist_id = ? AND unique_key = ?',
      whereArgs: [playlistId, uniqueKey],
    );
  }

  Future<List<Track>> getPlaylistTracks(int playlistId) async {
    final db = await LocalDb.instance;
    final rows = await db.rawQuery('''
      SELECT t.* FROM tracks_cache t
      INNER JOIN playlist_tracks pt ON t.unique_key = pt.unique_key
      WHERE pt.playlist_id = ?
      ORDER BY pt.added_at DESC
    ''', [playlistId]);
    return rows.map(Track.fromDbMap).toList();
  }

  Future<List<Track>> getDownloadedTracks() async {
    final db = await LocalDb.instance;
    final rows = await db.query(
      'tracks_cache',
      where: 'local_path IS NOT NULL AND local_path != ""',
    );
    final verified = <Track>[];
    for (final row in rows) {
      final track = Track.fromDbMap(row);
      if (track.localPath != null && await File(track.localPath!).exists()) {
        verified.add(track);
      }
    }
    return verified;
  }

  Future<Track> downloadTrack(
    Track track,
    String streamUrl, {
    Map<String, String>? headers,
    void Function(double progress)? onProgress,
  }) async {
    final appDir = await getApplicationDocumentsDirectory();
    final dlDir = Directory(p.join(appDir.path, 'kuroasae_downloads'));
    if (!await dlDir.exists()) {
      await dlDir.create(recursive: true);
    }

    final safeId = track.uniqueKey.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final ext = streamUrl.toLowerCase().contains('.mp3') ? 'mp3' : 'm4a';
    final filePath = p.join(dlDir.path, '$safeId.$ext');

    if (streamUrl.contains('googlevideo.com')) {
      await _downloadInRangeChunks(
        streamUrl,
        filePath,
        headers: headers,
        onProgress: onProgress,
      );
    } else {
      await _dio.download(
        streamUrl,
        filePath,
        options: headers != null ? Options(headers: headers) : null,
        onReceiveProgress: (received, total) {
          if (total > 0) onProgress?.call(received / total);
        },
      );
    }

    final updated = track.copyWith(localPath: filePath);
    await upsertTrack(updated);
    return updated;
  }

  Future<void> _downloadInRangeChunks(
    String url,
    String filePath, {
    Map<String, String>? headers,
    void Function(double progress)? onProgress,
  }) async {
    const chunkSize = 512 * 1024;
    final outFile = File(filePath);
    final sink = outFile.openWrite();
    var start = 0;
    int? totalLength;

    try {
      while (totalLength == null || start < totalLength) {
        final end = totalLength == null
            ? start + chunkSize - 1
            : (start + chunkSize - 1).clamp(start, totalLength - 1);
        final res = await _dio.get<List<int>>(
          url,
          options: Options(
            responseType: ResponseType.bytes,
            headers: {
              ...?headers,
              'Range': 'bytes=$start-$end',
            },
          ),
        );
        final bytes = res.data ?? const <int>[];
        if (bytes.isEmpty) break;
        sink.add(bytes);

        final contentRange = res.headers.value('content-range');
        if (contentRange != null) {
          final slash = contentRange.lastIndexOf('/');
          if (slash >= 0) {
            totalLength =
                int.tryParse(contentRange.substring(slash + 1).trim()) ??
                    totalLength;
          }
        } else if (res.statusCode == 200) {
          totalLength = bytes.length;
        }

        start += bytes.length;
        if (totalLength != null && totalLength > 0) {
          onProgress?.call((start / totalLength).clamp(0.0, 1.0));
        }
        if (totalLength == null && bytes.length < chunkSize) break;
      }
      await sink.flush();
    } catch (e) {
      await sink.close();
      if (await outFile.exists()) await outFile.delete();
      rethrow;
    }
    await sink.close();
  }

  Future<void> deleteDownload(Track track) async {
    if (track.localPath != null) {
      final f = File(track.localPath!);
      if (await f.exists()) await f.delete();
    }
    final db = await LocalDb.instance;
    await db.update(
      'tracks_cache',
      {'local_path': null},
      where: 'unique_key = ?',
      whereArgs: [track.uniqueKey],
    );
  }

  Future<List<ServerConfig>> getServerConfigs() async {
    final db = await LocalDb.instance;
    final rows = await db.query('server_configs', orderBy: 'priority ASC');
    return rows.map(ServerConfig.fromDbMap).toList();
  }

  Future<void> saveServerConfigs(List<ServerConfig> configs) async {
    final db = await LocalDb.instance;
    final batch = db.batch();
    for (final cfg in configs) {
      batch.insert(
        'server_configs',
        cfg.toDbMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<CachedStreamRow?> getValidCachedStream(String uniqueKey) async {
    final db = await LocalDb.instance;
    final rows = await db.query(
      'stream_cache',
      where: 'unique_key = ?',
      whereArgs: [uniqueKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    final expiresAtMs = (row['expires_at_ms'] as int?) ?? 0;
    final nowWithBuffer =
        DateTime.now().add(const Duration(seconds: 60)).millisecondsSinceEpoch;
    if (expiresAtMs <= nowWithBuffer) {
      await db.delete(
        'stream_cache',
        where: 'unique_key = ?',
        whereArgs: [uniqueKey],
      );
      return null;
    }

    Map<String, String>? headers;
    final rawHeaders = row['headers_json'] as String?;
    if (rawHeaders != null && rawHeaders.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawHeaders) as Map<String, dynamic>;
        headers = decoded.map((k, v) => MapEntry(k, v.toString()));
      } catch (_) {}
    }

    return CachedStreamRow(
      streamUrl: row['stream_url'] as String,
      providerId: row['provider_id'] as String,
      providerName: row['provider_name'] as String,
      headers: headers,
      expiresAtMs: expiresAtMs,
    );
  }

  Future<void> saveCachedStream({
    required String uniqueKey,
    required String streamUrl,
    required String providerId,
    required String providerName,
    Map<String, String>? headers,
    required int expiresAtMs,
  }) async {
    final db = await LocalDb.instance;
    await db.insert(
      'stream_cache',
      {
        'unique_key': uniqueKey,
        'stream_url': streamUrl,
        'provider_id': providerId,
        'provider_name': providerName,
        'headers_json': headers != null ? jsonEncode(headers) : null,
        'expires_at_ms': expiresAtMs,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> invalidateCachedStream(String uniqueKey) async {
    final db = await LocalDb.instance;
    await db.delete(
      'stream_cache',
      where: 'unique_key = ?',
      whereArgs: [uniqueKey],
    );
  }
}

class CachedStreamRow {
  const CachedStreamRow({
    required this.streamUrl,
    required this.providerId,
    required this.providerName,
    required this.headers,
    required this.expiresAtMs,
  });

  final String streamUrl;
  final String providerId;
  final String providerName;
  final Map<String, String>? headers;
  final int expiresAtMs;
}
