import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/network/dio_client.dart';
import '../../domain/interfaces/music_provider.dart';
import '../../domain/models/track.dart';

/// Direct JioSaavn API provider with pure-Dart DES-ECB stream URL decryption.
/// Zero third-party proxy mirrors needed — responds in ~250ms with 320kbps AAC.
class JioSaavnProvider implements MusicProvider {
  JioSaavnProvider({this.customBaseUrl});

  String? customBaseUrl;
  final Dio _dio = DioClient.instance;

  static const String _officialBase = 'https://www.jiosaavn.com/api.php';

  @override
  String get id => 'jiosaavn';

  @override
  String get displayName => 'Saavn HD';

  @override
  Future<List<Track>> search(String query, {int limit = 20}) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return const [];

    final base = (customBaseUrl != null && customBaseUrl!.trim().isNotEmpty)
        ? customBaseUrl!.trim()
        : _officialBase;

    final res = await _dio.get<dynamic>(
      base,
      queryParameters: {
        '__call': 'search.getResults',
        '_format': 'json',
        '_marker': '0',
        'ctx': 'web6dot0',
        'q': cleanQuery,
        'n': limit,
      },
    );

    final decoded = _asMap(res.data);
    final results = decoded?['results'] as List<dynamic>?;
    if (results == null || results.isEmpty) return const [];

    final tracks = <Track>[];
    for (final raw in results) {
      if (raw is! Map<String, dynamic>) continue;
      final parsed = _parseSong(raw);
      if (parsed != null) tracks.add(parsed);
    }
    return tracks;
  }

  @override
  Future<List<Track>> getTrending({int limit = 15}) async {
    return search('bangla hindi top hits', limit: limit);
  }

  @override
  Future<String?> getStreamUrl(Track track) async {
    if (track.provider == id &&
        track.streamUrl != null &&
        track.streamUrl!.isNotEmpty) {
      return track.streamUrl;
    }

    // Search with cleaned title + primary artist for best match
    final cleanTitle = track.title
        .replaceAll(RegExp(r'\(.*?\)|\[.*?\]'), '')
        .replaceAll(RegExp(r'official.*$', caseSensitive: false), '')
        .trim();
    final matches = await search('$cleanTitle ${track.artist}'.trim(), limit: 3);
    if (matches.isEmpty) {
      final titleOnly = await search(cleanTitle, limit: 3);
      if (titleOnly.isEmpty) return null;
      return titleOnly.first.streamUrl;
    }
    return matches.first.streamUrl;
  }

  @override
  Future<int> ping() async {
    final sw = Stopwatch()..start();
    final res = await _dio.get<dynamic>(
      _officialBase,
      queryParameters: {
        '__call': 'search.getResults',
        '_format': 'json',
        '_marker': '0',
        'ctx': 'web6dot0',
        'q': 'arijit',
        'n': '1',
      },
    );
    sw.stop();
    if (res.statusCode == 200) return sw.elapsedMilliseconds;
    throw Exception('Saavn returned HTTP ${res.statusCode}');
  }

  Map<String, dynamic>? _asMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is String && data.isNotEmpty) {
      final parsed = jsonDecode(data);
      if (parsed is Map<String, dynamic>) return parsed;
    }
    return null;
  }

  Track? _parseSong(Map<String, dynamic> raw) {
    final songId = (raw['id'] ?? '').toString();
    if (songId.isEmpty) return null;

    final title = _unescape((raw['song'] ?? raw['title'] ?? 'Unknown').toString());
    final artist = _unescape(
      (raw['primary_artists'] ?? raw['singers'] ?? 'Unknown Artist').toString(),
    );
    final album = _unescape((raw['album'] ?? '').toString());
    final artwork = (raw['image'] ?? '')
        .toString()
        .replaceAll('150x150', '500x500')
        .replaceAll('50x50', '500x500');
    final durationSec = int.tryParse((raw['duration'] ?? '0').toString()) ?? 0;

    final streamUrl = _resolveMediaUrl(raw);
    if (streamUrl == null || streamUrl.isEmpty) return null;

    return Track(
      id: songId,
      title: title,
      artist: artist.isEmpty ? 'Unknown Artist' : artist,
      album: album,
      artworkUrl: artwork,
      duration: Duration(seconds: durationSec),
      provider: id,
      trackUrl: (raw['perma_url'] ?? '').toString(),
      streamUrl: streamUrl,
    );
  }

  String? _resolveMediaUrl(Map<String, dynamic> raw) {
    final enc = (raw['encrypted_media_url'] ?? '').toString();
    final is320 = raw['320kbps']?.toString() == 'true';
    if (enc.isNotEmpty) {
      try {
        final decoded = _DesEcb.decryptBase64(enc, '38346591');
        if (is320) {
          return decoded.replaceAll('_96.mp4', '_320.mp4');
        }
        return decoded.replaceAll('_96.mp4', '_160.mp4');
      } catch (_) {}
    }
    final preview = (raw['media_preview_url'] ?? '').toString();
    if (preview.isNotEmpty) {
      return preview
          .replaceFirst('preview.saavncdn.com', 'aac.saavncdn.com')
          .replaceAll('_96_p.mp4', is320 ? '_320.mp4' : '_160.mp4');
    }
    return null;
  }

  String _unescape(String input) {
    return input
        .replaceAll('&quot;', '"')
        .replaceAll('&#039;', "'")
        .replaceAll('&amp;', '&');
  }
}

/// Pure-Dart DES-ECB decryptor for JioSaavn CDN URLs.
class _DesEcb {
  static const List<int> _ip = [
    58, 50, 42, 34, 26, 18, 10, 2,
    60, 52, 44, 36, 28, 20, 12, 4,
    62, 54, 46, 38, 30, 22, 14, 6,
    64, 56, 48, 40, 32, 24, 16, 8,
    57, 49, 41, 33, 25, 17, 9, 1,
    59, 51, 43, 35, 27, 19, 11, 3,
    61, 53, 45, 37, 29, 21, 13, 5,
    63, 55, 47, 39, 31, 23, 15, 7,
  ];
  static const List<int> _fp = [
    40, 8, 48, 16, 56, 24, 64, 32,
    39, 7, 47, 15, 55, 23, 63, 31,
    38, 6, 46, 14, 54, 22, 62, 30,
    37, 5, 45, 13, 53, 21, 61, 29,
    36, 4, 44, 12, 52, 20, 60, 28,
    35, 3, 43, 11, 51, 19, 59, 27,
    34, 2, 42, 10, 50, 18, 58, 26,
    33, 1, 41, 9, 49, 17, 57, 25,
  ];
  static const List<int> _e = [
    32, 1, 2, 3, 4, 5, 4, 5, 6, 7, 8, 9,
    8, 9, 10, 11, 12, 13, 12, 13, 14, 15, 16, 17,
    16, 17, 18, 19, 20, 21, 20, 21, 22, 23, 24, 25,
    24, 25, 26, 27, 28, 29, 28, 29, 30, 31, 32, 1,
  ];
  static const List<int> _p = [
    16, 7, 20, 21, 29, 12, 28, 17,
    1, 15, 23, 26, 5, 18, 31, 10,
    2, 8, 24, 14, 32, 27, 3, 9,
    19, 13, 30, 6, 22, 11, 4, 25,
  ];
  static const List<int> _pc1 = [
    57, 49, 41, 33, 25, 17, 9, 1, 58, 50, 42, 34, 26, 18,
    10, 2, 59, 51, 43, 35, 27, 19, 11, 3, 60, 52, 44, 36,
    63, 55, 47, 39, 31, 23, 15, 7, 62, 54, 46, 38, 30, 22,
    14, 6, 61, 53, 45, 37, 29, 21, 13, 5, 28, 20, 12, 4,
  ];
  static const List<int> _pc2 = [
    14, 17, 11, 24, 1, 5, 3, 28, 15, 6, 21, 10,
    23, 19, 12, 4, 26, 8, 16, 7, 27, 20, 13, 2,
    41, 52, 31, 37, 47, 55, 30, 40, 51, 45, 33, 48,
    44, 49, 39, 56, 34, 53, 46, 42, 50, 36, 29, 32,
  ];
  static const List<int> _shifts = [
    1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1,
  ];
  static const List<List<int>> _s = [
    [14,4,13,1,2,15,11,8,3,10,6,12,5,9,0,7,0,15,7,4,14,2,13,1,10,6,12,11,9,5,3,8,4,1,14,8,13,6,2,11,15,12,9,7,3,10,5,0,15,12,8,2,4,9,1,7,5,11,3,14,10,0,6,13],
    [15,1,8,14,6,11,3,4,9,7,2,13,12,0,5,10,3,13,4,7,15,2,8,14,12,0,1,10,6,9,11,5,0,14,7,11,10,4,13,1,5,8,12,6,9,3,2,15,13,8,10,1,3,15,4,2,11,6,7,12,0,5,14,9],
    [10,0,9,14,6,3,15,5,1,13,12,7,11,4,2,8,13,7,0,9,3,4,6,10,2,8,5,14,12,11,15,1,13,6,4,9,8,15,3,0,11,1,2,12,5,10,14,7,1,10,13,0,6,9,8,7,4,15,14,3,11,5,2,12],
    [7,13,14,3,0,6,9,10,1,2,8,5,11,12,4,15,13,8,11,5,6,15,0,3,4,7,2,12,1,10,14,9,10,6,9,0,12,11,7,13,15,1,3,14,5,2,8,4,3,15,0,6,10,1,13,8,9,4,5,11,12,7,2,14],
    [2,12,4,1,7,10,11,6,8,5,3,15,13,0,14,9,14,11,2,12,4,7,13,1,5,0,15,10,3,9,8,6,4,2,1,11,10,13,7,8,15,9,12,5,6,3,0,14,11,8,12,7,1,14,2,13,6,15,0,9,10,4,5,3],
    [12,1,10,15,9,2,6,8,0,13,3,4,14,7,5,11,10,15,4,2,7,12,9,5,6,1,13,14,0,11,3,8,9,14,15,5,2,8,12,3,7,0,4,10,1,13,11,6,4,3,2,12,9,5,15,10,11,14,1,7,6,0,8,13],
    [4,11,2,14,15,0,8,13,3,12,9,7,5,10,6,1,13,0,11,7,4,9,1,10,14,3,5,12,2,15,8,6,1,4,11,13,12,3,7,14,10,15,6,8,0,5,9,2,6,11,13,8,1,4,10,7,9,5,0,15,14,2,3,12],
    [13,2,8,4,6,15,11,1,10,9,3,14,5,0,12,7,1,15,13,8,10,3,7,4,12,5,6,11,0,14,9,2,7,11,4,1,9,12,14,2,0,6,10,13,15,3,5,8,2,1,14,7,4,10,8,13,15,12,9,0,3,5,6,11],
  ];

  static int _permute(int val, List<int> table, int srcBits) {
    var res = 0;
    for (var i = 0; i < table.length; i++) {
      final bitPos = srcBits - table[i];
      if (((val >> bitPos) & 1) == 1) {
        res |= 1 << (table.length - 1 - i);
      }
    }
    return res;
  }

  static List<int> _subKeys(Uint8List key) {
    var k64 = 0;
    for (final b in key) {
      k64 = (k64 << 8) | b;
    }
    final k56 = _permute(k64, _pc1, 64);
    var c = (k56 >> 28) & 0x0FFFFFFF;
    var d = k56 & 0x0FFFFFFF;
    final keys = <int>[];
    for (final s in _shifts) {
      c = ((c << s) | (c >> (28 - s))) & 0x0FFFFFFF;
      d = ((d << s) | (d >> (28 - s))) & 0x0FFFFFFF;
      keys.add(_permute((c << 28) | d, _pc2, 56));
    }
    return keys;
  }

  static int _f(int r, int k) {
    final er = _permute(r, _e, 32) ^ k;
    var out = 0;
    for (var i = 0; i < 8; i++) {
      final six = (er >> (42 - i * 6)) & 0x3F;
      final row = ((six & 0x20) >> 4) | (six & 0x01);
      final col = (six >> 1) & 0x0F;
      out = (out << 4) | _s[i][row * 16 + col];
    }
    return _permute(out, _p, 32);
  }

  static String decryptBase64(String b64, String keyStr) {
    final data = base64Decode(b64);
    final keys =
        _subKeys(Uint8List.fromList(utf8.encode(keyStr))).reversed.toList();
    final out = <int>[];
    for (var off = 0; off + 8 <= data.length; off += 8) {
      var block = 0;
      for (var i = 0; i < 8; i++) {
        block = (block << 8) | data[off + i];
      }
      final ip = _permute(block, _ip, 64);
      var l = (ip >> 32) & 0xFFFFFFFF;
      var r = ip & 0xFFFFFFFF;
      for (var round = 0; round < 16; round++) {
        final nextR = l ^ _f(r, keys[round]);
        l = r;
        r = nextR;
      }
      final fp = _permute((r << 32) | l, _fp, 64);
      for (var i = 7; i >= 0; i--) {
        out.add((fp >> (i * 8)) & 0xFF);
      }
    }
    if (out.isNotEmpty && out.last > 0 && out.last <= 8) {
      final pad = out.last;
      if (out.sublist(out.length - pad).every((b) => b == pad)) {
        out.removeRange(out.length - pad, out.length);
      }
    }
    return utf8.decode(out);
  }
}
