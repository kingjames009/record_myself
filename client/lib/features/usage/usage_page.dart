import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/usage_models.dart';
import '../../state/providers.dart';

class UsagePage extends ConsumerWidget {
  const UsagePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = DayKey(DateTime.now());
    final day = ref.watch(usageDayProvider(key));
    final canCollect =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    return Scaffold(
      appBar: AppBar(title: const Text('使用数据')),
      body: RefreshIndicator(
        onRefresh: () async {
          await ref.read(usageSyncServiceProvider).syncRecent();
          ref.invalidate(usageDayProvider(key));
          ref.invalidate(habitOverviewProvider(key));
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (!canCollect)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('当前平台不支持自动采集使用数据'),
                ),
              )
            else
              day.when(
                data: (data) => _DayBody(data: data, dayKey: key),
                loading: () => const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (_, _) => Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        const Expanded(child: Text('使用数据加载失败')),
                        TextButton(
                          onPressed: () => ref.invalidate(usageDayProvider(key)),
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DayBody extends ConsumerWidget {
  const _DayBody({required this.data, required this.dayKey});

  final UsageDay data;
  final DayKey dayKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  data.synced ? '${data.shortVideoMinutes} 分钟' : '-- 分钟',
                  style: theme.textTheme.displaySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  data.synced
                      ? '短视频 · 解锁 ${data.unlockCount} 次'
                      : '今天还没同步',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  '手机统计 ${data.shortVideoMinutes} 分钟 / '
                  '你记录 ${data.recordedVideoMinutes} 分钟',
                  style: theme.textTheme.bodySmall,
                ),
                if (data.shortVideoMinutes > data.recordedVideoMinutes * 2 &&
                    data.shortVideoMinutes > 0)
                  Text(
                    '记录明显偏低',
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    FilledButton.tonal(
                      onPressed: () async {
                        final service = ref.read(usageSyncServiceProvider);
                        if (!await service.hasAccess()) {
                          await service.openAccessSettings();
                          return;
                        }
                        await service.syncRecent();
                        ref.invalidate(usageDayProvider(dayKey));
                        ref.invalidate(habitOverviewProvider(dayKey));
                      },
                      child: const Text('同步'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () => ref.read(usageSyncServiceProvider).openAccessSettings(),
                      child: const Text('使用权限'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text('App 排行', style: theme.textTheme.titleSmall),
        for (final app in data.apps.take(10))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(app.label),
            subtitle: Text(app.category),
            trailing: Text(
              '${app.foregroundMinutes} 分钟 · ${app.launchCount} 次',
            ),
          ),
      ],
    );
  }
}
