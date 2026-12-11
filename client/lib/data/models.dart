class User {
  const User({
    required this.id,
    required this.email,
    required this.timezone,
    this.dayWindowStart,
    this.dayWindowEnd,
  });

  final String id;
  final String email;
  final String timezone;
  final String? dayWindowStart;
  final String? dayWindowEnd;

  factory User.fromJson(Map<String, dynamic> json) => User(
        id: json['id'] as String,
        email: json['email'] as String,
        timezone: json['timezone'] as String,
        dayWindowStart: json['day_window_start'] as String?,
        dayWindowEnd: json['day_window_end'] as String?,
      );
}

class AuthTokens {
  const AuthTokens({required this.accessToken, required this.refreshToken});

  final String accessToken;
  final String refreshToken;

  Map<String, dynamic> toJson() => {
        'access_token': accessToken,
        'refresh_token': refreshToken,
      };

  factory AuthTokens.fromJson(Map<String, dynamic> json) => AuthTokens(
        accessToken: json['access_token'] as String,
        refreshToken: json['refresh_token'] as String,
      );
}

class AuthSession {
  const AuthSession({required this.user, required this.tokens});

  final User user;
  final AuthTokens tokens;

  factory AuthSession.fromJson(Map<String, dynamic> json) => AuthSession(
        user: User.fromJson(json['user'] as Map<String, dynamic>),
        tokens: AuthTokens.fromJson(json),
      );
}

class ActivityComponent {
  const ActivityComponent({required this.label, required this.role});

  final String label;
  final String role;

  factory ActivityComponent.fromJson(Map<String, dynamic> json) =>
      ActivityComponent(label: json['label'] as String, role: json['role'] as String);
}

class Activity {
  const Activity({
    required this.id,
    required this.occurredAt,
    required this.timeOfDay,
    required this.title,
    required this.behaviorKind,
    required this.category,
    required this.tags,
    required this.components,
    required this.outcomes,
    required this.intensity,
    required this.source,
    required this.version,
    this.timePrecision = 'period',
    this.behaviorKey,
    this.isTrivial = false,
    this.durationMinutes,
    this.moodScore,
    this.moodLabel,
    this.valence,
    this.detail,
  });

  final String id;
  final DateTime occurredAt;
  final String timeOfDay;
  final String title;
  final String behaviorKind;
  final String category;
  final List<String> tags;
  final List<ActivityComponent> components;
  final List<String> outcomes;
  final String intensity;
  final String source;
  final int version;
  final String timePrecision;
  final String? behaviorKey;
  final bool isTrivial;
  final int? durationMinutes;
  final int? moodScore;
  final String? moodLabel;
  final String? valence;
  final String? detail;

  factory Activity.fromJson(Map<String, dynamic> json) => Activity(
        id: json['id'] as String,
        occurredAt: DateTime.parse(json['occurred_at'] as String),
        timeOfDay: json['time_of_day'] as String,
        title: json['title'] as String,
        behaviorKind: json['behavior_kind'] as String,
        category: json['category'] as String,
        tags: (json['tags'] as List<dynamic>? ?? const []).cast<String>(),
        components: (json['components'] as List<dynamic>? ?? const [])
            .map((item) => ActivityComponent.fromJson(item as Map<String, dynamic>))
            .toList(),
        outcomes: (json['outcomes'] as List<dynamic>? ?? const []).cast<String>(),
        intensity: json['intensity'] as String,
        source: json['source'] as String,
        version: json['version'] as int,
        timePrecision: (json['time_precision'] as String?) ?? 'period',
        behaviorKey: json['behavior_key'] as String?,
        isTrivial: (json['is_trivial'] as bool?) ?? false,
        durationMinutes: (json['duration_minutes'] as num?)?.toInt(),
        moodScore: (json['mood_score'] as num?)?.toInt(),
        moodLabel: json['mood_label'] as String?,
        valence: json['valence'] as String?,
        detail: json['detail'] as String?,
      );
}

class Entry {
  const Entry({
    required this.id,
    required this.rawText,
    required this.inputAt,
    required this.status,
    required this.activities,
  });

  final String id;
  final String rawText;
  final DateTime inputAt;
  final String status;
  final List<Activity> activities;

  factory Entry.fromJson(Map<String, dynamic> json) => Entry(
        id: json['id'] as String,
        rawText: json['raw_text'] as String,
        inputAt: DateTime.parse(json['input_at'] as String),
        status: json['status'] as String,
        activities: (json['activities'] as List<dynamic>)
            .map((item) => Activity.fromJson(item as Map<String, dynamic>))
            .toList(),
      );
}
