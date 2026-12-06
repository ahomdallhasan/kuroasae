import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';

import 'chunked_audio_source.dart';

/// Background audio handler integrated with Android MediaSession & Notification controls.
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

  Future<void> clearCachedAudio(String cacheKey) async {
    // No-op: chunked playback streams directly via Range requests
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
    } else if (uri.contains('googlevideo.com')) {
      // YouTube CDN URLs require bounded Range requests to avoid HTTP 403
      final mimeHint = uri.contains('mime=audio%2Fwebm') || uri.contains('mime=audio/webm')
          ? 'audio/webm'
          : 'audio/mp4';
      source = ChunkedRangeAudioSource(
        Uri.parse(uri),
        headers: headers,
        mimeTypeHint: mimeHint,
        tag: item,
      );
    } else {
      source = AudioSource.uri(Uri.parse(uri), headers: headers);
    }

    await player.setAudioSource(source);
    await player.play();
  }

  @override
  Future<void> play() => player.play();

  @override
  Future<void> pause() => player.pause();

  @override
  Future<void> seek(Duration position) => player.seek(position);

  @override
  Future<void> fastForward() async {
    final target = player.position + const Duration(seconds: 10);
    final dur = player.duration;
    await seek(dur != null && target > dur ? dur : target);
  }

  @override
  Future<void> rewind() async {
    final target = player.position - const Duration(seconds: 10);
    await seek(target < Duration.zero ? Duration.zero : target);
  }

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
