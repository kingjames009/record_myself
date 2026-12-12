import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config.dart';
import '../data/activities_repository.dart';
import '../data/api_client.dart';
import '../data/auth_repository.dart';
import '../data/day_period_models.dart';
import '../data/day_period_repository.dart';
import '../data/entries_repository.dart';
import '../data/habit_models.dart';
import '../data/habit_repository.dart';
import '../data/models.dart';
import '../data/plan_repository.dart';
import '../data/settings_repository.dart';
import '../data/summary_repository.dart';
import '../data/token_store.dart';
import '../data/usage_models.dart';
import '../data/usage_repository.dart';
import '../data/usage_sync_service.dart';

final tokenStoreProvider = Provider<TokenStore>((ref) {
  throw UnimplementedError('tokenStoreProvider must be overridden');
});

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(baseUrl: apiBaseUrl, store: ref.watch(tokenStoreProvider));
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return HttpAuthRepository(
    ref.watch(apiClientProvider),
    ref.watch(tokenStoreProvider),
  );
});

final entriesRepositoryProvider = Provider<EntriesRepository>((ref) {
  return HttpEntriesRepository(ref.watch(apiClientProvider));
});

final summaryRepositoryProvider = Provider<SummaryRepository>((ref) {
  return HttpSummaryRepository(ref.watch(apiClientProvider));
});

final dayPeriodRepositoryProvider = Provider<DayPeriodRepository>((ref) {
  return HttpDayPeriodRepository(ref.watch(apiClientProvider));
});

final planRepositoryProvider = Provider<PlanRepository>((ref) {
  return HttpPlanRepository(ref.watch(apiClientProvider));
});

final activitiesRepositoryProvider = Provider<ActivitiesRepository>((ref) {
  return HttpActivitiesRepository(ref.watch(apiClientProvider));
});

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return HttpSettingsRepository(ref.watch(apiClientProvider));
});

final habitRepositoryProvider = Provider<HabitRepository>((ref) {
  return HttpHabitRepository(ref.watch(apiClientProvider));
});

final usageRepositoryProvider = Provider<UsageRepository>((ref) {
  return HttpUsageRepository(ref.watch(apiClientProvider));
});

final usageSyncServiceProvider = Provider<UsageSyncService>((ref) {
  return UsageSyncService(ref.watch(usageRepositoryProvider));
});

final usageDayProvider =
    FutureProvider.autoDispose.family<UsageDay, DayKey>((ref, key) {
  return ref.watch(usageRepositoryProvider).day(key.date);
});

final usageRangeProvider = FutureProvider.autoDispose
    .family<UsageRange, ({DateTime start, DateTime end})>((ref, range) {
  return ref
      .watch(usageRepositoryProvider)
      .range(range.start, range.end);
});

final habitOverviewProvider =
    FutureProvider.autoDispose.family<HabitOverview, DayKey>((ref, key) {
  return ref.watch(habitRepositoryProvider).overview(key.date);
});

/// Date-only family key for [dayViewProvider].
///
/// Normalizes away the time of day so `DateTime(2026, 11, 18, 9)` and
/// `DateTime(2026, 11, 18)` resolve to the same day view element.
class DayKey {
  DayKey(DateTime date) : date = DateTime(date.year, date.month, date.day);

  final DateTime date;

  @override
  bool operator ==(Object other) => other is DayKey && other.date == date;

  @override
  int get hashCode => date.hashCode;
}

class DayViewController
    extends AutoDisposeFamilyAsyncNotifier<DayView, DayKey> {
  @override
  Future<DayView> build(DayKey key) {
    return ref.watch(dayPeriodRepositoryProvider).day(key.date);
  }

  Future<Entry> send(String text, {String? requestId}) async {
    final entry = await ref
        .read(entriesRepositoryProvider)
        .create(text, requestId: requestId);
    // 条目已经保存成功；刷新失败由 AsyncValue 保留旧值，
    // 今日页监听错误态并提示「刷新失败，显示上次数据」。
    ref.invalidateSelf();
    try {
      await future;
    } catch (_) {}
    return entry;
  }

  Future<void> reparse(String entryId) async {
    await ref.read(entriesRepositoryProvider).reparse(entryId);
    ref.invalidateSelf();
    // 重新解析已经成功；刷新失败由 AsyncValue 保留旧值，
    // 不能把「解析成功但刷新失败」误报成重新解析失败。
    try {
      await future;
    } catch (_) {}
  }

  Future<void> reload() async {
    ref.invalidateSelf();
    await future;
  }
}

final dayViewProvider =
    AsyncNotifierProvider.autoDispose.family<DayViewController, DayView, DayKey>(
  DayViewController.new,
);

class PeriodQuery {
  const PeriodQuery({required this.type, required this.anchor});

  final String type; // day|week|month|year
  final DateTime anchor;

  PeriodQuery copyWith({String? type, DateTime? anchor}) =>
      PeriodQuery(type: type ?? this.type, anchor: anchor ?? this.anchor);

  PeriodQuery shift(int delta) {
    switch (type) {
      case 'day':
        return copyWith(anchor: anchor.add(Duration(days: delta)));
      case 'week':
        return copyWith(anchor: anchor.add(Duration(days: 7 * delta)));
      case 'month':
        return copyWith(anchor: _shiftMonths(anchor, delta));
      case 'year':
        return copyWith(anchor: _shiftMonths(anchor, 12 * delta));
      default:
        return this;
    }
  }

  PeriodQuery reset() => copyWith(anchor: _today());
}

final periodQueryProvider = StateProvider<PeriodQuery>(
  (ref) => PeriodQuery(type: 'week', anchor: _today()),
);

final periodStatsProvider = FutureProvider.autoDispose<PeriodStats>((ref) {
  final query = ref.watch(periodQueryProvider);
  if (query.type == 'day') {
    throw UnsupportedError('day uses dayViewProvider');
  }
  return ref.watch(dayPeriodRepositoryProvider).period(query.type, query.anchor);
});

/// Current local date at midnight, used as the default period anchor.
DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

/// Shifts a date by whole months, clamping to the last day of the target month
/// so anchors such as Jan 31 stay valid (Jan 31 + 1 month -> Feb 28/29).
DateTime _shiftMonths(DateTime date, int months) {
  final target = DateTime(date.year, date.month + months);
  final lastDay = DateTime(target.year, target.month + 1, 0).day;
  final day = date.day > lastDay ? lastDay : date.day;
  return DateTime(target.year, target.month, day);
}
