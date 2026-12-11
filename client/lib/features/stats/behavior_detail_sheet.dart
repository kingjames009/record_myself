import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../data/day_period_models.dart';
import '../day/timeline.dart';

const _muted = Color(0xFF6F7C76);
const _soft = Color(0xFF96A29C);
const _down = Color(0xFFC9483B);
const _hairline = Color(0xFFF0F4F1);
const _barIdle = Color(0xFFD9E8E2);

/// Opens the behavior detail sheet.
///
/// The sheet shows the period total, the 8-period trend (5 for the year
/// view), the did / did_not split, the time-of-day distribution and the last
/// occurrence. It is read-only; there is no edit action in this release.
Future<void> showBehaviorDetailSheet(
  BuildContext context,
  BehaviorStat behavior,
) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => BehaviorDetailSheet(behavior: behavior),
  );
}

class BehaviorDetailSheet extends StatelessWidget {
  const BehaviorDetailSheet({super.key, required this.behavior});

  final BehaviorStat behavior;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = categoryColor(behavior.category);
    final didCount = behavior.didCount;
    final didNotCount = behavior.didNotCount;
    final big = didCount > 0
        ? '$didCount 次${behavior.durationMinutes > 0 ? ' · ${behavior.durationMinutes} 分钟' : ''}'
        : '忍住 $didNotCount 次';
    final delta = _delta(behavior, theme.colorScheme.primary);
    final lastOccurredAt = behavior.lastOccurredAt;
    final trend = behavior.trend;
    // The trend follows the headline: did for a behavior that was done, hold
    // for a did_not-only behavior (which otherwise renders an empty chart).
    final didSeries = didCount > 0;
    final unknownCount = behavior.byTimeOfDay.unknown.didCount +
        behavior.byTimeOfDay.unknown.didNotCount;
    final hasKnownTimeOfDay = _hasTimeOfDay(behavior.byTimeOfDay);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        key: const Key('behaviorDetail'),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    behavior.behaviorKey,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  key: const Key('behaviorDetailClose'),
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close, size: 18),
                  tooltip: '关闭',
                  color: _muted,
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints.tightFor(
                    width: 32,
                    height: 32,
                  ),
                  padding: EdgeInsets.zero,
                ),
              ],
            ),
            const SizedBox(height: 2),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    border: Border.all(color: color.withValues(alpha: 0.6)),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    behavior.category,
                    style: TextStyle(fontSize: 10, color: color),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: delta.color.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    delta.text,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                      color: delta.color,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              big,
              key: const Key('behaviorDetailTotal'),
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            if (trend.isNotEmpty) ...[
              const SizedBox(height: 14),
              SizedBox(
                height: 96,
                child: BarChart(
                  BarChartData(
                    maxY: _chartMaxY(trend, didSeries),
                    alignment: BarChartAlignment.spaceAround,
                    barGroups: _barGroups(
                      trend,
                      theme.colorScheme.primary,
                      didSeries,
                    ),
                    titlesData: const FlTitlesData(show: false),
                    gridData: const FlGridData(show: false),
                    borderData: FlBorderData(show: false),
                    barTouchData: BarTouchData(enabled: false),
                  ),
                  key: const Key('behaviorDetailChart'),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Text(
                    _trendCaption(trend),
                    style: const TextStyle(fontSize: 9.5, color: _soft),
                  ),
                  const Spacer(),
                  Text(
                    '近 ${trend.length} 期 · ${didSeries ? '做了次数' : '克制次数'}',
                    style: const TextStyle(fontSize: 9.5, color: _soft),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Text(
              didNotCount > 0
                  ? '做了 $didCount 次 · 忍住 $didNotCount 次'
                  : '做了 $didCount 次',
              key: const Key('behaviorDetailSplit'),
              style: const TextStyle(fontSize: 11.5, color: _muted),
            ),
            if (hasKnownTimeOfDay || unknownCount > 0) ...[
              const SizedBox(height: 18),
              Row(
                children: const [
                  Text(
                    '时段分布',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.5,
                      color: _soft,
                    ),
                  ),
                  Spacer(),
                  Text(
                    '出现次数',
                    style: TextStyle(fontSize: 10.5, color: _soft),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (hasKnownTimeOfDay)
                _TimeOfDayBars(breakdown: behavior.byTimeOfDay),
              if (unknownCount > 0) ...[
                if (hasKnownTimeOfDay) const SizedBox(height: 6),
                Text(
                  '未注明 $unknownCount 次',
                  key: const Key('timeOfDayUnknown'),
                  style: const TextStyle(fontSize: 10.5, color: _soft),
                ),
              ],
            ],
            if (lastOccurredAt != null) ...[
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.only(top: 10),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: _hairline)),
                ),
                child: Text(
                  '上次 ${_monthDay(lastOccurredAt)} ${_hhmm(lastOccurredAt)}',
                  key: const Key('behaviorDetailLast'),
                  style: const TextStyle(fontSize: 10.5, color: _soft),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Previous-period comparison, mirroring the behavior row.
  ///
  /// A hold-only behavior (`didCount == 0`) is compared on the hold count; a
  /// mixed behavior keeps the did comparison because the headline is the did
  /// count.
  ({String text, Color color}) _delta(BehaviorStat behavior, Color primary) {
    final useHold = behavior.didCount == 0;
    final current = useHold ? behavior.didNotCount : behavior.didCount;
    final previous =
        useHold ? behavior.previousDidNotCount : behavior.previousDidCount;
    final difference = current - previous;
    final text = difference > 0
        ? '↑ 比上期多 $difference 次'
        : difference < 0
            ? '↓ 比上期少 ${-difference} 次'
            : '→ 与上期持平';
    final color =
        difference > 0 ? primary : difference < 0 ? _down : _soft;
    return (text: text, color: color);
  }
}

double _trendValue(TrendPoint point, bool didSeries) =>
    (didSeries ? point.didCount : point.didNotCount).toDouble();

double _chartMaxY(List<TrendPoint> trend, bool didSeries) {
  final maxValue =
      trend.map((point) => _trendValue(point, didSeries)).reduce(math.max);
  return maxValue <= 0 ? 1.0 : maxValue * 1.2;
}

List<BarChartGroupData> _barGroups(
  List<TrendPoint> trend,
  Color primary,
  bool didSeries,
) {
  final last = trend.length - 1;
  return [
    for (var index = 0; index < trend.length; index++)
      BarChartGroupData(
        x: index,
        barRods: [
          BarChartRodData(
            toY: _trendValue(trend[index], didSeries),
            width: 10,
            color: index == last ? primary : _barIdle,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
          ),
        ],
      ),
  ];
}

/// `9/28 – 11/16` for day/week/month trends and `2022 – 2026` for the yearly
/// 5-period trend.
String _trendCaption(List<TrendPoint> trend) {
  final first = trend.first.periodStart;
  final last = trend.last.periodStart;
  if (_isYearlyTrend(trend)) return '${first.year} – ${last.year}';
  return '${_monthDay(first)} – ${_monthDay(last)}';
}

bool _isYearlyTrend(List<TrendPoint> trend) {
  if (trend.length > 5) return false;
  return trend.every(
    (point) => point.periodStart.month == 1 && point.periodStart.day == 1,
  );
}

bool _hasTimeOfDay(TimeOfDayBreakdown breakdown) {
  int total(TimeOfDayCount slot) => slot.didCount + slot.didNotCount;
  return total(breakdown.morning) +
          total(breakdown.afternoon) +
          total(breakdown.evening) +
          total(breakdown.night) >
      0;
}

class _TimeOfDayBars extends StatelessWidget {
  const _TimeOfDayBars({required this.breakdown});

  final TimeOfDayBreakdown breakdown;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final slots = <({String key, String label, int value})>[
      (
        key: 'morning',
        label: '上午',
        value: breakdown.morning.didCount + breakdown.morning.didNotCount,
      ),
      (
        key: 'afternoon',
        label: '下午',
        value: breakdown.afternoon.didCount + breakdown.afternoon.didNotCount,
      ),
      (
        key: 'evening',
        label: '晚上',
        value: breakdown.evening.didCount + breakdown.evening.didNotCount,
      ),
      (
        key: 'night',
        label: '夜里',
        value: breakdown.night.didCount + breakdown.night.didNotCount,
      ),
    ];
    final maxValue = slots.map((slot) => slot.value).reduce(math.max);
    // Spec asks for one highlighted bar: the first slot that reaches the max.
    final maxIndex =
        maxValue > 0 ? slots.indexWhere((slot) => slot.value == maxValue) : -1;
    return Row(
      key: const Key('timeOfDayBars'),
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var index = 0; index < slots.length; index++)
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 54,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      key: Key('timeSlotBar-${slots[index].key}'),
                      width: 20,
                      height: slots[index].value == 0
                          ? 4.0
                          : math.max(8.0, slots[index].value / maxValue * 54),
                      decoration: BoxDecoration(
                        color: index == maxIndex ? primary : _barIdle,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(3),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${slots[index].value}',
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  slots[index].label,
                  style: const TextStyle(fontSize: 9.5, color: _soft),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

String _monthDay(DateTime time) {
  final local = time.toLocal();
  return '${local.month}/${local.day}';
}

String _hhmm(DateTime time) {
  final local = time.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
}
