import '../models/track.dart';

/// Unified contract for every music source/server adapter in Kuroasae.
abstract class MusicProvider {
  String get id;
  String get displayName;

  /// Search tracks on this server/source.
  Future<List<Track>> search(String query, {int limit = 20});

  /// Fetch trending/recommended tracks for Home discovery.
  Future<List<Track>> getTrending({int limit = 15});

  /// Resolve a directly playable audio stream URL for [track].
  /// Returns null if this provider cannot resolve a stream right now.
  Future<String?> getStreamUrl(Track track);

  /// Health check returning latency in ms, or throws on failure.
  Future<int> ping();
}
