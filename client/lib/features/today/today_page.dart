import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../data/day_period_models.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../day/day_time.dart';
import '../day/day_view.dart';
import 'composer.dart';
import 'habit_home_card.dart';
import 'plan_card.dart';
import 'quick_fill_sheet.dart';

class TodayPage extends ConsumerStatefulWidget {
  const TodayPage({super.key, this.now});

  /// Clock used to decide the current local day; tests inject a mutable one to
  /// cross midnight. Defaults to [DateTime.now].
  final DateTime Function()? now;

  @override
  ConsumerState<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends ConsumerState<TodayPage>
    with WidgetsBindingObserver {
  /// The local day currently shown. It does not advance by itself while the
  /// page is open (spec §12); refresh and send roll it forward.
  late DateTime _date;
  final _scrollController = ScrollController();
  final _dayFormat = DateFormat('yyyy-MM-dd');
  final _shortDateFormat = DateFormat('M/d');

  /// Timeline group of the activity that was just sent, so the view can
  /// reveal it even when it belongs to an earlier period than "now".
  String? _focusPeriod;

  DayKey get _key => DayKey(_date);

  @override
  void initState() {
    super.initState();
    _date = _clockToday();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncUsage());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _syncUsage();
  }

  Future<void> _syncUsage() async {
    if (!mounted) return;
    try {
      await ref.read(usageSyncServiceProvider).syncRecent();
      if (!mounted) return;
      ref.invalidate(habitOverviewProvider(_key));
      ref.invalidate(usageDayProvider(_key));
    } catch (_) {
      // Sync failures are non-blocking; the card shows "今天还没同步".
    }
  }

  DateTime _clockToday() =>
      DateUtils.dateOnly(widget.now?.call() ?? DateTime.now());

  /// Moves the page to the actual current day after midnight.
  ///
  /// Returns true when the day changed; the rebuild then mounts the new day's
  /// provider, so the caller must not also reload the previous day.
  bool _rollDate() {
    final today = _clockToday();
    if (today == _date) return false;
    setState(() => _date = today);
    return true;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final day = ref.watch(dayViewProvider(_key));
    ref.listen(dayViewProvider(_key), (previous, next) {
      // First load shows the habit/identity header at the top, not the
      // oldest-visible timeline; later sends still focus/scroll explicitly.
      if (next.hasValue && previous?.hasValue != true) _scrollToTop();
      if (next.hasError && next.hasValue && !next.isLoading) {
        _showRefreshFailed();
      }
    });
    final view = day.valueOrNull;
    final Widget body;
    if (view == null) {
      body = day.hasError
          ? _ErrorView(error: day.error, onRetry: () => _reload())
          : const _DayViewSkeleton();
    } else {
      body = RefreshIndicator(
        onRefresh: _reload,
        child: DayViewBody(
          view: view,
          onReparse: _reparse,
          controller: _scrollController,
          focusPeriod: _focusPeriod,
          header: Column(
            children: [
              HabitHomeCard(date: _key.date),
              const SizedBox(height: 12),
              PlanCard(date: _key.date, plan: view.plan),
            ],
          ),
        ),
      );
    }
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Text('今天'),
            const SizedBox(width: 8),
            Text(
              _shortDateFormat.format(_key.date),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.insights),
            onPressed: () => context.go('/stats'),
            tooltip: '统计',
          ),
          IconButton(
            key: const Key('settingsButton'),
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.go('/settings'),
            tooltip: '设置',
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(child: body),
          Composer(onSend: _send, continuationTitle: view == null ? null : _continuationTitle(view)),
        ],
      ),
    );
  }

  Future<void> _reload() async {
    if (_rollDate()) {
      // The family key changed, so the rebuild mounts the new day's provider
      // and loads it; reloading here too would fetch the same day twice.
      return;
    }
    try {
      await ref.read(dayViewProvider(_key).notifier).reload();
    } catch (_) {
      // The AsyncValue carries the error and keeps the previous day view;
      // the provider listener shows the refresh-failure SnackBar.
    }
  }

  Future<void> _reparse(PendingEntry entry) async {
    try {
      await ref.read(dayViewProvider(_key).notifier).reparse(entry.id);
    } catch (_) {
      if (!mounted) return;
      _showSnack('重新解析失败，请重试');
    }
  }

  Future<Entry> _send(String text, {String? requestId}) async {
    // The send belongs to the clock's day, which may differ from the day on
    // screen after midnight (spec §12).
    final today = _clockToday();
    final rolled = today != _date;
    // Clear first so sending twice into the same period still triggers focus.
    if (_focusPeriod != null) {
      setState(() => _focusPeriod = null);
    }
    final Entry entry;
    if (rolled) {
      // Create first: rolling before the POST returns would let the new day's
      // provider load a timeline that is missing this entry. Only after the
      // entry exists does the rebuild mount (and fetch) the new day, once.
      entry = await ref
          .read(entriesRepositoryProvider)
          .create(text, requestId: requestId);
      if (!mounted) return entry;
      setState(() => _date = today);
    } else {
      entry = await ref
          .read(dayViewProvider(_key).notifier)
          .send(text, requestId: requestId);
      if (!mounted) return entry;
      final period = _focusPeriodFor(entry);
      if (period != null) {
        setState(() => _focusPeriod = period);
      } else {
        _scrollToBottom();
      }
    }
    if (entry.status == 'failed') {
      _showSnack('已保存，解析失败，可在时间线重试');
      return entry;
    }
    final otherDates = _otherLocalDates(entry.activities);
    if (otherDates.isEmpty) {
      _maybeQuickFillHint(entry);
      return entry;
    }
    final earliest = otherDates.reduce((a, b) => a.isBefore(b) ? a : b);
    _showSnack(
      '已记到 ${_shortDateFormat.format(earliest)}',
      action: SnackBarAction(
        label: '查看',
        onPressed: () =>
            context.go('/stats?tab=day&date=${_dayFormat.format(earliest)}'),
      ),
    );
    return entry;
  }

  void _maybeQuickFillHint(Entry entry) {
    final incomplete = entry.activities
        .where(
          (activity) =>
              (activity.behaviorKind == 'did' && activity.durationMinutes == null) ||
              activity.moodScore == null,
        )
        .toList();
    if (incomplete.isEmpty) return;
    _showSnack(
      '有 ${incomplete.length} 条缺少时长/感受',
      action: SnackBarAction(
        label: '补全',
        onPressed: () => _openQuickFill(incomplete),
      ),
    );
  }

  Future<void> _openQuickFill(List<Activity> activities) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) => QuickFillSheet(activities: activities),
    );
    if (changed == true) await _reload();
  }

  String? _continuationTitle(DayView view) {
    final now = DateTime.now();
    TimelineActivity? latest;
    for (final activity in view.timeline) {
      if (activity.behaviorKind != 'did') continue;
      final age = now.difference(activity.occurredAt);
      if (age.isNegative || age >= const Duration(hours: 6)) continue;
      if (latest == null || activity.occurredAt.isAfter(latest.occurredAt)) {
        latest = activity;
      }
    }
    final title = latest?.title.trim();
    return title == null || title.isEmpty ? null : title;
  }

  /// Group of the refreshed timeline activity created by [entry], if any.  ///
  /// The refreshed day view may not be available when the refresh failed; in
  /// that case the caller falls back to scrolling to the bottom.
  String? _focusPeriodFor(Entry entry) {
    final view = ref.read(dayViewProvider(_key)).valueOrNull;
    if (view == null) return null;
    TimelineActivity? first;
    for (final activity in view.timeline) {
      if (activity.entryId != entry.id) continue;
      if (first == null || activity.occurredAt.isBefore(first.occurredAt)) {
        first = activity;
      }
    }
    return first == null ? null : groupOf(first);
  }

  /// Local dates of the returned activities that are not the page's day.
  List<DateTime> _otherLocalDates(List<Activity> activities) {
    final today = _key.date;
    final dates = <DateTime>{};
    for (final activity in activities) {
      final local = activity.occurredAt.toLocal();
      final date = DateTime(local.year, local.month, local.day);
      if (date != today) dates.add(date);
    }
    return dates.toList();
  }

  void _scrollToTop() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  void _showRefreshFailed() {
    _showSnack('刷新失败，显示上次数据');
  }

  void _showSnack(String message, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), action: action),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.error, required this.onRetry});

  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('加载失败：$error'),
          const SizedBox(height: 8),
          FilledButton(onPressed: onRetry, child: const Text('重试')),
        ],
      ),
    );
  }
}

/// Three grey rows, mirroring the timeline layout while loading.
class _DayViewSkeleton extends StatelessWidget {
  const _DayViewSkeleton();

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget bar(double widthFactor) => FractionallySizedBox(
          widthFactor: widthFactor,
          alignment: Alignment.centerLeft,
          child: Container(
            height: 10,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        );
    return ListView(
      key: const Key('daySkeleton'),
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
      children: [
        bar(0.55),
        const SizedBox(height: 22),
        for (var index = 0; index < 3; index++) ...[
          bar(0.25),
          const SizedBox(height: 10),
          bar(0.7),
          const SizedBox(height: 6),
          bar(0.45),
          const SizedBox(height: 22),
        ],
      ],
    );
  }
}
