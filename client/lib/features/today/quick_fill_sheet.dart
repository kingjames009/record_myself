import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/providers.dart';

/// 记录后的一次性补全：给缺时长/缺情绪的活动快速补数据。
class QuickFillSheet extends ConsumerStatefulWidget {
  const QuickFillSheet({super.key, required this.activities});

  final List<Activity> activities;

  @override
  ConsumerState<QuickFillSheet> createState() => _QuickFillSheetState();
}

class _QuickFillSheetState extends ConsumerState<QuickFillSheet> {
  final _durations = <String, int?>{};
  final _moods = <String, int?>{};
  final _controllers = <String, TextEditingController>{};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    for (final activity in widget.activities) {
      _durations[activity.id] = activity.durationMinutes;
      _moods[activity.id] = activity.moodScore;
      _controllers[activity.id] = TextEditingController(
        text: activity.durationMinutes == null ? '' : '${activity.durationMinutes}',
      );
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    final repo = ref.read(activitiesRepositoryProvider);
    try {
      for (final activity in widget.activities) {
        final duration = _durations[activity.id];
        final mood = _moods[activity.id];
        if (duration == null && mood == null) continue;
        await repo.updateActivity(
          activity.id,
          version: activity.version,
          durationMinutes: activity.behaviorKind == 'did' ? duration : null,
          moodScore: mood,
          moodLabel: _moodLabel(mood),
          valence: _valence(mood),
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      final message = error is ApiException ? error.message : '保存失败，请重试';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _moodLabel(int? mood) => switch (mood) {
        2 => '好',
        0 => '一般',
        -2 => '差',
        _ => null,
      };

  String? _valence(int? mood) => switch (mood) {
        2 => 'positive',
        0 => 'neutral',
        -2 => 'negative',
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '补一下数据',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: _busy ? null : () => Navigator.pop(context, false),
                  child: const Text('跳过'),
                ),
              ],
            ),
            Text(
              '补上时长或感受，统计和问题卡会更准',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final activity in widget.activities)
                    _ActivityFillRow(
                      activity: activity,
                      duration: _durations[activity.id],
                      mood: _moods[activity.id],
                      controller: _controllers[activity.id]!,
                      onDuration: (value) => setState(() {
                        _durations[activity.id] = value;
                        if (value != null) {
                          _controllers[activity.id]!.text = '$value';
                        }
                      }),
                      onMood: (value) => setState(() => _moods[activity.id] = value),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('quickFillSave'),
                onPressed: _busy ? null : _save,
                child: Text(_busy ? '保存中…' : '保存'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActivityFillRow extends StatelessWidget {
  const _ActivityFillRow({
    required this.activity,
    required this.duration,
    required this.mood,
    required this.controller,
    required this.onDuration,
    required this.onMood,
  });

  final Activity activity;
  final int? duration;
  final int? mood;
  final TextEditingController controller;
  final ValueChanged<int?> onDuration;
  final ValueChanged<int?> onMood;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            activity.title,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          if (activity.behaviorKind == 'did') ...[
            const SizedBox(height: 6),
            Text('时长', style: theme.textTheme.labelSmall),
            Wrap(
              spacing: 6,
              children: [
                for (final minutes in [5, 10, 30, 60, 90])
                  ChoiceChip(
                    label: Text('$minutes'),
                    selected: duration == minutes,
                    onSelected: (_) => onDuration(minutes),
                  ),
                SizedBox(
                  width: 64,
                  child: TextField(
                    controller: controller,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      hintText: '自定义',
                      isDense: true,
                    ),
                    onChanged: (value) => onDuration(int.tryParse(value)),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 6),
          Text('感受', style: theme.textTheme.labelSmall),
          Wrap(
            spacing: 6,
            children: [
              for (final entry in const [(2, '好'), (0, '一般'), (-2, '差')])
                ChoiceChip(
                  label: Text(entry.$2),
                  selected: mood == entry.$1,
                  onSelected: (_) => onMood(entry.$1),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
