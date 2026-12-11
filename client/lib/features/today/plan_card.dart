import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/api_client.dart';
import '../../data/day_period_models.dart';
import '../../state/providers.dart';

class PlanCard extends ConsumerStatefulWidget {
  const PlanCard({super.key, required this.date, required this.plan});

  final DateTime date;
  final DailyPlan? plan;

  @override
  ConsumerState<PlanCard> createState() => _PlanCardState();
}

class _PlanCardState extends ConsumerState<PlanCard> {
  final _titleController = TextEditingController();
  final _minutesController = TextEditingController();
  bool _editing = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _editing = widget.plan == null;
    _fillControllers(widget.plan);
  }

  @override
  void didUpdateWidget(covariant PlanCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.plan?.id != widget.plan?.id ||
        oldWidget.plan?.status != widget.plan?.status) {
      _editing = widget.plan == null;
      _fillControllers(widget.plan);
    }
  }

  void _fillControllers(DailyPlan? plan) {
    _titleController.text = plan?.title ?? '';
    final minutes = plan?.expectedMinutes;
    _minutesController.text = minutes == null ? '' : '$minutes';
  }

  @override
  void dispose() {
    _titleController.dispose();
    _minutesController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final title = _titleController.text.trim();
    if (title.isEmpty || _busy) return;
    final minutes = int.tryParse(_minutesController.text.trim());
    setState(() => _busy = true);
    try {
      await ref.read(planRepositoryProvider).savePlan(
            widget.date,
            title: title,
            expectedMinutes: minutes,
          );
      if (mounted) setState(() => _editing = false);
      _reloadDay();
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _check(String status) async {
    if (_busy) return;
    String? blocker;
    if (status != 'done') {
      blocker = await _askBlocker(status);
      if (blocker == null) return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(planRepositoryProvider).checkPlan(
            widget.date,
            status: status,
            blocker: (blocker ?? '').isEmpty ? null : blocker,
          );
      _reloadDay();
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _askBlocker(String status) async {
    final controller = TextEditingController();
    const reasons = ['刷视频', '刷手机', '太累', '不知道从哪开始', '被打断'];
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(status == 'partial' ? '做了一部分，卡在哪？' : '没做，被什么耽搁了？'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final reason in reasons)
                  ActionChip(
                    label: Text(reason),
                    onPressed: () => controller.text = reason,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: controller,
              maxLength: 200,
              decoration: const InputDecoration(
                hintText: '也可以自己写',
                counterText: '',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  void _reloadDay() {
    if (!mounted) return;
    ref.invalidate(dayViewProvider(DayKey(widget.date)));
  }

  void _showError(Object error) {
    if (!mounted) return;
    final message = error is ApiException ? error.message : '保存失败，请重试';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final plan = widget.plan;
    final checked = plan != null && plan.status != 'pending';
    return Card(
      key: const Key('planCard'),
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '今天只做两分钟，做哪件？',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
                const Spacer(),
                if (checked) _StatusChip(status: plan.status),
              ],
            ),
            const SizedBox(height: 8),
            if (_editing || plan == null)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _titleController,
                    maxLength: 120,
                    decoration: const InputDecoration(
                      hintText: '只写一件，两分钟能开始',
                      counterText: '',
                    ),
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      SizedBox(
                        width: 110,
                        child: TextField(
                          controller: _minutesController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            hintText: '想做多久（可选）',
                            isDense: true,
                          ),
                        ),
                      ),
                      const Spacer(),
                      FilledButton(
                        key: const Key('planSaveButton'),
                        onPressed: _busy ? null : _save,
                        child: Text(_busy ? '保存中…' : '保存'),
                      ),
                    ],
                  ),
                ],
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    plan.title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (plan.expectedMinutes != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      '预计 ${plan.expectedMinutes} 分钟',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                  if (plan.status == 'pending') ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton.tonal(
                          key: const Key('planDoneButton'),
                          onPressed: _busy ? null : () => _check('done'),
                          child: const Text('完成'),
                        ),
                        OutlinedButton(
                          onPressed: _busy ? null : () => _check('partial'),
                          child: const Text('做了一部分'),
                        ),
                        TextButton(
                          onPressed: _busy ? null : () => _check('missed'),
                          child: const Text('没做'),
                        ),
                      ],
                    ),
                  ] else ...[
                    if (plan.blocker != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        '原因：${plan.blocker}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                    const SizedBox(height: 4),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                                _editing = true;
                                _fillControllers(plan);
                              }),
                      child: const Text('修改计划'),
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      'done' => ('完成', const Color(0xFF2E7D6F)),
      'partial' => ('做了一部分', const Color(0xFFD9862F)),
      'missed' => ('没做', const Color(0xFFC9483B)),
      _ => ('待对照', const Color(0xFF6F7C76)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: color),
      ),
    );
  }
}
