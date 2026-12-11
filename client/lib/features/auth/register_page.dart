import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/api_client.dart';
import '../../state/providers.dart';

class RegisterPage extends ConsumerStatefulWidget {
  const RegisterPage({super.key, required this.onRegistered, required this.onLogin});

  final VoidCallback onRegistered;
  final VoidCallback onLogin;

  @override
  ConsumerState<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends ConsumerState<RegisterPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).register(
            _email.text.trim(),
            _password.text,
            'Asia/Shanghai',
          );
      widget.onRegistered();
    } catch (error) {
      setState(() {
        _error = error is ApiException ? error.message : '注册失败，请重试';
      });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('创建账号')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  key: const Key('emailField'),
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: '邮箱'),
                  validator: (value) =>
                      (value == null || value.trim().isEmpty) ? '请输入邮箱' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('passwordField'),
                  controller: _password,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: '密码（至少 8 位）'),
                  validator: (value) {
                    if (value == null || value.isEmpty) return '请输入密码';
                    if (value.length < 8) return '密码至少 8 位';
                    return null;
                  },
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  key: const Key('submitButton'),
                  onPressed: _submitting ? null : _submit,
                  child: _submitting
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('注册'),
                ),
                TextButton(onPressed: widget.onLogin, child: const Text('已有账号？登录')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
