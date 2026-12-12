import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'usage_repository.dart';

class UsageSyncService {
  UsageSyncService(this._repository);

  static const _channel = MethodChannel('record_myself/usage');
  final UsageRepository _repository;
  bool _running = false;

  Future<bool> hasAccess() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('hasUsageAccess') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openAccessSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('openUsageAccessSettings');
    } catch (_) {}
  }

  Future<void> syncRecent() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android || _running) {
      return;
    }
    if (!await hasAccess()) return;
    _running = true;
    try {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final prefs = await SharedPreferences.getInstance();
      final backfilled = prefs.getBool('usage_backfill_done') ?? false;
      final days = backfilled ? 2 : 7;
      for (var offset = 0; offset < days; offset++) {
        await _syncDay(today.subtract(Duration(days: offset)));
      }
      await prefs.setBool('usage_backfill_done', true);
      await prefs.setString('usage_last_sync_at', now.toIso8601String());
      await prefs.remove('usage_last_sync_failed_at');
    } catch (_) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'usage_last_sync_failed_at',
        DateTime.now().toIso8601String(),
      );
    } finally {
      _running = false;
    }
  }

  Future<void> _syncDay(DateTime date) async {
    final start = DateTime(date.year, date.month, date.day);
    final end = DateTime(date.year, date.month, date.day, 23, 59, 59, 999);
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'queryDailyUsage',
      {
        'startMillis': start.millisecondsSinceEpoch,
        'endMillis': end.millisecondsSinceEpoch,
      },
    );
    if (result == null) return;
    final rawApps = (result['apps'] as List<dynamic>? ?? const []);
    final apps = rawApps
        .whereType<Map>()
        .map((item) {
          final map = Map<String, dynamic>.from(item);
          final minutes =
              (((map['foregroundMillis'] as num?)?.toInt() ?? 0) / 60000).round();
          if (minutes <= 0) return null;
          final first = (map['firstUsedAtMillis'] as num?)?.toInt();
          final last = (map['lastUsedAtMillis'] as num?)?.toInt();
          return <String, dynamic>{
            'package': map['package'],
            'label': map['label'] ?? map['package'],
            'foreground_minutes': minutes.clamp(0, 1440),
            'launch_count': ((map['launchCount'] as num?)?.toInt() ?? 0).clamp(0, 10000),
            'first_used_at': first == null
                ? null
                : DateTime.fromMillisecondsSinceEpoch(first).toIso8601String(),
            'last_used_at': last == null
                ? null
                : DateTime.fromMillisecondsSinceEpoch(last).toIso8601String(),
          };
        })
        .whereType<Map<String, dynamic>>()
        .toList();

    await _repository.sync(
      date: date,
      tz: DateTime.now().timeZoneName,
      unlockCount: (result['unlockCount'] as num?)?.toInt() ?? 0,
      screenOnMinutes: (result['screenOnMinutes'] as num?)?.toInt(),
      firstUnlockAtMillis: (result['firstUnlockAtMillis'] as num?)?.toInt(),
      apps: apps,
    );
  }
}
