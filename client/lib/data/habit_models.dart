class HabitItem {
  const HabitItem({
    required this.id,
    required this.name,
    required this.kind,
    required this.active,
    this.cue,
    this.twoMinuteVersion,
    this.stackAfter,
    this.mantra,
    this.todayStatus,
    this.todayMinutes,
  });

  final String id;
  final String name;
  final String kind;
  final bool active;
  final String? cue;
  final String? twoMinuteVersion;
  final String? stackAfter;
  final String? mantra;
  final String? todayStatus;
  final int? todayMinutes;

  factory HabitItem.fromJson(Map<String, dynamic> json) => HabitItem(
        id: json['id'] as String,
        name: json['name'] as String,
        kind: json['kind'] as String,
        active: json['active'] as bool? ?? true,
        cue: json['cue'] as String?,
        twoMinuteVersion: json['two_minute_version'] as String?,
        stackAfter: json['stack_after'] as String?,
        mantra: json['mantra'] as String?,
        todayStatus: json['today_status'] as String?,
        todayMinutes: (json['today_minutes'] as num?)?.toInt(),
      );
}

class EnvironmentHabitItem {
  const EnvironmentHabitItem({
    required this.id,
    required this.label,
    required this.done,
  });

  final String id;
  final String label;
  final bool done;

  factory EnvironmentHabitItem.fromJson(Map<String, dynamic> json) =>
      EnvironmentHabitItem(
        id: json['id'] as String,
        label: json['label'] as String,
        done: json['done'] as bool? ?? false,
      );
}

class HabitOverview {
  const HabitOverview({
    required this.date,
    required this.votes,
    required this.twoMinuteCount,
    required this.urgeCount,
    required this.resistedCount,
    required this.habits,
    required this.environment,
    this.identityStatement,
  });

  final DateTime date;
  final String? identityStatement;
  final int votes;
  final int twoMinuteCount;
  final int urgeCount;
  final int resistedCount;
  final List<HabitItem> habits;
  final List<EnvironmentHabitItem> environment;

  factory HabitOverview.fromJson(Map<String, dynamic> json) => HabitOverview(
        date: DateTime.parse(json['date'] as String),
        identityStatement: json['identity_statement'] as String?,
        votes: (json['votes'] as num? ?? 0).toInt(),
        twoMinuteCount: (json['two_minute_count'] as num? ?? 0).toInt(),
        urgeCount: (json['urge_count'] as num? ?? 0).toInt(),
        resistedCount: (json['resisted_count'] as num? ?? 0).toInt(),
        habits: (json['habits'] as List<dynamic>? ?? const [])
            .map((item) => HabitItem.fromJson(item as Map<String, dynamic>))
            .toList(),
        environment: (json['environment'] as List<dynamic>? ?? const [])
            .map((item) =>
                EnvironmentHabitItem.fromJson(item as Map<String, dynamic>))
            .toList(),
      );
}

class HabitSummary {
  const HabitSummary({
    this.identityStatement,
    this.votes = 0,
    this.twoMinuteCount = 0,
    this.urgeCount = 0,
    this.resistedCount = 0,
    this.environmentCompleted = 0,
    this.environmentTotal = 0,
  });

  final String? identityStatement;
  final int votes;
  final int twoMinuteCount;
  final int urgeCount;
  final int resistedCount;
  final int environmentCompleted;
  final int environmentTotal;

  factory HabitSummary.fromJson(Map<String, dynamic> json) => HabitSummary(
        identityStatement: json['identity_statement'] as String?,
        votes: (json['votes'] as num? ?? 0).toInt(),
        twoMinuteCount: (json['two_minute_count'] as num? ?? 0).toInt(),
        urgeCount: (json['urge_count'] as num? ?? 0).toInt(),
        resistedCount: (json['resisted_count'] as num? ?? 0).toInt(),
        environmentCompleted:
            (json['environment_completed'] as num? ?? 0).toInt(),
        environmentTotal: (json['environment_total'] as num? ?? 0).toInt(),
      );
}
