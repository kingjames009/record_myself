import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/api_client.dart';
import '../../data/summary_models.dart';
import '../../state/providers.dart';

const _muted = Color(0xFF6F7C76);
const _soft = Color(0xFF96A29C);
const _amber = Color(0xFF9A6A2E);
const _amberBg = Color(0xFFFBF3E7);
const _focusBg = Color(0xFFF3F9F6);
const _focusText = Color(0xFF2C4A42);

const TextStyle _sectionTitleStyle = TextStyle(
  fontSize: 10.5,
  fontWeight: FontWeight.w700,
  letterSpacing: 0.8,
  color: _soft,
);

const TextStyle _bodyStyle = TextStyle(
  fontSize: 13,
  height: 1.75,
  color: Color(0xFF33403B),
);

/// Opens the five-section review sheet for the selected period.
Future<void> showReviewSheet(
  BuildContext context, {
  required String periodType,
  required DateTime periodStart,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.92,
      child: ReviewSheet(periodType: periodType, periodStart: periodStart),
    ),
  );
}

/// AI review for one period: fixed five sections when the backend can split
/// them, the raw `content` otherwise.
class ReviewSheet extends ConsumerStatefulWidget {
  const ReviewSheet({
    super.key,
    required this.periodType,
    required this.periodStart,
  });

  final String periodType;
  final DateTime periodStart;

  @override
  ConsumerState<ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends ConsumerState<ReviewSheet> {
  late Future<Summary> _future;

  @override
  void initState() {
    super.initState();
    _future = _generate(force: false);
  }

  Future<Summary> _generate({required bool force}) {
    return ref
        .read(summaryRepositoryProvider)
        .generate(widget.periodType, widget.periodStart, force: force);
  }

  void _regenerate() {
    setState(() {
      _future = _generate(force: true);
    });
  }

  void _retry() {
    setState(() {
      _future = _generate(force: false);
    });
  }

  String get _title {
    switch (widget.periodType) {
      case 'week':
        return '本周复盘';
      case 'month':
        return '本月复盘';
      case 'day':
        return '${widget.periodStart.month}/${widget.periodStart.day} 复盘';
      default:
        return '${widget.periodStart.year} 年复盘';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const Key('reviewSheet'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(context),
        Flexible(
          child: FutureBuilder<Summary>(
            future: _future,
            builder: (context, snapshot) {
              // A new future keeps the previous snapshot data/error while it is
              // pending, so check the connection state before rendering either.
              if (snapshot.connectionState == ConnectionState.waiting) {
                return _loading();
              }
              if (snapshot.hasError) return _error(snapshot.error);
              final summary = snapshot.data;
              if (summary == null) return _loading();
              return _content(summary);
            },
          ),
        ),
      ],
    );
  }

  Widget _header(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 10, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'AI 复盘',
                  style: TextStyle(
                    fontSize: 9.5,
                    letterSpacing: 1.0,
                    color: _soft,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: const Key('reviewClose'),
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.close, size: 18),
            tooltip: '关闭',
            color: _muted,
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 32, height: 32),
            padding: EdgeInsets.zero,
          ),
        ],
      ),
    );
  }

  Widget _loading() {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 48),
      child: Center(
        child: Text(
          '正在复盘…',
          key: Key('reviewLoading'),
          style: TextStyle(fontSize: 13, color: _muted),
        ),
      ),
    );
  }

  Widget _error(Object? error) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _errorText(error),
            key: const Key('reviewError'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: Color(0xFF33403B)),
          ),
          const SizedBox(height: 12),
          FilledButton.tonal(
            key: const Key('reviewRetry'),
            onPressed: _retry,
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }

  Widget _content(Summary summary) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '生成于 ${_monthDay(summary.generatedAt)} ${_hhmm(summary.generatedAt)}',
            key: const Key('reviewGeneratedAt'),
            style: const TextStyle(fontSize: 10.5, color: _soft),
          ),
          if (summary.stale) ...[
            const SizedBox(height: 10),
            Container(
              key: const Key('reviewStale'),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
              decoration: BoxDecoration(
                color: _amberBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                '活动有更新，建议重新生成',
                style: TextStyle(fontSize: 10.5, color: _amber),
              ),
            ),
          ],
          const SizedBox(height: 14),
          if (summary.sections.isEmpty)
            Text(
              summary.content,
              key: const Key('reviewPlainContent'),
              style: _bodyStyle,
            )
          else
            for (final section in summary.sections) _section(section),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              key: const Key('reviewRegenerate'),
              onPressed: _regenerate,
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF33403B),
                backgroundColor: const Color(0xFFF8FBF9),
                side: const BorderSide(color: Color(0xFFDDE7E1)),
                padding: const EdgeInsets.symmetric(vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text(
                '重新生成',
                style: TextStyle(fontSize: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(SummarySection section) {
    final title = _bracketedTitle(section.title);
    final focus = title.contains('下期观察');
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: _sectionTitleStyle),
          const SizedBox(height: 6),
          if (focus)
            Container(
              key: const Key('reviewFocus'),
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
              decoration: const BoxDecoration(
                color: _focusBg,
                border: Border(left: BorderSide(color: Color(0xFF2E7D6F), width: 2)),
                borderRadius: BorderRadius.horizontal(right: Radius.circular(8)),
              ),
              child: Text(
                section.body,
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.7,
                  color: _focusText,
                ),
              ),
            )
          else
            Text(section.body, style: _bodyStyle),
        ],
      ),
    );
  }
}

/// Renders a section heading in the literal `【标题】` form used by the spec.
String _bracketedTitle(String title) {
  final trimmed = title.trim();
  if (trimmed.startsWith('【') && trimmed.endsWith('】')) return trimmed;
  return '【$trimmed】';
}

String _errorText(Object? error) {
  if (error is ApiException) {
    switch (error.code) {
      case 'INSUFFICIENT_DATA':
        return '本期活动少于 2 条，先多记几条';
      case 'SUMMARY_FAILED':
        return '生成失败，稍后重试';
    }
  }
  return '加载失败，请重试';
}

String _monthDay(DateTime time) {
  final local = time.toLocal();
  return '${local.month}/${local.day}';
}

String _hhmm(DateTime time) {
  final local = time.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
}
