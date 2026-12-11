import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/api_client.dart';
import '../../state/providers.dart';

class UrgeDialog extends ConsumerStatefulWidget {
  const UrgeDialog({super.key});

  @override
  ConsumerState<UrgeDialog> createState() => _UrgeDialogState();
}

class _UrgeDialogState extends ConsumerState<UrgeDialog> {
  static const _reasons = [
    ('bored', '无聊'),
    ('tired', '累'),
    ('anxious', '焦虑'),
    ('habit', '习惯'),
    ('lonely', '孤独'),
    ('other', '其他'),
  ];
  Timer? _timer;
  int _seconds = 10;
  String _trigger = 'habit';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (_seconds <= 1) {
        timer.cancel();
        setState(() => _seconds = 0);
      } else {
        setState(() => _seconds -= 1);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _submit({required bool substitute}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await ref.read(habitRepositoryProvider).logUrge(
            trigger: _trigger,
            action: substitute ? 'substitute' : 'scroll',
            resisted: substitute,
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
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('想刷了？'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _seconds > 0 ? '先等 $_seconds 秒' : '10 秒到了，你来决定',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 10),
          const Text('现在是什么感觉？'),
          Wrap(
            spacing: 6,
            children: [
              for (final item in _reasons)
                ChoiceChip(
                  label: Text(item.$2),
                  selected: _trigger == item.$1,
                  onSelected: (_) => setState(() => _trigger = item.$1),
                ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: _saving ? null : () => _submit(substitute: false),
          child: const Text('还是刷'),
        ),
        FilledButton(
          key: const Key('urgeSubstituteButton'),
          onPressed: _saving ? null : () => _submit(substitute: true),
          child: const Text('做点别的'),
        ),
      ],
    );
  }
}
