class SummarySection {
  const SummarySection({required this.title, required this.body});
  final String title;
  final String body;

  factory SummarySection.fromJson(Map<String, dynamic> json) =>
      SummarySection(title: json['title'] as String, body: json['body'] as String);
}

class Summary {
  const Summary({
    required this.periodType,
    required this.periodStart,
    required this.content,
    required this.model,
    required this.generatedAt,
    required this.stale,
    this.sections = const [],
  });

  final String periodType;
  final DateTime periodStart;
  final String content;
  final String model;
  final DateTime generatedAt;
  final bool stale;
  final List<SummarySection> sections;

  factory Summary.fromJson(Map<String, dynamic> json) => Summary(
        periodType: json['period_type'] as String,
        periodStart: DateTime.parse(json['period_start'] as String),
        content: json['content'] as String,
        model: json['model'] as String,
        generatedAt: DateTime.parse(json['generated_at'] as String),
        stale: json['stale'] as bool? ?? false,
        sections: (json['sections'] as List<dynamic>? ?? const [])
            .map((item) => SummarySection.fromJson(item as Map<String, dynamic>))
            .toList(),
      );
}
