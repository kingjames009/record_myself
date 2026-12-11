import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/day_period_models.dart';
import '../../state/providers.dart';
import '../day/day_view.dart';
import 'behavior_detail_sheet.dart';
import 'category_time_chart.dart';
import 'period_widgets.dart';
import 'problem_card.dart';
import 'review_sheet.dart';
import 'stats_logic.dart';

/// Behavior-first stats page: day / week / month / year.
///
/// The day tab renders the shared day timeline through [dayViewProvider];
/// week / month / year render aggregated [PeriodStats] through
/// [periodStatsProvider]. Both are driven by [periodQueryProvider], so the
/// selected tab and anchor survive tab switches and range navigation.
class StatsPage extends ConsumerStatefulWidget {
  const StatsPage({
    super.key,
    this.onBack,
    this.onGoToday,
    this.initialTab,
    this.initialDate,
  });

  final VoidCallback? onBack;

  /// "去记一笔" target; defaults to the app's Today route. Tests and the
  /// router integration can override it.
  final VoidCallback? onGoToday;

  /// Initial tab from the `/stats` query (`day|week|month|year`); missing or
  /// unknown values fall back to `week`.
  final String? initialTab;

  /// Initial anchor from the `/stats` query (`yyyy-MM-dd`); missing or
  /// malformed values fall back to today.
  final String? initialDate;

  @override
  ConsumerState<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends ConsumerState<StatsPage> {
  /// False until the route query has been written to [periodQueryProvider].
  ///
  /// Riverpod forbids modifying a provider during `initState`, so the seed is
  /// applied on the first microtask (before the frame is painted).
  bool _seeded = false;

  @override
  void initState() {
    super.initState();
    _scheduleInitialQuery();
  }

  @override
  void didUpdateWidget(StatsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // GoRouter can reuse this element when only the query string changes, so
    // a deep link to another date must re-seed the query like a fresh mount.
    if (oldWidget.initialTab != widget.initialTab ||
        oldWidget.initialDate != widget.initialDate) {
      _scheduleInitialQuery();
    }
  }

  /// Seeds [periodQueryProvider] from the route query so `/stats?tab=day&
  /// date=2026-11-18` lands directly on that day.
  void _scheduleInitialQuery() {
    final tab = widget.initialTab;
    final date = widget.initialDate;
    Future.microtask(() {
      if (!mounted) return;
      final type = _statsTabTypes.contains(tab) ? tab! : 'week';
      final anchor = _parseIsoDate(date) ?? _today();
      ref.read(periodQueryProvider.notifier).state =
          PeriodQuery(type: type, anchor: anchor);
      if (!_seeded) setState(() => _seeded = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_seeded) {
      // Never request the default period before the route query is applied.
      return Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: widget.onBack),
          title: const Text('统计'),
        ),
        body: const StatsSkeleton(),
      );
    }
    final query = ref.watch(periodQueryProvider);
    final isDay = query.type == 'day';
    // `periodStatsProvider` throws for day queries, so it must only be
    // watched when the selected tab is week / month / year.
    final dayAsync =
        isDay ? ref.watch(dayViewProvider(DayKey(query.anchor))) : null;
    final periodAsync = isDay ? null : ref.watch(periodStatsProvider);
    final period = periodAsync?.valueOrNull;
    // Riverpod keeps the previous value while a new computation is pending or
    // failing. Only trust it when it belongs to the period on screen, so a
    // range change never renders the old period and a later failure still
    // surfaces the error/retry state.
    final matching = _matchesQuery(period, query) ? period : null;
    if (isDay) {
      ref.listen<AsyncValue<DayView>>(
        dayViewProvider(DayKey(query.anchor)),
        (previous, next) {
          // Same-anchor refresh failures keep the loaded day on screen.
          if (next.hasError && next.hasValue && !next.isLoading) {
            _showRefreshFailed();
          }
        },
      );
    } else {
      ref.listen<AsyncValue<PeriodStats>>(
        periodStatsProvider,
        (previous, next) {
          final value = next.valueOrNull;
          if (next.hasError &&
              value != null &&
              !next.isLoading &&
              _matchesQuery(value, query)) {
            _showRefreshFailed();
          }
        },
      );
    }
    final atCurrent = _isCurrentPeriod(query);
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: widget.onBack),
        title: const Text('统计'),
        actions: [
          if (query.type != 'year')
            IconButton(
              key: const Key('reviewButton'),
              icon: const Icon(Icons.auto_awesome_outlined),
              tooltip: '复盘',
              onPressed: _openReview,
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: StatsTabBar(type: query.type, onChanged: _selectType),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
            child: PeriodNavigator(
              label: _periodLabel(query),
              canGoNext: _canGoNext(query),
              onPrev: () => _shift(-1),
              onNext: () => _shift(1),
              onReset: _reset,
              resetLabel: atCurrent ? null : _resetLabel(query.type),
            ),
          ),
          Expanded(
            child: isDay
                ? _buildDay(dayAsync!, query)
                : _buildPeriod(periodAsync!, matching),
          ),
        ],
      ),
    );
  }

  void _showRefreshFailed() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('刷新失败，显示上次数据')),
    );
  }

  void _openReview() {
    final query = ref.read(periodQueryProvider);
    // The year view never shows the review entry point.
    if (query.type == 'year') return;
    showReviewSheet(
      context,
      periodType: query.type,
      periodStart: _periodStart(query.type, query.anchor),
    );
  }

  /// Empty-state CTA: go back to Today so the user can record something.
  void _goToday() {
    final onGoToday = widget.onGoToday;
    if (onGoToday != null) {
      onGoToday();
      return;
    }
    context.go('/today');
  }

  void _selectType(String type) {
    final query = ref.read(periodQueryProvider);
    if (query.type == type) return;
    ref.read(periodQueryProvider.notifier).state = query.copyWith(type: type);
  }

  void _shift(int delta) {
    final query = ref.read(periodQueryProvider);
    ref.read(periodQueryProvider.notifier).state = query.shift(delta);
  }

  void _reset() {
    final query = ref.read(periodQueryProvider);
    ref.read(periodQueryProvider.notifier).state = query.reset();
  }

  void _openBehavior(BehaviorStat behavior) {
    showBehaviorDetailSheet(context, behavior);
  }

  Future<void> _reparseDay(PendingEntry entry, DateTime anchor) async {
    try {
      await ref
          .read(dayViewProvider(DayKey(anchor)).notifier)
          .reparse(entry.id);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('重新解析失败，请重试')),
      );
    }
  }

  Widget _buildDay(AsyncValue<DayView> async, PeriodQuery query) {
    final view = async.valueOrNull;
    if (view == null) {
      if (async.hasError && !async.isLoading) {
        return StatsErrorView(
          onRetry: () =>
              ref.invalidate(dayViewProvider(DayKey(query.anchor))),
        );
      }
      return const StatsSkeleton();
    }
    return DayViewBody(
      view: view,
      emptyLabel: '这一天还没有记录',
      header: view.didCount > 0
          ? CategoryTimeChart(
              categories: view.categories,
              missingDurationCount: view.missingDurationCount,
              window: view.window,
            )
          : null,
      onReparse: (entry) => _reparseDay(entry, query.anchor),
    );
  }

  Widget _buildPeriod(AsyncValue<PeriodStats> async, PeriodStats? stats) {
    if (stats == null) {
      if (async.hasError && !async.isLoading) {
        return StatsErrorView(
          onRetry: () => ref.invalidate(periodStatsProvider),
        );
      }
      return const StatsSkeleton();
    }
    final behaviors = sortBehaviors(stats.behaviors);
    final empty = behaviors.isEmpty &&
        stats.summary.didCount == 0 &&
        stats.summary.didNotCount == 0 &&
        stats.summary.totalDurationMinutes == 0;
    if (empty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [StatsEmptyState(onGoToday: _goToday)],
      );
    }
    final selfControl =
        behaviors.where((behavior) => behavior.didNotCount > 0).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        StatsSummaryStrip(summary: stats.summary, previous: stats.previous),
        const SizedBox(height: 12),
        ProblemCard(stats: stats),
        const SizedBox(height: 12),
        CategoryTimeChart(
          categories: stats.categories,
          missingDurationCount: stats.missingDurationCount,
        ),
        const SizedBox(height: 12),
        HeroBehaviorCard(
          behavior: pickHeroBehavior(behaviors),
          periodType: stats.type,
        ),
        const SizedBox(height: 18),
        const SectionLabel(title: '行为榜', trailing: '按次数'),
        for (final behavior in behaviors)
          BehaviorRow(
            key: Key('behavior-${behavior.behaviorKey}'),
            behavior: behavior,
            onTap: () => _openBehavior(behavior),
          ),
        const SizedBox(height: 18),
        SelfControlSection(
          summary: stats.summary,
          behaviors: selfControl,
          onTap: _openBehavior,
        ),
      ],
    );
  }

  /// Range label derived from the query itself, so it updates as soon as the
  /// user navigates instead of waiting for (or reusing) period data.
  String _periodLabel(PeriodQuery query) {
    switch (query.type) {
      case 'day':
        return _dayLabel(query.anchor);
      case 'week':
        final start = _periodStart('week', query.anchor);
        return '${_monthDay(start)} – ${_monthDay(_addDays(start, 6))}';
      case 'month':
        return '${query.anchor.year} 年 ${query.anchor.month} 月';
      case 'year':
        return '${query.anchor.year} 年';
      default:
        return '';
    }
  }

  String _resetLabel(String type) {
    switch (type) {
      case 'day':
        return '回到今天';
      case 'week':
        return '回到本周';
      case 'month':
        return '回到本月';
      case 'year':
        return '回到今年';
      default:
        return '回到今天';
    }
  }
}

String _dayLabel(DateTime date) => '${_monthDay(date)} ${_weekdayLabel(date)}';

String _monthDay(DateTime date) => '${date.month}/${date.day}';

String _weekdayLabel(DateTime date) =>
    const ['周一', '周二', '周三', '周四', '周五', '周六', '周日'][date.weekday - 1];

/// First day of the period containing [date], normalized per period type.
DateTime _periodStart(String type, DateTime date) {
  switch (type) {
    case 'day':
      return DateTime(date.year, date.month, date.day);
    case 'week':
      return DateTime(date.year, date.month, date.day - (date.weekday - 1));
    case 'month':
      return DateTime(date.year, date.month);
    case 'year':
      return DateTime(date.year);
    default:
      return DateTime(date.year, date.month, date.day);
  }
}

DateTime _addDays(DateTime date, int days) =>
    DateTime(date.year, date.month, date.day + days);

/// True when [stats] belongs to the period currently selected by [query].
bool _matchesQuery(PeriodStats? stats, PeriodQuery query) {
  if (stats == null || stats.type != query.type) return false;
  return _sameDay(stats.start, _periodStart(query.type, query.anchor));
}

bool _sameDay(DateTime left, DateTime right) =>
    left.year == right.year &&
    left.month == right.month &&
    left.day == right.day;

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

bool _isCurrentPeriod(PeriodQuery query) =>
    _periodStart(query.type, query.anchor) == _periodStart(query.type, _today());

/// "Next period" is disabled once the current period is on screen.
bool _canGoNext(PeriodQuery query) =>
    _periodStart(query.type, query.anchor)
        .isBefore(_periodStart(query.type, _today()));

const _statsTabTypes = ['day', 'week', 'month', 'year'];

/// Parses a `yyyy-MM-dd` route parameter.
///
/// Returns null for missing, malformed or out-of-range dates so the caller can
/// fall back to today. `DateTime` silently normalizes overflow
/// (`2026-02-30` -> `2026-03-02`), so the round-trip is checked explicitly.
DateTime? _parseIsoDate(String? raw) {
  if (raw == null) return null;
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(raw);
  if (match == null) return null;
  final year = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  final day = int.parse(match[3]!);
  final parsed = DateTime(year, month, day);
  if (parsed.year != year || parsed.month != month || parsed.day != day) {
    return null;
  }
  return parsed;
}
