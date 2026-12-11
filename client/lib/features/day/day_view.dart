import 'package:flutter/material.dart';

import '../../data/day_period_models.dart';
import 'timeline.dart';

/// Shared day view used by the Today page and the stats day tab.
///
/// Renders the summary strip, the grouped timeline and pending entries.
class DayViewBody extends StatefulWidget {
  const DayViewBody({
    super.key,
    required this.view,
    required this.onReparse,
    this.controller,
    this.focusPeriod,
    this.header,
    this.emptyLabel = '今天还没有记录，说一句吧',
  });

  final DayView view;
  final Future<void> Function(PendingEntry entry) onReparse;
  final ScrollController? controller;
  final Widget? header;

  /// Timeline group to reveal after the next frame, e.g. the group of a
  /// just-sent activity whose period is not the newest one on screen.
  final String? focusPeriod;

  /// Empty-state copy; the stats day tab passes its own day wording.
  final String emptyLabel;

  @override
  State<DayViewBody> createState() => _DayViewBodyState();
}

class _DayViewBodyState extends State<DayViewBody> {
  final _groupKeys = <String, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    final period = widget.focusPeriod;
    if (period != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(period));
    }
  }

  @override
  void didUpdateWidget(DayViewBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    final period = widget.focusPeriod;
    if (period != null && period != oldWidget.focusPeriod) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(period));
    }
  }

  void _reveal(String period) {
    if (!mounted) return;
    final target = _groupKeys[period]?.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      alignment: 0.1,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  GlobalKey _groupKey(String group) =>
      _groupKeys.putIfAbsent(group, GlobalKey.new);

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    final timeline = view.timeline;
    final pending = view.pendingEntries;
    final completelyEmpty = timeline.isEmpty && pending.isEmpty;
    final theme = Theme.of(context);
    return ListView(
      controller: widget.controller,
      // Short or empty days still need to accept the pull-to-refresh gesture.
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        if (!completelyEmpty) DaySummaryStrip(view: view),
        if (widget.header != null)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 12),
            child: widget.header,
          ),
        if (timeline.isEmpty)
          Padding(
            padding: EdgeInsets.only(
              top: pending.isEmpty ? 64 : 24,
              bottom: pending.isEmpty ? 0 : 8,
            ),
            child: Text(
              widget.emptyLabel,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (timeline.isNotEmpty)
          Timeline(
            activities: timeline,
            groupKeys: {
              for (final group in timelineGroupOrder) group: _groupKey(group),
            },
          ),
        if (pending.isNotEmpty) ...[
          if (timeline.isNotEmpty) const SizedBox(height: 12),
          for (final entry in pending)
            PendingRow(
              key: ValueKey('pending-${entry.id}'),
              entry: entry,
              onReparse: widget.onReparse,
            ),
        ],
      ],
    );
  }
}

/// One-line day summary: `{did} 次 · {didNot} 次忍住 · {minutes} 分钟 · 情绪 0.3`.
class DaySummaryStrip extends StatelessWidget {
  const DaySummaryStrip({super.key, required this.view});

  final DayView view;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final numberStyle = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: theme.colorScheme.onSurface,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final labelStyle = TextStyle(
      fontSize: 12,
      color: theme.colorScheme.onSurfaceVariant,
    );
    final metrics = _metrics();
    if (metrics.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 13, bottom: 11),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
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
            Text.rich(
              TextSpan(
                children: [
                  if (metrics[index].prefix.isNotEmpty)
                    TextSpan(
                      text: metrics[index].prefix,
                      style: labelStyle,
                    ),
                  TextSpan(text: metrics[index].value, style: numberStyle),
                  TextSpan(text: metrics[index].suffix, style: labelStyle),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<_SummaryMetric> _metrics() {
    return [
      if (view.didCount > 0)
        _SummaryMetric(value: '${view.didCount}', suffix: ' 次'),
      if (view.didNotCount > 0)
        _SummaryMetric(value: '${view.didNotCount}', suffix: ' 次忍住'),
      if (view.totalDurationMinutes > 0)
        _SummaryMetric(value: '${view.totalDurationMinutes}', suffix: ' 分钟'),
      if (view.moodAverage != null)
        _SummaryMetric(
          prefix: '情绪 ',
          value: view.moodAverage!.toStringAsFixed(1),
        ),
    ];
  }
}

class _SummaryMetric {
  const _SummaryMetric({
    this.prefix = '',
    required this.value,
    this.suffix = '',
  });

  final String prefix;
  final String value;
  final String suffix;
}
