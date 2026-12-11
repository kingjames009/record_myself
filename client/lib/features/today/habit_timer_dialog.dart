import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/api_client.dart';
import '../../data/habit_models.dart';
import '../../state/providers.dart';

class HabitTimerDialog extends ConsumerStatefulWidget {
  const HabitTimerDialog({super.key, required this.habit});

  final HabitItem habit;

  @override
  ConsumerState<HabitTimerDialog> createState() => _HabitTimerDialogState();
}

class _HabitTimerDialogState extends ConsumerState<HabitTimerDialog> {
  static const _step = 120;
  Timer? _timer;
  int _remaining = _step;
  bool _finished = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (_remaining <= 1) {
        timer.cancel();
        setState(() {
          _remaining = 0;
          _finished = true;
        });
      } else {
        setState(() {
          _remaining -= 1;
        });
      }
    });
  }

  Future<void> _save({required bool continued}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await ref.read(habitRepositoryProvider).logHabit(
            widget.habit.id,
            status: continued ? 'continued' : 'two_minute',
            minutes: continued ? 4 : 2,
          );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      final message = error is ApiException ? error.message : '保存失败';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final minutes = _remaining ~/ 60;
    final seconds = _remaining % 60;
    final progress = 1 - (_remaining / _step);
    return AlertDialog(
      title: Text(widget.habit.twoMinuteVersion ?? widget.habit.name),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 96,
            width: 96,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CircularProgressIndicator(value: progress.clamp(0, 1)),
                Text(
                  _finished
                      ? '完成'
                      : '${minutes.toString().padLeft(2, '0')}:'
                          '${seconds.toString().padLeft(2, '0')}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _finished ? '两分钟也算成功' : '只做两分钟，先启动',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        if (_finished)
          FilledButton(
            key: const Key('finishHabitButton'),
            onPressed: _saving ? null : () => _save(continued: false),
            child: Text(_saving ? '保存中…' : '结束并记录'),
          )
        else
          TextButton(
            onPressed: _saving
                ? null
                : () {
                    setState(() {
                      _remaining += _step;
                      _finished = false;
                    });
                    _start();
                  },
            child: const Text('继续 2 分钟'),
          ),
      ],
    );
  }
}
