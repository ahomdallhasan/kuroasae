import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Background audio handler integrated with Android MediaSession,
/// Notification controls, and LockCachingAudioSource disk caching.
class KuroasaeAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  KuroasaeAudioHandler() {
    _init();
  }

  final AudioPlayer player = AudioPlayer();

  void Function()? onSkipNextRequested;
  void Function()? onSkipPreviousRequested;
  void Function()? onTrackCompleted;

  Future<void> _init() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    _trimAudioCacheIfNeeded();

    player.playbackEventStream.listen((event) {
      final playing = player.playing;
      playbackState.add(
        playbackState.value.copyWith(
          controls: [
            MediaControl.skipToPrevious,
            if (playing) MediaControl.pause else MediaControl.play,
            MediaControl.skipToNext,
          ],
          systemActions: const {
            MediaAction.seek,
            MediaAction.seekForward,
            MediaAction.seekBackward,
          },
          androidCompactActionIndices: const [0, 1, 2],
          processingState: switch (player.processingState) {
            ProcessingState.idle => AudioProcessingState.idle,
            ProcessingState.loading => AudioProcessingState.loading,
            ProcessingState.buffering => AudioProcessingState.buffering,
            ProcessingState.ready => AudioProcessingState.ready,
            ProcessingState.completed => AudioProcessingState.completed,
          },
          playing: playing,
          updatePosition: player.position,
          bufferedPosition: player.bufferedPosition,
          speed: player.speed,
        ),
      );

      if (player.processingState == ProcessingState.completed) {
        onTrackCompleted?.call();
      }
    });

    player.durationStream.listen((duration) {
      final current = mediaItem.value;
      if (current != null && duration != null && current.duration != duration) {
        mediaItem.add(current.copyWith(duration: duration));
      }
    });
  }

  Future<Directory> _cacheDir() async {
    final temp = await getTemporaryDirectory();
    final dir = Directory(p.join(temp.path, 'kuroasae_audio_cache'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _cacheFileForKey(String cacheKey) async {
    final dir = await _cacheDir();
    final safe = cacheKey.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return File(p.join(dir.path, '$safe.audio'));
  }

  Future<void> clearCachedAudio(String cacheKey) async {
    try {
      final f = await _cacheFileForKey(cacheKey);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  Future<void> loadAndPlayTrack({
    required String uri,
    required bool isLocalFile,
    required MediaItem item,
    Map<String, String>? headers,
    bool useDiskCache = true,
  }) async {
    mediaItem.add(item);

    final AudioSource source;
    if (isLocalFile) {
      source = AudioSource.file(uri);
    } else if (useDiskCache) {
      final cacheFile = await _cacheFileForKey(item.id);
      // ignore: experimental_member_use
      source = LockCachingAudioSource(
        Uri.parse(uri),
        headers: headers,
        cacheFile: cacheFile,
      );
    } else {
      source = AudioSource.uri(Uri.parse(uri), headers: headers);
    }

    await player.setAudioSource(source);
    await player.play();
  }

  Future<void> _trimAudioCacheIfNeeded() async {
    try {
      final dir = await _cacheDir();
      final files = await dir
          .list()
          .where((e) => e is File)
          .cast<File>()
          .toList();
      if (files.isEmpty) return;
      var totalBytes = 0;
      final stats = <(File, FileStat)>[];
      for (final f in files) {
        final st = await f.stat();
        totalBytes += st.size;
        stats.add((f, st));
      }
      const maxBytes = 400 * 1024 * 1024; // 400 MB LRU cap
      if (totalBytes <= maxBytes) return;
      stats.sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
      for (final entry in stats) {
        if (totalBytes <= maxBytes) break;
        totalBytes -= entry.$2.size;
        await entry.$1.delete();
      }
    } catch (_) {}
  }

  @override
  Future<void> play() => player.play();

  @override
  Future<void> pause() => player.pause();

  @override
  Future<void> seek(Duration position) => player.seek(position);

  @override
  Future<void> setSpeed(double speed) => player.setSpeed(speed);

  @override
  Future<void> skipToNext() async => onSkipNextRequested?.call();

  @override
  Future<void> skipToPrevious() async => onSkipPreviousRequested?.call();

  @override
  Future<void> stop() async {
    await player.stop();
    return super.stop();
  }
}
