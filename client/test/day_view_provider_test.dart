import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/day_period_models.dart';
import 'package:record_myself/data/day_period_repository.dart';
import 'package:record_myself/data/entries_repository.dart';
import 'package:record_myself/data/models.dart';
import 'package:record_myself/state/providers.dart';

DayView _dayView(
  DateTime date, {
  int didCount = 1,
  List<PendingEntry> pendingEntries = const [],
}) {
  return DayView(
    date: date,
    didCount: didCount,
    didNotCount: 0,
    totalDurationMinutes: 10,
    selfControlCount: 0,
    missedCount: 0,
    selfControlRate: null,
    moodAverage: null,
    timeline: const [],
    pendingEntries: pendingEntries,
  );
}

class _FakeDayPeriodRepository implements DayPeriodRepository {
  _FakeDayPeriodRepository(this.view);

  DayView view;
  final dayCalls = <DateTime>[];
  bool failNextDay = false;

  @override
  Future<DayView> day(DateTime date) async {
    dayCalls.add(date);
    if (failNextDay) {
      failNextDay = false;
      throw Exception('boom');
    }
    return view;
  }

  @override
  Future<PeriodStats> period(String type, DateTime anchor) async {
    throw UnimplementedError();
  }
}

class _FakeEntriesRepository implements EntriesRepository {
  final created = <String>[];
  final createdRequestIds = <String?>[];
  final reparsed = <String>[];

  @override
  Future<Entry> create(String text, {String? requestId}) async {
    created.add(text);
    createdRequestIds.add(requestId);
    return Entry(
      id: 'e${created.length}',
      rawText: text,
      inputAt: DateTime(2026, 11, 18, 9, 30),
      status: 'pending',
      activities: const [],
    );
  }

  @override
  Future<Entry> reparse(String entryId) async {
    reparsed.add(entryId);
    return Entry(
      id: entryId,
      rawText: '重新解析',
      inputAt: DateTime(2026, 11, 18, 9, 30),
      status: 'parsed',
      activities: const [],
    );
  }
}

void main() {
  final date = DateTime(2026, 11, 18);

  test('loads the day view for the requested date', () async {
    final dayRepo = _FakeDayPeriodRepository(
      _dayView(
        date,
        didCount: 2,
        pendingEntries: [
          PendingEntry(
            id: 'e1',
            rawText: '明天打算跑步',
            inputAt: DateTime(2026, 11, 18, 13, 10),
            status: 'parsed',
          ),
        ],
      ),
    );
    final container = ProviderContainer(
      overrides: [dayPeriodRepositoryProvider.overrideWithValue(dayRepo)],
    );
    addTearDown(container.dispose);

    // autoDispose: keep the family element alive while the test asserts.
    final sub = container.listen(dayViewProvider(DayKey(date)), (_, _) {});
    addTearDown(sub.close);

    final view = await container.read(dayViewProvider(DayKey(date)).future);

    expect(view.date, date);
    expect(view.didCount, 2);
    expect(view.pendingEntries.single.rawText, '明天打算跑步');
    expect(dayRepo.dayCalls, [date]);
  });

  test('send creates an entry, refreshes the day and returns it', () async {
    final dayRepo = _FakeDayPeriodRepository(_dayView(date, didCount: 0));
    final entriesRepo = _FakeEntriesRepository();
    final container = ProviderContainer(
      overrides: [
        dayPeriodRepositoryProvider.overrideWithValue(dayRepo),
        entriesRepositoryProvider.overrideWithValue(entriesRepo),
      ],
    );
    addTearDown(container.dispose);

    final sub = container.listen(dayViewProvider(DayKey(date)), (_, _) {});
    addTearDown(sub.close);

    await container.read(dayViewProvider(DayKey(date)).future);

    // The server now reports the day including the new entry.
    dayRepo.view = _dayView(date, didCount: 1);
    final entry = await container
        .read(dayViewProvider(DayKey(date)).notifier)
        .send('刚跑了步', requestId: 'r1');

    expect(entry.rawText, '刚跑了步');
    expect(entriesRepo.created, ['刚跑了步']);
    expect(entriesRepo.createdRequestIds, ['r1']);
    expect(dayRepo.dayCalls, [date, date]);
    expect(container.read(dayViewProvider(DayKey(date))).value?.didCount, 1);
  });

  test('reparse reparses the entry and refreshes the day', () async {
    final dayRepo = _FakeDayPeriodRepository(_dayView(date, didCount: 0));
    final entriesRepo = _FakeEntriesRepository();
    final container = ProviderContainer(
      overrides: [
        dayPeriodRepositoryProvider.overrideWithValue(dayRepo),
        entriesRepositoryProvider.overrideWithValue(entriesRepo),
      ],
    );
    addTearDown(container.dispose);

    final sub = container.listen(dayViewProvider(DayKey(date)), (_, _) {});
    addTearDown(sub.close);

    await container.read(dayViewProvider(DayKey(date)).future);

    dayRepo.view = _dayView(date, didCount: 1);
    await container.read(dayViewProvider(DayKey(date)).notifier).reparse('e1');

    expect(entriesRepo.reparsed, ['e1']);
    expect(dayRepo.dayCalls, [date, date]);
    expect(container.read(dayViewProvider(DayKey(date))).value?.didCount, 1);
  });

  test('keeps the previous day view when a reload fails', () async {
    final dayRepo = _FakeDayPeriodRepository(_dayView(date, didCount: 1));
    final container = ProviderContainer(
      overrides: [dayPeriodRepositoryProvider.overrideWithValue(dayRepo)],
    );
    addTearDown(container.dispose);

    final sub = container.listen(dayViewProvider(DayKey(date)), (_, _) {});
    addTearDown(sub.close);

    await container.read(dayViewProvider(DayKey(date)).future);

    dayRepo.failNextDay = true;
    await expectLater(
      container.read(dayViewProvider(DayKey(date)).notifier).reload(),
      throwsA(isA<Exception>()),
    );

    final state = container.read(dayViewProvider(DayKey(date)));
    expect(state.hasError, isTrue);
    expect(state.valueOrNull?.didCount, 1);
  });

  test('normalizes the day key to a single date-only element', () async {
    final dayRepo = _FakeDayPeriodRepository(_dayView(date));
    final container = ProviderContainer(
      overrides: [dayPeriodRepositoryProvider.overrideWithValue(dayRepo)],
    );
    addTearDown(container.dispose);

    final morning = DateTime(2026, 11, 18, 9, 30);
    final midnight = DateTime(2026, 11, 18);
    expect(DayKey(morning), DayKey(midnight));
    expect(DayKey(morning).hashCode, DayKey(midnight).hashCode);

    final sub = container.listen(dayViewProvider(DayKey(morning)), (_, _) {});
    addTearDown(sub.close);

    await container.read(dayViewProvider(DayKey(morning)).future);
    await container.read(dayViewProvider(DayKey(midnight)).future);

    expect(dayRepo.dayCalls, [midnight]);
    expect(
      container.read(dayViewProvider(DayKey(morning))),
      same(container.read(dayViewProvider(DayKey(midnight)))),
    );
  });
}
