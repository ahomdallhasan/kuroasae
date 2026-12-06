import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';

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

  Future<void> loadAndPlayTrack({
    required String uri,
    required bool isLocalFile,
    required MediaItem item,
    Map<String, String>? headers,
  }) async {
    mediaItem.add(item);
    final source = isLocalFile
        ? AudioSource.file(uri)
        : AudioSource.uri(Uri.parse(uri), headers: headers);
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
  Future<void> skipToNext() async => onSkipNextRequested?.call();

  @override
  Future<void> skipToPrevious() async => onSkipPreviousRequested?.call();

  @override
  Future<void> stop() async {
    await player.stop();
    return super.stop();
  }
}
