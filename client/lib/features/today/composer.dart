import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../data/api_client.dart';
import '../../data/models.dart';

class Composer extends StatefulWidget {
  const Composer({super.key, required this.onSend, this.continuationTitle});

  final Future<Entry> Function(String text, {String? requestId}) onSend;
  final String? continuationTitle;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  bool _sending = false;
  // 发送失败时保留，重试复用同一个 request_id，避免服务端已收到但客户端超时时重复记录。
  String? _pendingRequestId;
  // 记录 _pendingRequestId 对应的文本：文本变了就必须换新的幂等键。
  String? _pendingText;

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _continuePrevious() {
    final title = widget.continuationTitle;
    if (title == null || title.trim().isEmpty) return;
    final text = '继续「${title.trim()}」，';
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _focusNode.requestFocus();
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    if (_pendingText != text) {
      // 内容变了就换新的幂等键，避免服务端把新内容当成旧请求。
      _pendingRequestId = null;
    }
    final requestId = _pendingRequestId ?? const Uuid().v4();
    setState(() {
      _sending = true;
      _pendingRequestId = requestId;
      _pendingText = text;
    });
    try {
      await widget.onSend(text, requestId: requestId);
      _controller.clear();
      _pendingRequestId = null;
      _pendingText = null;
    } catch (error) {
      final message = error is ApiException ? error.message : '发送失败，请重试';
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final continuation = widget.continuationTitle?.trim();
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (continuation != null && continuation.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: ActionChip(
                  key: const Key('continueChip'),
                  avatar: const Icon(Icons.subdirectory_arrow_right, size: 16),
                  label: Text(
                    '继续「${continuation.length > 18 ? '${continuation.substring(0, 18)}…' : continuation}」',
                  ),
                  onPressed: _continuePrevious,
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('composerField'),
                    controller: _controller,
                    focusNode: _focusNode,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 500,
                    maxLengthEnforcement: MaxLengthEnforcement.enforced,
                    textInputAction: TextInputAction.newline,
                    decoration: const InputDecoration(
                      hintText: '说一句今天做了什么…',
                      // Keep the built-in counter visible: the 500-char cap is
                      // enforced, so the user must see where the limit is instead
                      // of having text silently dropped.
                      counterText: null,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  key: const Key('sendButton'),
                  onPressed: _sending ? null : _send,
                  icon: _sending
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
