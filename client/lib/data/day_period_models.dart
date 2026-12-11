import 'habit_models.dart';

class CategoryStat {
  const CategoryStat({
    required this.category,
    required this.count,
    required this.durationMinutes,
  });

  final String category;
  final int count;
  final int durationMinutes;

  factory CategoryStat.fromJson(Map<String, dynamic> json) => CategoryStat(
        category: json['category'] as String,
        count: (json['count'] as num).toInt(),
        durationMinutes: (json['duration_minutes'] as num).toInt(),
      );
}

class DailyPlan {
  const DailyPlan({
    required this.id,
    required this.planDate,
    required this.title,
    required this.status,
    this.expectedMinutes,
    this.blocker,
    this.checkedAt,
  });

  final String id;
  final DateTime planDate;
  final String title;
  final String status;
  final int? expectedMinutes;
  final String? blocker;
  final DateTime? checkedAt;

  factory DailyPlan.fromJson(Map<String, dynamic> json) => DailyPlan(
        id: json['id'] as String,
        planDate: DateTime.parse(json['plan_date'] as String),
        title: json['title'] as String,
        status: json['status'] as String,
        expectedMinutes: (json['expected_minutes'] as num?)?.toInt(),
        blocker: json['blocker'] as String?,
        checkedAt: json['checked_at'] == null
            ? null
            : DateTime.parse(json['checked_at'] as String),
      );
}

class PlanSummary {
  const PlanSummary({
    this.planned = 0,
    this.done = 0,
    this.partial = 0,
    this.missed = 0,
    this.pending = 0,
    this.completionRate,
    this.topBlocker,
  });

  final int planned;
  final int done;
  final int partial;
  final int missed;
  final int pending;
  final double? completionRate;
  final String? topBlocker;

  factory PlanSummary.fromJson(Map<String, dynamic> json) => PlanSummary(
        planned: (json['planned'] as num? ?? 0).toInt(),
        done: (json['done'] as num? ?? 0).toInt(),
        partial: (json['partial'] as num? ?? 0).toInt(),
        missed: (json['missed'] as num? ?? 0).toInt(),
        pending: (json['pending'] as num? ?? 0).toInt(),
        completionRate: (json['completion_rate'] as num?)?.toDouble(),
        topBlocker: json['top_blocker'] as String?,
      );
}

class TimelineActivity {
  const TimelineActivity({
    required this.id, required this.entryId, required this.occurredAt,
    required this.timePrecision, required this.timeOfDay, required this.title,
    required this.behaviorKind, required this.category, required this.outcomes,
    required this.rawText, required this.inputAt,
    this.durationMinutes, this.valence, this.moodScore,
  });

  final String id;
  final String entryId;
  final DateTime occurredAt;
  final String timePrecision;
  final String timeOfDay;
  final String title;
  final String behaviorKind;
  final String category;
  final List<String> outcomes;
  final String rawText;
  final DateTime inputAt;
  final int? durationMinutes;
  final String? valence;
  final int? moodScore;

  factory TimelineActivity.fromJson(Map<String, dynamic> json) => TimelineActivity(
        id: json['id'] as String,
        entryId: json['entry_id'] as String,
        occurredAt: DateTime.parse(json['occurred_at'] as String),
        timePrecision: json['time_precision'] as String,
        timeOfDay: json['time_of_day'] as String,
        title: json['title'] as String,
        behaviorKind: json['behavior_kind'] as String,
        category: json['category'] as String,
        outcomes: (json['outcomes'] as List<dynamic>? ?? const []).cast<String>(),
        rawText: json['raw_text'] as String,
        inputAt: DateTime.parse(json['input_at'] as String),
        durationMinutes: (json['duration_minutes'] as num?)?.toInt(),
        valence: json['valence'] as String?,
        moodScore: (json['mood_score'] as num?)?.toInt(),
      );
}

class PendingEntry {
  const PendingEntry({required this.id, required this.rawText, required this.inputAt, required this.status});
  final String id;
  final String rawText;
  final DateTime inputAt;
  final String status;

  factory PendingEntry.fromJson(Map<String, dynamic> json) => PendingEntry(
        id: json['id'] as String,
        rawText: json['raw_text'] as String,
        inputAt: DateTime.parse(json['input_at'] as String),
        status: json['status'] as String,
      );
}

class WindowCategoryStat {
  const WindowCategoryStat({
    required this.category,
    required this.count,
    required this.durationMinutes,
  });

  final String category;
  final int count;
  final int durationMinutes;

  factory WindowCategoryStat.fromJson(Map<String, dynamic> json) =>
      WindowCategoryStat(
        category: json['category'] as String,
        count: (json['count'] as num? ?? 0).toInt(),
        durationMinutes: (json['duration_minutes'] as num? ?? 0).toInt(),
      );
}

class WindowStats {
  const WindowStats({
    required this.enabled,
    required this.start,
    required this.end,
    required this.totalMinutes,
    required this.recordedMinutes,
    required this.unrecordedMinutes,
    required this.overlapping,
    required this.unknownTimeCount,
    required this.outsideCount,
    required this.categories,
  });

  final bool enabled;
  final String start;
  final String end;
  final int totalMinutes;
  final int recordedMinutes;
  final int unrecordedMinutes;
  final bool overlapping;
  final int unknownTimeCount;
  final int outsideCount;
  final List<WindowCategoryStat> categories;

  factory WindowStats.fromJson(Map<String, dynamic> json) => WindowStats(
        enabled: json['enabled'] as bool? ?? false,
        start: json['start'] as String,
        end: json['end'] as String,
        totalMinutes: (json['total_minutes'] as num? ?? 0).toInt(),
        recordedMinutes: (json['recorded_minutes'] as num? ?? 0).toInt(),
        unrecordedMinutes: (json['unrecorded_minutes'] as num? ?? 0).toInt(),
        overlapping: json['overlapping'] as bool? ?? false,
        unknownTimeCount: (json['unknown_time_count'] as num? ?? 0).toInt(),
        outsideCount: (json['outside_count'] as num? ?? 0).toInt(),
        categories: (json['categories'] as List<dynamic>? ?? const [])
            .map((item) =>
                WindowCategoryStat.fromJson(item as Map<String, dynamic>))
            .toList(),
      );
}

class DayView {
  const DayView({
    required this.date, required this.didCount, required this.didNotCount,
    required this.totalDurationMinutes, required this.selfControlCount,
    required this.missedCount, required this.timeline, required this.pendingEntries,
    this.selfControlRate, this.moodAverage,
    this.categories = const [], this.missingDurationCount = 0, this.plan,
    this.window,
  });

  final DateTime date;
  final int didCount;
  final int didNotCount;
  final int totalDurationMinutes;
  final int selfControlCount;
  final int missedCount;
  final double? selfControlRate;
  final double? moodAverage;
  final List<TimelineActivity> timeline;
  final List<PendingEntry> pendingEntries;
  final List<CategoryStat> categories;
  final int missingDurationCount;
  final DailyPlan? plan;
  final WindowStats? window;

  factory DayView.fromJson(Map<String, dynamic> json) => DayView(
        date: DateTime.parse(json['date'] as String),
        didCount: (json['did_count'] as num).toInt(),
        didNotCount: (json['did_not_count'] as num).toInt(),
        totalDurationMinutes: (json['total_duration_minutes'] as num).toInt(),
        selfControlCount: (json['self_control_count'] as num).toInt(),
        missedCount: (json['missed_count'] as num).toInt(),
        selfControlRate: (json['self_control_rate'] as num?)?.toDouble(),
        moodAverage: (json['mood_average'] as num?)?.toDouble(),
        timeline: (json['timeline'] as List<dynamic>)
            .map((item) => TimelineActivity.fromJson(item as Map<String, dynamic>))
            .toList(),
        pendingEntries: (json['pending_entries'] as List<dynamic>? ?? const [])
            .map((item) => PendingEntry.fromJson(item as Map<String, dynamic>))
            .toList(),
        categories: (json['categories'] as List<dynamic>? ?? const [])
            .map((item) => CategoryStat.fromJson(item as Map<String, dynamic>))
            .toList(),
        missingDurationCount: (json['missing_duration_count'] as num? ?? 0).toInt(),
        plan: json['plan'] == null
            ? null
            : DailyPlan.fromJson(json['plan'] as Map<String, dynamic>),
        window: json['window'] == null
            ? null
            : WindowStats.fromJson(json['window'] as Map<String, dynamic>),
      );
}

class TimeOfDayCount {
  const TimeOfDayCount({required this.didCount, required this.didNotCount, required this.durationMinutes});
  final int didCount;
  final int didNotCount;
  final int durationMinutes;

  factory TimeOfDayCount.fromJson(Map<String, dynamic> json) => TimeOfDayCount(
        didCount: (json['did_count'] as num).toInt(),
        didNotCount: (json['did_not_count'] as num).toInt(),
        durationMinutes: (json['duration_minutes'] as num).toInt(),
      );
}

class TimeOfDayBreakdown {
  const TimeOfDayBreakdown({
    required this.morning, required this.afternoon, required this.evening,
    required this.night, required this.unknown,
  });
  final TimeOfDayCount morning;
  final TimeOfDayCount afternoon;
  final TimeOfDayCount evening;
  final TimeOfDayCount night;
  final TimeOfDayCount unknown;

  factory TimeOfDayBreakdown.fromJson(Map<String, dynamic> json) => TimeOfDayBreakdown(
        morning: TimeOfDayCount.fromJson(json['morning'] as Map<String, dynamic>),
        afternoon: TimeOfDayCount.fromJson(json['afternoon'] as Map<String, dynamic>),
        evening: TimeOfDayCount.fromJson(json['evening'] as Map<String, dynamic>),
        night: TimeOfDayCount.fromJson(json['night'] as Map<String, dynamic>),
        unknown: TimeOfDayCount.fromJson(json['unknown'] as Map<String, dynamic>),
      );
}

class TrendPoint {
  const TrendPoint({required this.periodStart, required this.didCount, required this.didNotCount, required this.durationMinutes});
  final DateTime periodStart;
  final int didCount;
  final int didNotCount;
  final int durationMinutes;

  factory TrendPoint.fromJson(Map<String, dynamic> json) => TrendPoint(
        periodStart: DateTime.parse(json['period_start'] as String),
        didCount: (json['did_count'] as num).toInt(),
        didNotCount: (json['did_not_count'] as num).toInt(),
        durationMinutes: (json['duration_minutes'] as num).toInt(),
      );
}

class PeriodSummary {
  const PeriodSummary({
    required this.didCount, required this.didNotCount, required this.totalDurationMinutes,
    required this.selfControlCount, required this.missedCount,
    this.selfControlRate, this.moodAverage,
  });
  final int didCount;
  final int didNotCount;
  final int totalDurationMinutes;
  final int selfControlCount;
  final int missedCount;
  final double? selfControlRate;
  final double? moodAverage;

  factory PeriodSummary.fromJson(Map<String, dynamic> json) => PeriodSummary(
        didCount: (json['did_count'] as num).toInt(),
        didNotCount: (json['did_not_count'] as num).toInt(),
        totalDurationMinutes: (json['total_duration_minutes'] as num).toInt(),
        selfControlCount: (json['self_control_count'] as num).toInt(),
        missedCount: (json['missed_count'] as num).toInt(),
        selfControlRate: (json['self_control_rate'] as num?)?.toDouble(),
        moodAverage: (json['mood_average'] as num?)?.toDouble(),
      );
}

class BehaviorStat {
  const BehaviorStat({
    required this.behaviorKey, required this.category, required this.didCount,
    required this.didNotCount, required this.durationMinutes,
    required this.previousDidCount, required this.previousDidNotCount,
    required this.previousDurationMinutes, required this.byTimeOfDay,
    required this.trend, this.lastOccurredAt,
  });
  final String behaviorKey;
  final String category;
  final int didCount;
  final int didNotCount;
  final int durationMinutes;
  final int previousDidCount;
  final int previousDidNotCount;
  final int previousDurationMinutes;
  final DateTime? lastOccurredAt;
  final TimeOfDayBreakdown byTimeOfDay;
  final List<TrendPoint> trend;

  int get totalCount => didCount + didNotCount;

  factory BehaviorStat.fromJson(Map<String, dynamic> json) => BehaviorStat(
        behaviorKey: json['behavior_key'] as String,
        category: json['category'] as String,
        didCount: (json['did_count'] as num).toInt(),
        didNotCount: (json['did_not_count'] as num).toInt(),
        durationMinutes: (json['duration_minutes'] as num).toInt(),
        previousDidCount: (json['previous_did_count'] as num).toInt(),
        previousDidNotCount: (json['previous_did_not_count'] as num).toInt(),
        previousDurationMinutes: (json['previous_duration_minutes'] as num).toInt(),
        lastOccurredAt: json['last_occurred_at'] == null
            ? null
            : DateTime.parse(json['last_occurred_at'] as String),
        byTimeOfDay: TimeOfDayBreakdown.fromJson(json['by_time_of_day'] as Map<String, dynamic>),
        trend: (json['trend'] as List<dynamic>)
            .map((item) => TrendPoint.fromJson(item as Map<String, dynamic>))
            .toList(),
      );
}

class PeriodStats {
  const PeriodStats({
    required this.type, required this.anchor, required this.start, required this.end,
    required this.previousStart, required this.previousEnd, required this.summary,
    required this.previous, required this.behaviors,
    this.categories = const [], this.missingDurationCount = 0,
    this.planSummary = const PlanSummary(),
    this.habitSummary = const HabitSummary(),
  });
  final String type;
  final DateTime anchor;
  final DateTime start;
  final DateTime end;
  final DateTime previousStart;
  final DateTime previousEnd;
  final PeriodSummary summary;
  final PeriodSummary previous;
  final List<BehaviorStat> behaviors;
  final List<CategoryStat> categories;
  final int missingDurationCount;
  final PlanSummary planSummary;
  final HabitSummary habitSummary;

  factory PeriodStats.fromJson(Map<String, dynamic> json) => PeriodStats(
        type: json['type'] as String,
        anchor: DateTime.parse(json['anchor'] as String),
        start: DateTime.parse(json['start'] as String),
        end: DateTime.parse(json['end'] as String),
        previousStart: DateTime.parse(json['previous_start'] as String),
        previousEnd: DateTime.parse(json['previous_end'] as String),
        summary: PeriodSummary.fromJson(json['summary'] as Map<String, dynamic>),
        previous: PeriodSummary.fromJson(json['previous'] as Map<String, dynamic>),
        behaviors: (json['behaviors'] as List<dynamic>)
            .map((item) => BehaviorStat.fromJson(item as Map<String, dynamic>))
            .toList(),
        categories: (json['categories'] as List<dynamic>? ?? const [])
            .map((item) => CategoryStat.fromJson(item as Map<String, dynamic>))
            .toList(),
        missingDurationCount: (json['missing_duration_count'] as num? ?? 0).toInt(),
        planSummary: json['plan_summary'] == null
            ? const PlanSummary()
            : PlanSummary.fromJson(json['plan_summary'] as Map<String, dynamic>),
        habitSummary: json['habit_summary'] == null
            ? const HabitSummary()
            : HabitSummary.fromJson(json['habit_summary'] as Map<String, dynamic>),
      );
}
