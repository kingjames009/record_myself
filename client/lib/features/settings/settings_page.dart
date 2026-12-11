import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/api_client.dart';
import '../../state/providers.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key, required this.onLoggedOut, this.onBack});

  final VoidCallback onLoggedOut;
  final VoidCallback? onBack;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  bool _busy = false;
  bool _loading = true;
  bool _windowEnabled = false;
  TimeOfDay _start = const TimeOfDay(hour: 6, minute: 0);
  TimeOfDay _end = const TimeOfDay(hour: 22, minute: 0);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final user = await ref.read(settingsRepositoryProvider).me();
      final start = _parse(user.dayWindowStart);
      final end = _parse(user.dayWindowEnd);
      if (!mounted) return;
      setState(() {
        _windowEnabled = start != null && end != null;
        if (start != null) _start = start;
        if (end != null) _end = end;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  TimeOfDay? _parse(String? value) {
    if (value == null) return null;
    final parts = value.split(':');
    if (parts.length < 2) return null;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return null;
    return TimeOfDay(hour: hour, minute: minute);
  }

  String _format(TimeOfDay value) =>
      '${value.hour.toString().padLeft(2, '0')}:'
      '${value.minute.toString().padLeft(2, '0')}';

  int _minutes(TimeOfDay value) => value.hour * 60 + value.minute;

  Future<void> _pick(bool isStart) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: isStart ? _start : _end,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        _start = picked;
      } else {
        _end = picked;
      }
    });
  }

  Future<void> _saveWindow() async {
    if (_busy) return;
    if (_windowEnabled && _minutes(_start) >= _minutes(_end)) {
      _showMessage('开始时间必须早于结束时间');
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(settingsRepositoryProvider).updateDayWindow(
            start: _windowEnabled ? _format(_start) : null,
            end: _windowEnabled ? _format(_end) : null,
          );
      ref.invalidate(dayViewProvider);
      _showMessage('统计窗口已保存');
    } catch (error) {
      _showMessage(error is ApiException ? error.message : '保存失败，请重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _logout() async {
    setState(() => _busy = true);
    try {
      await ref.read(authRepositoryProvider).logout();
      widget.onLoggedOut();
    } catch (error) {
      final message = error is ApiException ? error.message : '退出失败，请重试';
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('设置'),
        leading: BackButton(onPressed: widget.onBack),
      ),
      body: ListView(
        children: [
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('记一下'),
            subtitle: Text('一句话记录，自动整理成日/周/月统计'),
          ),
          const Divider(height: 1),
          if (_loading)
            const ListTile(
              leading: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              title: Text('读取统计设置…'),
            )
          else ...[
            SwitchListTile(
              key: const Key('windowSwitch'),
              secondary: const Icon(Icons.schedule),
              title: const Text('每日统计窗口'),
              subtitle: const Text('只影响日统计饼图；关闭时只统计已记录时长'),
              value: _windowEnabled,
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _windowEnabled = value),
            ),
            if (_windowEnabled) ...[
              ListTile(
                key: const Key('windowStartTile'),
                leading: const Icon(Icons.wb_sunny_outlined),
                title: const Text('开始时间'),
                trailing: Text(
                  _format(_start),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                onTap: _busy ? null : () => _pick(true),
              ),
              ListTile(
                key: const Key('windowEndTile'),
                leading: const Icon(Icons.nightlight_outlined),
                title: const Text('结束时间'),
                trailing: Text(
                  _format(_end),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                onTap: _busy ? null : () => _pick(false),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Text(
                  '${_format(_start)}–${_format(_end)} · 共 '
                  '${_minutes(_end) - _minutes(_start)} 分钟',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: FilledButton(
                key: const Key('windowSaveButton'),
                onPressed: _busy ? null : _saveWindow,
                child: Text(_busy ? '保存中…' : '保存窗口设置'),
              ),
            ),
          ],
          const Divider(height: 1),
          const ListTile(
            leading: Icon(Icons.lock_outline),
            title: Text('隐私'),
            subtitle: Text('数据只用于你自己的统计；解析由第三方模型服务完成'),
          ),
          ListTile(
            key: const Key('logoutButton'),
            leading: const Icon(Icons.logout),
            title: const Text('退出登录'),
            onTap: _busy ? null : _logout,
          ),
        ],
      ),
    );
  }
}
