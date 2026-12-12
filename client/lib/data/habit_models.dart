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
    this.scene = 'anytime',
    this.sortOrder = 0,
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
  final String scene;
  final int sortOrder;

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
        scene: json['scene'] as String? ?? 'anytime',
        sortOrder: (json['sort_order'] as num? ?? 0).toInt(),
      );
}

class EnvironmentHabitItem {
  const EnvironmentHabitItem({
    required this.id,
    required this.label,
    required this.done,
    this.configured = false,
    this.configuredAt,
  });

  final String id;
  final String label;
  final bool done;
  final bool configured;
  final DateTime? configuredAt;

  factory EnvironmentHabitItem.fromJson(Map<String, dynamic> json) =>
      EnvironmentHabitItem(
        id: json['id'] as String,
        label: json['label'] as String,
        done: json['done'] as bool? ?? false,
        configured: json['configured'] as bool? ?? false,
        configuredAt: json['configured_at'] == null
            ? null
            : DateTime.parse(json['configured_at'] as String),
      );
}

class TodayUsage {
  const TodayUsage({
    this.synced = false,
    this.shortVideoMinutes = 0,
    this.unlockCount = 0,
  });

  final bool synced;
  final int shortVideoMinutes;
  final int unlockCount;

  factory TodayUsage.fromJson(Map<String, dynamic> json) => TodayUsage(
        synced: json['synced'] as bool? ?? false,
        shortVideoMinutes: (json['short_video_minutes'] as num? ?? 0).toInt(),
        unlockCount: (json['unlock_count'] as num? ?? 0).toInt(),
      );
}

class VotesBreakdown {
  const VotesBreakdown({
    this.habits = 0,
    this.urges = 0,
    this.environment = 0,
    this.plans = 0,
  });

  final int habits;
  final int urges;
  final int environment;
  final int plans;

  factory VotesBreakdown.fromJson(Map<String, dynamic> json) => VotesBreakdown(
        habits: (json['habits'] as num? ?? 0).toInt(),
        urges: (json['urges'] as num? ?? 0).toInt(),
        environment: (json['environment'] as num? ?? 0).toInt(),
        plans: (json['plans'] as num? ?? 0).toInt(),
      );
}

class WeekReview {
  const WeekReview({this.done = false, this.itemId, this.note});
  final bool done;
  final String? itemId;
  final String? note;

  factory WeekReview.fromJson(Map<String, dynamic> json) => WeekReview(
        done: json['done'] as bool? ?? false,
        itemId: json['item_id'] as String?,
        note: json['note'] as String?,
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
    this.votesBreakdown = const VotesBreakdown(),
    this.todayUsage = const TodayUsage(),
    this.weekReview = const WeekReview(),
  });

  final DateTime date;
  final String? identityStatement;
  final int votes;
  final int twoMinuteCount;
  final int urgeCount;
  final int resistedCount;
  final List<HabitItem> habits;
  final List<EnvironmentHabitItem> environment;
  final VotesBreakdown votesBreakdown;
  final TodayUsage todayUsage;
  final WeekReview weekReview;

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
        votesBreakdown: json['votes_breakdown'] == null
            ? const VotesBreakdown()
            : VotesBreakdown.fromJson(
                json['votes_breakdown'] as Map<String, dynamic>),
        todayUsage: json['today_usage'] == null
            ? const TodayUsage()
            : TodayUsage.fromJson(json['today_usage'] as Map<String, dynamic>),
        weekReview: json['week_review'] == null
            ? const WeekReview()
            : WeekReview.fromJson(json['week_review'] as Map<String, dynamic>),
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
    this.shortVideoMinutes = 0,
    this.unlockCount = 0,
    this.recordedVideoMinutes = 0,
    this.planDoneCount = 0,
  });

  final String? identityStatement;
  final int votes;
  final int twoMinuteCount;
  final int urgeCount;
  final int resistedCount;
  final int environmentCompleted;
  final int environmentTotal;
  final int shortVideoMinutes;
  final int unlockCount;
  final int recordedVideoMinutes;
  final int planDoneCount;

  factory HabitSummary.fromJson(Map<String, dynamic> json) => HabitSummary(
        identityStatement: json['identity_statement'] as String?,
        votes: (json['votes'] as num? ?? 0).toInt(),
        twoMinuteCount: (json['two_minute_count'] as num? ?? 0).toInt(),
        urgeCount: (json['urge_count'] as num? ?? 0).toInt(),
        resistedCount: (json['resisted_count'] as num? ?? 0).toInt(),
        environmentCompleted:
            (json['environment_completed'] as num? ?? 0).toInt(),
        environmentTotal: (json['environment_total'] as num? ?? 0).toInt(),
        shortVideoMinutes:
            (json['short_video_minutes'] as num? ?? 0).toInt(),
        unlockCount: (json['unlock_count'] as num? ?? 0).toInt(),
        recordedVideoMinutes:
            (json['recorded_video_minutes'] as num? ?? 0).toInt(),
        planDoneCount: (json['plan_done_count'] as num? ?? 0).toInt(),
      );
}
