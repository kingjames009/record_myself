import 'package:flutter/material.dart';

import '../../data/day_period_models.dart';

/// 统计页顶部的“问题卡”：把已记录数据直接翻译成一句结论。
class ProblemCard extends StatelessWidget {
  const ProblemCard({super.key, required this.stats});

  final PeriodStats stats;

  static const _slotLabels = {
    'morning': '早上',
    'afternoon': '下午',
    'evening': '晚上',
    'night': '夜里',
    'unknown': '未注明时段',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final known = stats.categories.fold<int>(
      0,
      (sum, item) => sum + item.durationMinutes,
    );
    final leisure = stats.categories
        .where((item) => item.category == '休息娱乐')
        .fold<int>(0, (sum, item) => sum + item.durationMinutes);

    BehaviorStat? top;
    BehaviorStat? topLeisure;
    for (final item in stats.behaviors) {
      if (item.durationMinutes <= 0) continue;
      if (top == null || item.durationMinutes > top.durationMinutes) top = item;
      if (item.category == '休息娱乐' &&
          (topLeisure == null || item.durationMinutes > topLeisure.durationMinutes)) {
        topLeisure = item;
      }
    }
    final problemBehavior = topLeisure ?? top;

    final slotMinutes = <String, int>{};
    void addSlot(String key, TimeOfDayCount count) {
      if (count.durationMinutes > 0) {
        slotMinutes[key] = (slotMinutes[key] ?? 0) + count.durationMinutes;
      }
    }

    if (problemBehavior != null) {
      addSlot('morning', problemBehavior.byTimeOfDay.morning);
      addSlot('afternoon', problemBehavior.byTimeOfDay.afternoon);
      addSlot('evening', problemBehavior.byTimeOfDay.evening);
      addSlot('night', problemBehavior.byTimeOfDay.night);
      addSlot('unknown', problemBehavior.byTimeOfDay.unknown);
    }
    String? problemSlot;
    var problemSlotMinutes = 0;
    for (final entry in slotMinutes.entries) {
      if (entry.value > problemSlotMinutes) {
        problemSlot = entry.key;
        problemSlotMinutes = entry.value;
      }
    }

    final plan = stats.planSummary;
    final slotRatio = known > 0 ? problemSlotMinutes / known : null;
    final headline = _headline(
      known,
      problemBehavior,
      problemSlot,
      problemSlotMinutes,
      slotRatio,
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '本周事实',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '本周投了 ${stats.habitSummary.votes} 票 · '
            '两分钟启动 ${stats.habitSummary.twoMinuteCount} 次',
            key: const Key('identityVotesLine'),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (stats.habitSummary.shortVideoMinutes > 0)
            Text(
              '手机统计短视频 ${stats.habitSummary.shortVideoMinutes} 分钟，'
              '你记录 ${stats.habitSummary.recordedVideoMinutes} 分钟',
              style: theme.textTheme.bodySmall,
            ),
          Text(
            headline,
            key: const Key('problemHeadline'),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 8),
          if (known > 0)
            Text(
              '娱乐 $leisure 分钟 · 最耗时 ${problemBehavior?.behaviorKey ?? '—'} '
              '${problemBehavior?.durationMinutes ?? 0} 分钟',
              style: theme.textTheme.bodySmall,
            ),
          Text(
            '未记录时长 ${stats.missingDurationCount} 条',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          Text(
            plan.planned > 0
                ? '计划 ${plan.planned} 件 · 完成 ${plan.done} · '
                    '逃避 ${plan.missed + plan.partial}'
                    '${plan.topBlocker == null ? '' : '（${plan.topBlocker}）'}'
                : '还没设「今天最重要的一件事」',
            style: theme.textTheme.bodySmall,
          ),
          if (stats.habitSummary.twoMinuteCount > 0 ||
              stats.habitSummary.urgeCount > 0 ||
              stats.habitSummary.environmentTotal > 0)
            Text(
              '启动 ${stats.habitSummary.twoMinuteCount} 次 · '
              '冲动 ${stats.habitSummary.urgeCount} 次 · '
              '环境 ${stats.habitSummary.environmentCompleted}/'
              '${stats.habitSummary.environmentTotal} · '
              '身份票 ${stats.habitSummary.votes}',
              style: theme.textTheme.bodySmall,
            ),
        ],
      ),
    );
  }

  String _headline(
    int known,
    BehaviorStat? top,
    String? slot,
    int slotMinutes,
    double? ratio,
  ) {
    if (known == 0) return '本期还没有可统计的时长';
    final slotLabel = _slotLabels[slot];
    if (top != null && slotLabel != null && slotMinutes > 0) {
      final percent = ratio == null ? '' : '，占已记录时间 ${(ratio * 100).round()}%';
      return '$slotLabel${top.behaviorKey} $slotMinutes 分钟$percent';
    }
    if (top != null) {
      return '最耗时：${top.behaviorKey} ${top.durationMinutes} 分钟';
    }
    return '已记录 $known 分钟，暂时没有明显的问题行为';
  }
}
