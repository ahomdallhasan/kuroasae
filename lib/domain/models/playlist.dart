class UserPlaylist {
  const UserPlaylist({
    required this.id,
    required this.name,
    required this.createdAt,
    this.coverUrl,
    this.trackCount = 0,
  });

  final int id;
  final String name;
  final DateTime createdAt;
  final String? coverUrl;
  final int trackCount;

  factory UserPlaylist.fromDbMap(Map<String, dynamic> map) {
    return UserPlaylist(
      id: map['id'] as int,
      name: map['name'] as String,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (map['created_at'] as int?) ?? 0,
      ),
      coverUrl: map['cover_url'] as String?,
      trackCount: (map['track_count'] as int?) ?? 0,
    );
  }
}

class ServerConfig {
  const ServerConfig({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.priority,
    required this.isEnabled,
    this.customBaseUrl,
    this.lastLatencyMs,
    this.isHealthy,
    this.lastError,
  });

  final String id;
  final String name;
  final String subtitle;
  final int priority;
  final bool isEnabled;
  final String? customBaseUrl;
  final int? lastLatencyMs;
  final bool? isHealthy;
  final String? lastError;

  ServerConfig copyWith({
    int? priority,
    bool? isEnabled,
    String? customBaseUrl,
    int? lastLatencyMs,
    bool? isHealthy,
    String? lastError,
  }) {
    return ServerConfig(
      id: id,
      name: name,
      subtitle: subtitle,
      priority: priority ?? this.priority,
      isEnabled: isEnabled ?? this.isEnabled,
      customBaseUrl: customBaseUrl ?? this.customBaseUrl,
      lastLatencyMs: lastLatencyMs ?? this.lastLatencyMs,
      isHealthy: isHealthy ?? this.isHealthy,
      lastError: lastError,
    );
  }

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'name': name,
        'subtitle': subtitle,
        'priority': priority,
        'is_enabled': isEnabled ? 1 : 0,
        'custom_base_url': customBaseUrl,
      };

  factory ServerConfig.fromDbMap(Map<String, dynamic> map) {
    return ServerConfig(
      id: map['id'] as String,
      name: map['name'] as String,
      subtitle: (map['subtitle'] as String?) ?? '',
      priority: (map['priority'] as int?) ?? 99,
      isEnabled: ((map['is_enabled'] as int?) ?? 1) == 1,
      customBaseUrl: map['custom_base_url'] as String?,
    );
  }
}

class LyricLine {
  const LyricLine({
    required this.timestamp,
    required this.text,
  });

  final Duration timestamp;
  final String text;
}
