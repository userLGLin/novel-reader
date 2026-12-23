/// 音乐曲目（iTunes Search API 的 30 秒试听流）
class MusicTrack {
  final String id;
  final String title;
  final String artist;
  final String artworkUrl;
  final String previewUrl;
  final int durationMs;

  const MusicTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.artworkUrl,
    required this.previewUrl,
    required this.durationMs,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'artworkUrl': artworkUrl,
        'previewUrl': previewUrl,
        'durationMs': durationMs,
      };

  factory MusicTrack.fromJson(Map<String, dynamic> j) => MusicTrack(
        id: '${j['id']}',
        title: j['title'] as String? ?? '',
        artist: j['artist'] as String? ?? '',
        artworkUrl: j['artworkUrl'] as String? ?? '',
        previewUrl: j['previewUrl'] as String? ?? '',
        durationMs: j['durationMs'] as int? ?? 0,
      );
}