import '../../data/day_period_models.dart';

String timeLabel(TimelineActivity activity) {
  final local = activity.occurredAt.toLocal();
  switch (activity.timePrecision) {
    case 'minute':
      return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    case 'hour':
      return '${local.hour} 点左右';
    case 'period':
      return _periodLabel(activity.timeOfDay);
    case 'day':
      return '当天';
    default:
      return '未注明';
  }
}

String _periodLabel(String timeOfDay) {
  switch (timeOfDay) {
    case 'morning':
      return '上午';
    case 'afternoon':
      return '下午';
    case 'evening':
      return '晚上';
    case 'night':
      return '夜里';
    default:
      return '未注明';
  }
}

String groupOf(TimelineActivity activity) {
  if (const ['morning', 'afternoon', 'evening', 'night']
      .contains(activity.timeOfDay)) {
    return activity.timeOfDay;
  }
  if (activity.timeOfDay == 'unknown' || activity.timePrecision == 'day') {
    return 'unknown';
  }
  final hour = activity.occurredAt.toLocal().hour;
  if (hour >= 5 && hour < 12) return 'morning';
  if (hour >= 12 && hour < 18) return 'afternoon';
  if (hour >= 18 && hour < 23) return 'evening';
  return 'night';
}

String durationLabel(int? minutes) {
  if (minutes == null) return '';
  if (minutes < 60) return '$minutes 分钟';
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return rest == 0 ? '$hours 小时' : '$hours 小时 $rest 分钟';
}
