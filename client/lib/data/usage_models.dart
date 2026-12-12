class UsageApp {
  const UsageApp({
    required this.package,
    required this.label,
    required this.category,
    required this.foregroundMinutes,
    required this.launchCount,
    this.lastUsedAt,
  });

  final String package;
  final String label;
  final String category;
  final int foregroundMinutes;
  final int launchCount;
  final DateTime? lastUsedAt;

  factory UsageApp.fromJson(Map<String, dynamic> json) => UsageApp(
        package: json['package'] as String,
        label: json['label'] as String,
        category: json['category'] as String? ?? 'other',
        foregroundMinutes: (json['foreground_minutes'] as num? ?? 0).toInt(),
        launchCount: (json['launch_count'] as num? ?? 0).toInt(),
        lastUsedAt: json['last_used_at'] == null
            ? null
            : DateTime.parse(json['last_used_at'] as String),
      );
}

class UsageDay {
  const UsageDay({
    required this.date,
    required this.synced,
    required this.shortVideoMinutes,
    required this.totalForegroundMinutes,
    required this.unlockCount,
    required this.recordedVideoMinutes,
    required this.apps,
    this.screenOnMinutes,
    this.firstUnlockAt,
  });

  final DateTime date;
  final bool synced;
  final int shortVideoMinutes;
  final int totalForegroundMinutes;
  final int unlockCount;
  final int? screenOnMinutes;
  final DateTime? firstUnlockAt;
  final int recordedVideoMinutes;
  final List<UsageApp> apps;

  factory UsageDay.fromJson(Map<String, dynamic> json) => UsageDay(
        date: DateTime.parse(json['date'] as String),
        synced: json['synced'] as bool? ?? false,
        shortVideoMinutes: (json['short_video_minutes'] as num? ?? 0).toInt(),
        totalForegroundMinutes:
            (json['total_foreground_minutes'] as num? ?? 0).toInt(),
        unlockCount: (json['unlock_count'] as num? ?? 0).toInt(),
        screenOnMinutes: (json['screen_on_minutes'] as num?)?.toInt(),
        firstUnlockAt: json['first_unlock_at'] == null
            ? null
            : DateTime.parse(json['first_unlock_at'] as String),
        recordedVideoMinutes:
            (json['recorded_video_minutes'] as num? ?? 0).toInt(),
        apps: (json['apps'] as List<dynamic>? ?? const [])
            .map((item) => UsageApp.fromJson(item as Map<String, dynamic>))
            .toList(),
      );
}

class UsageRangeDay {
  const UsageRangeDay({
    required this.date,
    required this.shortVideoMinutes,
    required this.unlockCount,
    required this.synced,
  });

  final DateTime date;
  final int shortVideoMinutes;
  final int unlockCount;
  final bool synced;

  factory UsageRangeDay.fromJson(Map<String, dynamic> json) => UsageRangeDay(
        date: DateTime.parse(json['date'] as String),
        shortVideoMinutes: (json['short_video_minutes'] as num? ?? 0).toInt(),
        unlockCount: (json['unlock_count'] as num? ?? 0).toInt(),
        synced: json['synced'] as bool? ?? false,
      );
}

class UsageRange {
  const UsageRange({
    required this.start,
    required this.end,
    required this.days,
    required this.totalShortVideoMinutes,
    required this.averageShortVideoMinutes,
    required this.totalUnlockCount,
  });

  final DateTime start;
  final DateTime end;
  final List<UsageRangeDay> days;
  final int totalShortVideoMinutes;
  final double averageShortVideoMinutes;
  final int totalUnlockCount;

  factory UsageRange.fromJson(Map<String, dynamic> json) => UsageRange(
        start: DateTime.parse(json['start'] as String),
        end: DateTime.parse(json['end'] as String),
        days: (json['days'] as List<dynamic>? ?? const [])
            .map((item) => UsageRangeDay.fromJson(item as Map<String, dynamic>))
            .toList(),
        totalShortVideoMinutes:
            (json['total_short_video_minutes'] as num? ?? 0).toInt(),
        averageShortVideoMinutes:
            (json['average_short_video_minutes'] as num? ?? 0).toDouble(),
        totalUnlockCount: (json['total_unlock_count'] as num? ?? 0).toInt(),
      );
}
