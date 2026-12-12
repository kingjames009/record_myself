import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/api_client.dart';
import '../../data/habit_models.dart';
import '../../state/providers.dart';

const _scenes = [
  ('work_block', '工作时段'),
  ('lunch', '午休'),
  ('commute_home', '到家'),
  ('before_sleep', '睡前'),
  ('anytime', '任意时间'),
];

class HabitsPage extends ConsumerWidget {
  const HabitsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = DayKey(DateTime.now());
    final overview = ref.watch(habitOverviewProvider(key));
    return Scaffold(
      appBar: AppBar(title: const Text('习惯管理')),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _edit(context, ref, null, key),
        child: const Icon(Icons.add),
      ),
      body: overview.when(
        data: (data) {
          final habits = data.habits;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final scene in _scenes)
                if (habits.any((habit) => habit.scene == scene.$1)) ...[
                  Text(
                    scene.$2,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  for (final habit in habits.where((h) => h.scene == scene.$1))
                    Card(
                      child: ListTile(
                        title: Text(habit.name),
                        subtitle: Text(
                          [
                            if (habit.cue != null) '提示：${habit.cue}',
                            if (habit.twoMinuteVersion != null)
                              '两分钟：${habit.twoMinuteVersion}',
                            if (habit.mantra != null) '顺口溜：${habit.mantra}',
                          ].join('\n'),
                        ),
                        onTap: () => _edit(context, ref, habit, key),
                        trailing: PopupMenuButton<String>(
                          onSelected: (value) async {
                            if (value == 'archive') {
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (context) => AlertDialog(
                                  title: const Text('归档这个习惯？'),
                                  content: const Text('历史日志会保留，首页不再显示。'),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(context, false),
                                      child: const Text('取消'),
                                    ),
                                    FilledButton(
                                      onPressed: () => Navigator.pop(context, true),
                                      child: const Text('归档'),
                                    ),
                                  ],
                                ),
                              );
                              if (ok != true) return;
                              try {
                                await ref
                                    .read(habitRepositoryProvider)
                                    .archiveHabit(habit.id);
                                ref.invalidate(habitOverviewProvider(key));
                              } catch (error) {
                                if (context.mounted) {
                                  final msg = error is ApiException
                                      ? error.message
                                      : '归档失败';
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(msg)),
                                  );
                                }
                              }
                            }
                          },
                          itemBuilder: (context) => const [
                            PopupMenuItem(value: 'archive', child: Text('归档')),
                          ],
                        ),
                      ),
                    ),
                ],
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: TextButton(
            onPressed: () => ref.invalidate(habitOverviewProvider(key)),
            child: const Text('加载失败，重试'),
          ),
        ),
      ),
    );
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    HabitItem? habit,
    DayKey key,
  ) async {
    final name = TextEditingController(text: habit?.name ?? '');
    final cue = TextEditingController(text: habit?.cue ?? '');
    final twoMinute =
        TextEditingController(text: habit?.twoMinuteVersion ?? '');
    final mantra = TextEditingController(text: habit?.mantra ?? '');
    final stackAfter = TextEditingController(text: habit?.stackAfter ?? '');
    var scene = habit?.scene ?? 'anytime';
    var kind = habit?.kind ?? 'good';
    var saving = false;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(habit == null ? '新建习惯' : '编辑习惯'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: '名称'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: scene,
                  decoration: const InputDecoration(labelText: '场景'),
                  items: [
                    for (final item in _scenes)
                      DropdownMenuItem(value: item.$1, child: Text(item.$2)),
                  ],
                  onChanged: (value) => setState(() => scene = value ?? 'anytime'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: kind,
                  decoration: const InputDecoration(labelText: '类型'),
                  items: const [
                    DropdownMenuItem(value: 'good', child: Text('好习惯')),
                    DropdownMenuItem(value: 'bad', child: Text('坏习惯')),
                  ],
                  onChanged: (value) => setState(() => kind = value ?? 'good'),
                ),
                TextField(
                  controller: cue,
                  decoration: const InputDecoration(labelText: '提示（cue）'),
                ),
                TextField(
                  controller: twoMinute,
                  decoration: const InputDecoration(
                    labelText: '两分钟版本',
                    helperText: '好习惯必须填：两分钟是启动的关键',
                  ),
                ),
                TextField(
                  controller: mantra,
                  decoration: const InputDecoration(labelText: '顺口溜（可选）'),
                ),
                TextField(
                  controller: stackAfter,
                  decoration: const InputDecoration(labelText: '叠加在哪个习惯后（可选）'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final title = name.text.trim();
                      final version = twoMinute.text.trim();
                      if (title.isEmpty) {
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          const SnackBar(content: Text('名称不能为空')),
                        );
                        return;
                      }
                      if (kind == 'good' && version.isEmpty) {
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          const SnackBar(content: Text('两分钟版本是启动的关键')),
                        );
                        return;
                      }
                      setState(() => saving = true);
                      try {
                        if (habit == null) {
                          await ref.read(habitRepositoryProvider).createHabit(
                                name: title,
                                kind: kind,
                                scene: scene,
                                cue: cue.text.trim().isEmpty ? null : cue.text.trim(),
                                twoMinuteVersion:
                                    version.isEmpty ? null : version,
                                mantra: mantra.text.trim().isEmpty
                                    ? null
                                    : mantra.text.trim(),
                                stackAfter: stackAfter.text.trim().isEmpty
                                    ? null
                                    : stackAfter.text.trim(),
                              );
                        } else {
                          await ref.read(habitRepositoryProvider).updateHabit(
                                habit.id,
                                name: title,
                                scene: scene,
                                cue: cue.text.trim().isEmpty ? null : cue.text.trim(),
                                twoMinuteVersion:
                                    version.isEmpty ? null : version,
                                mantra: mantra.text.trim().isEmpty
                                    ? null
                                    : mantra.text.trim(),
                                stackAfter: stackAfter.text.trim().isEmpty
                                    ? null
                                    : stackAfter.text.trim(),
                              );
                        }
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext, true);
                        }
                      } catch (error) {
                        if (dialogContext.mounted) {
                          setState(() => saving = false);
                          final msg =
                              error is ApiException ? error.message : '保存失败';
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            SnackBar(content: Text(msg)),
                          );
                        }
                      }
                    },
              child: Text(saving ? '保存中…' : '保存'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    cue.dispose();
    twoMinute.dispose();
    mantra.dispose();
    stackAfter.dispose();
    if (saved == true) ref.invalidate(habitOverviewProvider(key));
  }
}
