/// Standardized Track model returned by every music provider in Kuroasae.
class Track {
  const Track({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.artworkUrl,
    required this.duration,
    required this.provider,
    required this.trackUrl,
    this.streamUrl,
    this.localPath,
    this.extra,
  });

  final String id;
  final String title;
  final String artist;
  final String album;
  final String artworkUrl;
  final Duration duration;
  final String provider; // e.g. 'yt_music', 'piped', 'jiosaavn', 'audius', 'archive'
  final String trackUrl;
  final String? streamUrl;
  final String? localPath;
  final Map<String, dynamic>? extra;

  String get uniqueKey => '$provider:$id';

  bool get isDownloaded => localPath != null && localPath!.isNotEmpty;

  Track copyWith({
    String? id,
    String? title,
    String? artist,
    String? album,
    String? artworkUrl,
    Duration? duration,
    String? provider,
    String? trackUrl,
    String? streamUrl,
    String? localPath,
    Map<String, dynamic>? extra,
  }) {
    return Track(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      artworkUrl: artworkUrl ?? this.artworkUrl,
      duration: duration ?? this.duration,
      provider: provider ?? this.provider,
      trackUrl: trackUrl ?? this.trackUrl,
      streamUrl: streamUrl ?? this.streamUrl,
      localPath: localPath ?? this.localPath,
      extra: extra ?? this.extra,
    );
  }

  Map<String, dynamic> toDbMap() => {
        'unique_key': uniqueKey,
        'id': id,
        'provider': provider,
        'title': title,
        'artist': artist,
        'album': album,
        'artwork_url': artworkUrl,
        'duration_ms': duration.inMilliseconds,
        'track_url': trackUrl,
        'local_path': localPath,
      };

  factory Track.fromDbMap(Map<String, dynamic> map) {
    return Track(
      id: map['id'] as String,
      provider: map['provider'] as String,
      title: map['title'] as String,
      artist: map['artist'] as String,
      album: (map['album'] as String?) ?? '',
      artworkUrl: (map['artwork_url'] as String?) ?? '',
      duration: Duration(milliseconds: (map['duration_ms'] as int?) ?? 0),
      trackUrl: (map['track_url'] as String?) ?? '',
      localPath: map['local_path'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Track &&
          runtimeType == other.runtimeType &&
          uniqueKey == other.uniqueKey;

  @override
  int get hashCode => uniqueKey.hashCode;
}
