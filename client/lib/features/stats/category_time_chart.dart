import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../data/day_period_models.dart';
import '../day/timeline.dart';

/// 分类时长环形图。
///
/// 未启用统计窗口时，只统计有明确时长的记录；
/// 启用窗口时，以窗口总时长为 100%，未记录时间显示为灰色扇区。
class CategoryTimeChart extends StatelessWidget {
  const CategoryTimeChart({
    super.key,
    required this.categories,
    required this.missingDurationCount,
    this.window,
  });

  final List<CategoryStat> categories;
  final int missingDurationCount;
  final WindowStats? window;

  static const _soft = Color(0xFF96A29C);
  static const _blank = Color(0xFFDDE2DF);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeWindow = window?.enabled == true ? window : null;
    final items = activeWindow == null
        ? [
            for (final item in categories)
              if (item.durationMinutes > 0)
                (category: item.category, minutes: item.durationMinutes),
          ]
        : [
            for (final item in activeWindow.categories)
              if (item.durationMinutes > 0)
                (category: item.category, minutes: item.durationMinutes),
          ];
    final recorded = items.fold<int>(0, (sum, item) => sum + item.minutes);
    final total = activeWindow?.totalMinutes ?? recorded;
    final unrecorded = activeWindow?.unrecordedMinutes ?? 0;
    final overlapping = activeWindow?.overlapping == true && recorded > total;
    final denominator = overlapping ? recorded : total;

    if (total == 0) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          '还没有可统计的时长',
          style: TextStyle(
            fontSize: 12,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            activeWindow == null
                ? '时间去向'
                : '${activeWindow.start}–${activeWindow.end} · 共 $total 分钟',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
              color: _soft,
            ),
          ),
        ),
        SizedBox(
          height: 172,
          child: Stack(
            alignment: Alignment.center,
            children: [
              PieChart(
                PieChartData(
                  sectionsSpace: 2,
                  centerSpaceRadius: 52,
                  startDegreeOffset: -90,
                  sections: [
                    for (final item in items)
                      PieChartSectionData(
                        value: item.minutes.toDouble(),
                        color: categoryColor(item.category),
                        radius: 34,
                        showTitle: false,
                      ),
                    if (activeWindow != null && unrecorded > 0)
                      PieChartSectionData(
                        value: unrecorded.toDouble(),
                        color: _blank,
                        radius: 34,
                        showTitle: false,
                      ),
                  ],
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$total',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    '分钟',
                    style: TextStyle(
                      fontSize: 11,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (activeWindow != null)
                    Text(
                      '已记录 $recorded',
                      style: TextStyle(
                        fontSize: 9.5,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 14,
          runSpacing: 8,
          children: [
            for (final item in items)
              _LegendItem(
                category: item.category,
                minutes: item.minutes,
                percent: denominator == 0
                    ? 0
                    : (item.minutes * 100 / denominator).round(),
                recordedPercent: activeWindow == null || recorded == 0
                    ? null
                    : (item.minutes * 100 / recorded).round(),
              ),
            if (activeWindow != null && unrecorded > 0)
              _LegendItem(
                category: '未记录',
                minutes: unrecorded,
                percent: denominator == 0
                    ? 0
                    : (unrecorded * 100 / denominator).round(),
                color: _blank,
              ),
          ],
        ),
        const SizedBox(height: 8),
        ..._footer(theme, activeWindow, recorded, total, overlapping),
      ],
    );
  }

  List<Widget> _footer(
    ThemeData theme,
    WindowStats? activeWindow,
    int recorded,
    int total,
    bool overlapping,
  ) {
    if (activeWindow == null) {
      return [
        Text(
          missingDurationCount > 0
              ? '已记录 $recorded 分钟 · 另有 $missingDurationCount 条未记录时长'
              : '已记录 $recorded 分钟',
          style: TextStyle(
            fontSize: 10.5,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ];
    }

    final notes = <String>['已记录 $recorded / $total 分钟'];
    if (missingDurationCount > 0) {
      notes.add('另有 $missingDurationCount 条未记录时长');
    }
    if (activeWindow.unknownTimeCount > 0) {
      notes.add('${activeWindow.unknownTimeCount} 条时段不明');
    }
    if (activeWindow.outsideCount > 0) {
      notes.add('${activeWindow.outsideCount} 条窗口外');
    }
    return [
      Text(
        notes.join(' · '),
        style: TextStyle(
          fontSize: 10.5,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      if (overlapping)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            '记录总时长超过窗口，可能有时段重叠',
            style: TextStyle(
              fontSize: 10.5,
              color: theme.colorScheme.error,
            ),
          ),
        ),
    ];
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.category,
    required this.minutes,
    required this.percent,
    this.color,
    this.recordedPercent,
  });

  final String category;
  final int minutes;
  final int percent;
  final Color? color;
  final int? recordedPercent;

  @override
  Widget build(BuildContext context) {
    final suffix = recordedPercent == null
        ? '$percent%'
        : '$percent% · 占已记录 $recordedPercent%';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: color ?? categoryColor(category),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 5),
        Text(
          '$category $minutes 分钟 · $suffix',
          style: const TextStyle(fontSize: 10.5),
        ),
      ],
    );
  }
}
