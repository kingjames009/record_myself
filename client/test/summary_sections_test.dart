import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/summary_models.dart';

void main() {
  test('parses summary sections', () {
    final summary = Summary.fromJson({
      'period_type': 'week',
      'period_start': '2026-11-16',
      'content': '【上期对照】无\n【本期事实】晚上刷短视频 4 次。',
      'sections': [
        {'title': '上期对照', 'body': '无'},
        {'title': '本期事实', 'body': '晚上刷短视频 4 次。'},
      ],
      'model': 'deepseek-chat',
      'generated_at': '2026-11-18T02:30:00Z',
      'stale': false,
    });
    expect(summary.sections, hasLength(2));
    expect(summary.sections.first.title, '上期对照');
  });

  test('defaults to empty sections when missing', () {
    final summary = Summary.fromJson({
      'period_type': 'week',
      'period_start': '2026-11-16',
      'content': '旧总结纯文本',
      'model': 'deepseek-chat',
      'generated_at': '2026-11-18T02:30:00Z',
      'stale': false,
    });
    expect(summary.sections, isEmpty);
  });
}
