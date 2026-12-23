/// 音乐曲目（多音源聚合：酷我 / 网易云 / Audius / iTunes 试听）
class MusicTrack {
  final String id; // 全局唯一：'<source>:<sourceId>'
  final String title;
  final String artist;
  final String artworkUrl; // 封面地址，可为空
  final String previewUrl; // 可直接播放的地址；酷我需要播放前实时解析，这里为空
  final int durationMs;
  final String source; // kuwo / netease / audius / itunes；旧数据为空
  final String sourceId; // 各音源内部 ID

  const MusicTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.artworkUrl,
    required this.previewUrl,
    required this.durationMs,
    this.source = '',
    this.sourceId = '',
  });

  /// 播放前是否需要调用接口实时解析直链（酷我直链会过期）
  bool get needsResolve => source == 'kuwo' && sourceId.isNotEmpty;

  String get sourceLabel {
    switch (source) {
      case 'kuwo':
        return '酷我';
      case 'netease':
        return '网易云';
      case 'audius':
        return 'Audius';
      case 'itunes':
        return 'iTunes 试听';
      default:
        return '试听';
    }
  }

  MusicTrack copyWith({
    String? artworkUrl,
    String? previewUrl,
  }) =>
      MusicTrack(
        id: id,
        title: title,
        artist: artist,
        artworkUrl: artworkUrl ?? this.artworkUrl,
        previewUrl: previewUrl ?? this.previewUrl,
        durationMs: durationMs,
        source: source,
        sourceId: sourceId,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'artworkUrl': artworkUrl,
        'previewUrl': previewUrl,
        'durationMs': durationMs,
        'source': source,
        'sourceId': sourceId,
      };

  factory MusicTrack.fromJson(Map<String, dynamic> j) => MusicTrack(
        id: '${j['id']}',
        title: j['title'] as String? ?? '',
        artist: j['artist'] as String? ?? '',
        artworkUrl: j['artworkUrl'] as String? ?? '',
        previewUrl: j['previewUrl'] as String? ?? '',
        durationMs: j['durationMs'] as int? ?? 0,
        source: j['source'] as String? ?? '',
        sourceId: j['sourceId'] as String? ?? '',
      );
}
