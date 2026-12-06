import 'package:flutter_test/flutter_test.dart';
import 'package:kuroasae/core/utils/formatters.dart';
import 'package:kuroasae/data/repositories/unified_music_repo.dart';
import 'package:kuroasae/domain/models/track.dart';

void main() {
  test('formatDuration formats mm:ss and hh:mm:ss cleanly', () {
    expect(formatDuration(Duration.zero), '0:00');
    expect(formatDuration(const Duration(minutes: 3, seconds: 5)), '3:05');
    expect(
      formatDuration(const Duration(hours: 1, minutes: 4, seconds: 9)),
      '1:04:09',
    );
  });

  test('Track serializes and deserializes cleanly for SQLite', () {
    const track = Track(
      id: 'abc123',
      title: 'Unravel',
      artist: 'TK from Ling tosite sigure',
      album: 'Tokyo Ghoul',
      artworkUrl: 'https://example.com/art.jpg',
      duration: Duration(minutes: 3, seconds: 58),
      provider: 'yt_music',
      trackUrl: 'https://youtube.com/watch?v=abc123',
    );

    final restored = Track.fromDbMap(track.toDbMap());
    expect(restored.uniqueKey, 'yt_music:abc123');
    expect(restored.title, 'Unravel');
    expect(restored.duration, const Duration(minutes: 3, seconds: 58));
  });

  test('UnifiedMusicRepository defines prioritized multi-server defaults', () {
    final configs = UnifiedMusicRepository.defaultConfigs;
    expect(configs.length, 5);
    expect(configs.first.id, 'yt_music');
    expect(configs.where((c) => c.isEnabled).length, greaterThanOrEqualTo(3));
  });
}
