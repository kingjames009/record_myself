import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/api_client.dart';
import '../../data/habit_models.dart';
import '../../state/providers.dart';
import 'habit_timer_dialog.dart';
import 'urge_dialog.dart';

class HabitHomeCard extends ConsumerWidget {
  const HabitHomeCard({super.key, required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = DayKey(date);
    final overview = ref.watch(habitOverviewProvider(key));
    return Card(
      key: const Key('habitHomeCard'),
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        child: overview.when(
          data: (data) => _content(context, ref, data, key),
          loading: () => const SizedBox(
            height: 48,
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
          error: (_, _) => Row(
            children: [
              const Expanded(child: Text('习惯数据加载失败')),
              TextButton(
                onPressed: () => ref.invalidate(habitOverviewProvider(key)),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _content(
    BuildContext context,
    WidgetRef ref,
    HabitOverview data,
    DayKey key,
  ) {
    final theme = Theme.of(context);
    final goodHabits = data.habits.where((item) => item.kind == 'good').toList();
    final done = data.environment.where((item) => item.done).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                data.identityStatement?.isNotEmpty == true
                    ? data.identityStatement!
                    : '写下你想成为的人',
                key: const Key('identityText'),
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            IconButton(
              key: const Key('editIdentityButton'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.edit_outlined, size: 18),
              onPressed: () => _editIdentity(context, ref, data.identityStatement),
            ),
          ],
        ),
        Text(
          '本周身份票数 ${data.votes} · 今天两分钟 ${data.twoMinuteCount} 次 · '
          '冲动 ${data.urgeCount} 次',
          style: theme.textTheme.bodySmall,
        ),
        const Divider(height: 18),
        Text(
          '下班仪式',
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
        if (goodHabits.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Text('还没有好习惯'),
          )
        else
          for (final habit in goodHabits.take(3))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(habit.name),
                        if (habit.cue != null)
                          Text(
                            '提示：${habit.cue}',
                            style: theme.textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  if (habit.todayStatus != null)
                    Text(
                      habit.todayStatus == 'two_minute' ? '已启动' : '已记录',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  TextButton(
                    key: Key('startHabit_${habit.id}'),
                    onPressed: () => _startTimer(context, ref, habit, key),
                    child: const Text('2 分钟'),
                  ),
                ],
              ),
            ),
        const SizedBox(height: 4),
        Row(
          children: [
            OutlinedButton.icon(
              key: const Key('urgeButton'),
              onPressed: () => _logUrge(context, ref, key),
              icon: const Icon(Icons.pause_circle_outline, size: 16),
              label: const Text('想刷了？'),
            ),
            const Spacer(),
            Text(
              '环境 $done/${data.environment.length}',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
        ExpansionTile(
          key: const Key('environmentSection'),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 4),
          title: const Text('环境设计', style: TextStyle(fontSize: 12.5)),
          children: [
            for (final item in data.environment)
              CheckboxListTile(
                key: Key('env_${item.id}'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(item.label, style: const TextStyle(fontSize: 12.5)),
                value: item.done,
                onChanged: (value) => _toggleEnvironment(
                  context,
                  ref,
                  item.id,
                  value ?? false,
                  key,
                ),
              ),
          ],
        ),
      ],
    );
  }

  Future<void> _startTimer(
    BuildContext context,
    WidgetRef ref,
    HabitItem habit,
    DayKey key,
  ) async {
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => HabitTimerDialog(habit: habit),
    );
    if (changed == true) ref.invalidate(habitOverviewProvider(key));
  }

  Future<void> _logUrge(BuildContext context, WidgetRef ref, DayKey key) async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (context) => const UrgeDialog(),
    );
    if (changed == true) ref.invalidate(habitOverviewProvider(key));
  }

  Future<void> _toggleEnvironment(
    BuildContext context,
    WidgetRef ref,
    String itemId,
    bool done,
    DayKey key,
  ) async {
    try {
      await ref
          .read(habitRepositoryProvider)
          .checkEnvironment(itemId, done: done);
      ref.invalidate(habitOverviewProvider(key));
    } catch (error) {
      final message = error is ApiException ? error.message : '保存失败';
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    }
  }

  Future<void> _editIdentity(
    BuildContext context,
    WidgetRef ref,
    String? current,
  ) async {
    final controller = TextEditingController(text: current ?? '');
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('我想成为一个什么样的人'),
        content: TextField(
          controller: controller,
          maxLength: 200,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '例如：我是一个先做两分钟的人',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null) return;
    try {
      await ref.read(habitRepositoryProvider).updateIdentity(value);
      ref.invalidate(habitOverviewProvider(DayKey(date)));
    } catch (error) {
      final message = error is ApiException ? error.message : '保存失败';
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    }
  }
}
