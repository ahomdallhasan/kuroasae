String formatDuration(Duration d) {
  if (d.inMilliseconds <= 0) return '0:00';
  final hours = d.inHours;
  final minutes = d.inMinutes.remainder(60);
  final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:$seconds';
  }
  return '$minutes:$seconds';
}

String providerBadge(String providerId) {
  switch (providerId) {
    case 'yt_music':
      return 'YT Music';
    case 'jiosaavn':
      return 'Saavn HD';
    case 'piped':
      return 'Piped';
    case 'audius':
      return 'Audius';
    case 'archive':
      return 'Archive';
    case 'local':
      return 'Offline';
    default:
      return providerId;
  }
}
