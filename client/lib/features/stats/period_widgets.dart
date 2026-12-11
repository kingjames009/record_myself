import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../data/day_period_models.dart';
import '../day/timeline.dart';
import 'behavior_detail_sheet.dart';
import 'stats_logic.dart';

const Color _soft = Color(0xFF96A29C);
const Color _muted = Color(0xFF6F7C76);
const Color _hairline = Color(0xFFEDF2EF);
const Color _down = Color(0xFFC9483B);
const Color _new = Color(0xFFD9862F);
const Color _barIdle = Color(0xFFD9E8E2);

const TextStyle _sectionStyle = TextStyle(
  fontSize: 11,
  fontWeight: FontWeight.w600,
  letterSpacing: 0.5,
  color: _soft,
);

class StatsTabBar extends StatelessWidget {
  const StatsTabBar({super.key, required this.type, required this.onChanged});

  final String type;
  final ValueChanged<String> onChanged;

  static const _tabs = <({String type, String label})>[
    (type: 'day', label: '日'),
    (type: 'week', label: '周'),
    (type: 'month', label: '月'),
    (type: 'year', label: '年'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF4F1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          for (final tab in _tabs)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1),
                child: Material(
                  color: tab.type == type
                      ? theme.colorScheme.surface
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    key: Key('statsTab-${tab.type}'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => onChanged(tab.type),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        tab.label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: tab.type == type
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: tab.type == type
                              ? theme.colorScheme.onSurface
                              : _muted,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// `‹ label ›` with an optional "back to this period" action on the right.
class PeriodNavigator extends StatelessWidget {
  const PeriodNavigator({
    super.key,
    required this.label,
    required this.canGoNext,
    required this.onPrev,
    required this.onNext,
    required this.onReset,
    this.resetLabel,
  });

  final String label;
  final bool canGoNext;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final VoidCallback onReset;
  final String? resetLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: 40,
      child: Row(
        children: [
          IconButton(
            key: const Key('periodPrev'),
            onPressed: onPrev,
            icon: const Icon(Icons.chevron_left, size: 20),
            color: _muted,
            tooltip: '上一期',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 32, height: 32),
          ),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          IconButton(
            key: const Key('periodNext'),
            onPressed: canGoNext ? onNext : null,
            icon: const Icon(Icons.chevron_right, size: 20),
            color: _muted,
            tooltip: '下一期',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 32, height: 32),
          ),
          const Spacer(),
          if (resetLabel != null)
            TextButton(
              key: const Key('periodReset'),
              onPressed: onReset,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                resetLabel!,
                style: TextStyle(
                  fontSize: 11,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

/// One-line period summary: `{did} 次 · {minutes} 分钟 · 自律 {self} · 情绪 {mood}`.
class StatsSummaryStrip extends StatelessWidget {
  const StatsSummaryStrip({
    super.key,
    required this.summary,
    required this.previous,
  });

  final PeriodSummary summary;
  final PeriodSummary previous;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final metrics = <Widget>[
      _metric(
        context,
        value: '${summary.didCount}',
        suffix: ' 次',
        delta: countDelta(summary.didCount, previous.didCount),
        deltaColor: countDeltaColor(context, summary.didCount, previous.didCount),
      ),
      _metric(
        context,
        value: '${summary.totalDurationMinutes}',
        suffix: ' 分钟',
        delta: countDelta(
          summary.totalDurationMinutes,
          previous.totalDurationMinutes,
        ),
        deltaColor: countDeltaColor(
          context,
          summary.totalDurationMinutes,
          previous.totalDurationMinutes,
        ),
      ),
      _metric(
        context,
        prefix: '自律 ',
        value: '${summary.selfControlCount}',
        suffix: '',
        delta: countDelta(
          summary.selfControlCount,
          previous.selfControlCount,
        ),
        deltaColor: countDeltaColor(
          context,
          summary.selfControlCount,
          previous.selfControlCount,
        ),
      ),
      _moodMetric(context, theme),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (var index = 0; index < metrics.length; index++) ...[
            if (index > 0)
              Text(
                '·',
                style: TextStyle(
                  fontSize: 12,
                  color: theme.colorScheme.outlineVariant,
                ),
              ),
            metrics[index],
          ],
        ],
      ),
    );
  }

  Widget _moodMetric(BuildContext context, ThemeData theme) {
    final mood = summary.moodAverage;
    if (mood == null) {
      return _metric(
        context,
        prefix: '情绪 ',
        value: '—',
        suffix: '',
        delta: null,
        deltaColor: _soft,
      );
    }
    return _metric(
      context,
      prefix: '情绪 ',
      value: mood.toStringAsFixed(1),
      suffix: '',
      delta: moodDelta(mood, previous.moodAverage),
      deltaColor: moodDeltaColor(context, mood, previous.moodAverage),
    );
  }

  Widget _metric(
    BuildContext context, {
    String prefix = '',
    required String value,
    required String suffix,
    required String? delta,
    required Color deltaColor,
  }) {
    final theme = Theme.of(context);
    final labelStyle = TextStyle(
      fontSize: 12,
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Text.rich(
      TextSpan(
        children: [
          if (prefix.isNotEmpty) TextSpan(text: prefix, style: labelStyle),
          TextSpan(
            text: value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          TextSpan(text: suffix, style: labelStyle),
          if (delta != null)
            TextSpan(
              text: ' $delta',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: deltaColor,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
        ],
      ),
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel({super.key, required this.title, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 2),
      child: Row(
        children: [
          Text(title, style: _sectionStyle),
          if (trailing != null) ...[
            const Spacer(),
            Text(
              trailing!,
              style: const TextStyle(fontSize: 10.5, color: _soft),
            ),
          ],
        ],
      ),
    );
  }
}

/// The only card on the stats page: the behavior that changed the most.
class HeroBehaviorCard extends StatelessWidget {
  const HeroBehaviorCard({
    super.key,
    required this.behavior,
    required this.periodType,
  });

  final BehaviorStat? behavior;
  final String periodType;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final behavior = this.behavior;
    return Card(
      key: const Key('heroBehavior'),
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE7EEE9)),
      ),
      clipBehavior: Clip.antiAlias,
      child: behavior == null
          ? Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                '本期没有「做了」的记录',
                style: TextStyle(
                  fontSize: 12,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          : InkWell(
              onTap: () => showBehaviorDetailSheet(context, behavior),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text('最值得关注', style: _sectionStyle),
                        const Spacer(),
                        _DeltaPill(
                          label: _heroDelta(behavior),
                          color: _heroDeltaColor(context, behavior),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _CategoryDot(category: behavior.category),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            behavior.behaviorKey,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${behavior.didCount}',
                            style: const TextStyle(
                              fontSize: 23,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.2,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          TextSpan(
                            text: ' 次${behavior.durationMinutes > 0 ? ' · ${behavior.durationMinutes} 分钟' : ''}',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: _muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (behavior.trend.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      _TrendBars(
                        trend: behavior.trend,
                        periodType: periodType,
                      ),
                    ],
                  ],
                ),
              ),
            ),
    );
  }

  String _heroDelta(BehaviorStat behavior) {
    final difference = behavior.didCount - behavior.previousDidCount;
    if (difference > 0) return '↑ 比上期多 $difference 次';
    if (difference < 0) return '↓ 比上期少 ${-difference} 次';
    return '→ 与上期持平';
  }

  Color _heroDeltaColor(BuildContext context, BehaviorStat behavior) {
    final difference = behavior.didCount - behavior.previousDidCount;
    if (difference > 0) return Theme.of(context).colorScheme.primary;
    if (difference < 0) return _down;
    return _soft;
  }
}

class _DeltaPill extends StatelessWidget {
  const _DeltaPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _TrendBars extends StatelessWidget {
  const _TrendBars({required this.trend, required this.periodType});

  final List<TrendPoint> trend;
  final String periodType;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final values = trend.map((point) => point.didCount.toDouble()).toList();
    final maxValue = values.reduce(math.max);
    final maxY = maxValue <= 0 ? 1.0 : maxValue * 1.15;
    final last = values.length - 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 72,
          child: BarChart(
            BarChartData(
              maxY: maxY,
              alignment: BarChartAlignment.spaceAround,
              barGroups: [
                for (var index = 0; index < values.length; index++)
                  BarChartGroupData(
                    x: index,
                    barRods: [
                      BarChartRodData(
                        toY: values[index],
                        width: 9,
                        color: index == last ? primary : _barIdle,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(3),
                        ),
                      ),
                    ],
                  ),
              ],
              titlesData: const FlTitlesData(show: false),
              gridData: const FlGridData(show: false),
              borderData: FlBorderData(show: false),
              barTouchData: BarTouchData(enabled: false),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Text(
              _trendLabel(trend.first.periodStart),
              style: const TextStyle(fontSize: 9.5, color: _soft),
            ),
            const Spacer(),
            Text(
              _trendLabel(trend.last.periodStart),
              style: const TextStyle(fontSize: 9.5, color: _soft),
            ),
          ],
        ),
      ],
    );
  }

  String _trendLabel(DateTime date) =>
      periodType == 'year' ? '${date.year}' : '${date.month}/${date.day}';
}

/// A single behavior row: dot, name, numbers and the period comparison.
class BehaviorRow extends StatelessWidget {
  const BehaviorRow({
    super.key,
    required this.behavior,
    required this.onTap,
    this.selfControl = false,
  });

  final BehaviorStat behavior;
  final VoidCallback onTap;
  final bool selfControl;

  @override
  Widget build(BuildContext context) {
    final delta = selfControl
        ? (
            text: countDelta(
              behavior.didNotCount,
              behavior.previousDidNotCount,
            ),
            color: countDeltaColor(
              context,
              behavior.didNotCount,
              behavior.previousDidNotCount,
            ),
          )
        : _behaviorDelta(context);
    final meta = selfControl
        ? '做了 ${behavior.didCount} · 忍住 ${behavior.didNotCount}'
        : _behaviorMeta(behavior);
    return InkWell(
      onTap: onTap,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: _hairline)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            _CategoryDot(
              category: behavior.category,
              // A self-control row always reports a `did_not` behavior, so its
              // dot stays hollow even when the same behavior was also done
              // (spec §11.2).
              hollow: selfControl || behavior.didCount == 0,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                behavior.behaviorKey,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              meta,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: _muted,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 30,
              child: Text(
                delta.text,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: delta.color,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _behaviorMeta(BehaviorStat behavior) {
    if (behavior.didCount == 0) return '忍住 ${behavior.didNotCount} 次';
    final duration = behavior.durationMinutes > 0
        ? ' · ${behavior.durationMinutes} 分钟'
        : '';
    return '${behavior.didCount} 次$duration';
  }

  ({String text, Color color}) _behaviorDelta(BuildContext context) {
    if (behavior.didCount == 0) {
      return (
        text: countDelta(behavior.didNotCount, behavior.previousDidNotCount),
        color: countDeltaColor(
          context,
          behavior.didNotCount,
          behavior.previousDidNotCount,
        ),
      );
    }
    if (behavior.previousDidCount == 0) {
      return (text: '新', color: _new);
    }
    return (
      text: countDelta(behavior.didCount, behavior.previousDidCount),
      color: countDeltaColor(
        context,
        behavior.didCount,
        behavior.previousDidCount,
      ),
    );
  }
}

/// Self-control block: hold count, success rate and the `did_not` rows.
class SelfControlSection extends StatelessWidget {
  const SelfControlSection({
    super.key,
    required this.summary,
    required this.behaviors,
    required this.onTap,
  });

  final PeriodSummary summary;
  final List<BehaviorStat> behaviors;
  final ValueChanged<BehaviorStat> onTap;

  @override
  Widget build(BuildContext context) {
    final rate = summary.selfControlRate;
    final rateLabel =
        rate == null ? ' · 自律率 —' : ' · 自律率 ${(rate * 100).round()}%';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Text('克制 ${summary.didNotCount} 次$rateLabel', style: _sectionStyle),
        ),
        if (behaviors.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Text(
              '本期没有克制的记录',
              style: TextStyle(fontSize: 12, color: _soft),
            ),
          )
        else
          for (final behavior in behaviors)
            BehaviorRow(
              key: Key('selfControl-${behavior.behaviorKey}'),
              behavior: behavior,
              selfControl: true,
              onTap: () => onTap(behavior),
            ),
      ],
    );
  }
}

class _CategoryDot extends StatelessWidget {
  const _CategoryDot({required this.category, this.hollow = false});

  final String category;
  final bool hollow;

  @override
  Widget build(BuildContext context) {
    final color = categoryColor(category);
    return Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: hollow ? Colors.transparent : color,
        border: hollow ? Border.all(color: color, width: 1.2) : null,
      ),
    );
  }
}

class StatsSkeleton extends StatelessWidget {
  const StatsSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget bar(double widthFactor, {double height = 10}) => FractionallySizedBox(
          widthFactor: widthFactor,
          alignment: Alignment.centerLeft,
          child: Container(
            height: height,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        );
    return ListView(
      key: const Key('statsSkeleton'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        bar(0.62),
        const SizedBox(height: 14),
        Container(
          height: 148,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        const SizedBox(height: 18),
        bar(0.2),
        const SizedBox(height: 10),
        for (var index = 0; index < 4; index++) ...[
          bar(0.7),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

class StatsErrorView extends StatelessWidget {
  const StatsErrorView({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('加载失败，请重试'),
          const SizedBox(height: 8),
          FilledButton(onPressed: onRetry, child: const Text('重试')),
        ],
      ),
    );
  }
}

class StatsEmptyState extends StatelessWidget {
  const StatsEmptyState({super.key, required this.onGoToday});

  final VoidCallback onGoToday;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 64),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '这段时间还没有记录',
            style: TextStyle(
              fontSize: 13,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.tonal(
            key: const Key('goTodayButton'),
            onPressed: onGoToday,
            child: const Text('去记一笔'),
          ),
        ],
      ),
    );
  }
}
