import 'package:flutter/material.dart';

import '../../data/day_period_models.dart';
import 'day_time.dart';

/// Group order used by the day timeline.
const timelineGroupOrder = ['morning', 'afternoon', 'evening', 'night', 'unknown'];

const _groupLabels = <String, String>{
  'morning': '上午',
  'afternoon': '下午',
  'evening': '晚上',
  'night': '夜里',
  'unknown': '未注明',
};

/// Category colors from the visual spec; dots only, never large areas.
const _categoryColors = <String, Color>{
  '运动': Color(0xFF2E7D6F),
  '工作': Color(0xFF5B7C99),
  '学习': Color(0xFF7A6BA8),
  '生活': Color(0xFFB08A4F),
  '社交': Color(0xFFC26B8A),
  '休息娱乐': Color(0xFFD9862F),
  '健康': Color(0xFFA45C5C),
  '其他': Color(0xFF8A958F),
};

const _lineColor = Color(0xFFE1EAE5);
const _metaColor = Color(0xFF6F7C76);
const _softColor = Color(0xFF96A29C);

Color categoryColor(String category) =>
    _categoryColors[category] ?? _categoryColors['其他']!;

String timelineGroupLabel(String group) => _groupLabels[group] ?? '未注明';

/// Day timeline: groups activities by [groupOf] and renders one row each.
class Timeline extends StatelessWidget {
  const Timeline({super.key, required this.activities, this.groupKeys});

  final List<TimelineActivity> activities;

  /// Optional per-group keys so callers can scroll a group into view.
  final Map<String, GlobalKey>? groupKeys;

  @override
  Widget build(BuildContext context) {
    final grouped = <String, List<TimelineActivity>>{};
    for (final activity in activities) {
      grouped.putIfAbsent(groupOf(activity), () => []).add(activity);
    }
    for (final group in grouped.values) {
      group.sort(_compareActivities);
    }
    final rawActivityIds = _lastActivityIds(activities);
    final groups = timelineGroupOrder.where(grouped.containsKey);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final group in groups)
          _TimelineGroup(
            group: group,
            activities: grouped[group]!,
            rawActivityIds: rawActivityIds,
            headerKey: groupKeys?[group],
          ),
      ],
    );
  }
}

class _TimelineGroup extends StatelessWidget {
  const _TimelineGroup({
    required this.group,
    required this.activities,
    required this.rawActivityIds,
    this.headerKey,
  });

  final String group;
  final List<TimelineActivity> activities;
  final Set<String> rawActivityIds;
  final GlobalKey? headerKey;

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: headerKey,
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            timelineGroupLabel(group),
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
              color: _softColor,
            ),
          ),
          const SizedBox(height: 2),
          for (final activity in activities)
            ActivityRow(
              activity: activity,
              showRawText: rawActivityIds.contains(activity.id),
            ),
        ],
      ),
    );
  }
}

/// A single activity row: time, category dot, title, duration/「忍住」 and meta.
class ActivityRow extends StatelessWidget {
  const ActivityRow({
    super.key,
    required this.activity,
    this.showRawText = false,
  });

  final TimelineActivity activity;

  /// The raw text hangs under the last activity of the same entry only.
  final bool showRawText;

  @override
  Widget build(BuildContext context) {
    final didNot = activity.behaviorKind == 'did_not';
    final dotColor = categoryColor(activity.category);
    final showTime = activity.timePrecision == 'minute' ||
        activity.timePrecision == 'hour' ||
        // `day` shows 当天 (spec §4.2); its recorded time stays in the meta row.
        activity.timePrecision == 'day';
    final duration = durationLabel(activity.durationMinutes);
    final meta = _metaParts(activity);
    final rawText = activity.rawText.trim();

    return Stack(
      children: [
        Positioned(
          left: 7,
          top: 0,
          bottom: 0,
          child: Container(width: 1, color: _lineColor),
        ),
        Positioned(
          left: 3,
          top: 15,
          child: Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: didNot ? Theme.of(context).scaffoldBackgroundColor : dotColor,
              border: didNot
                  ? Border.all(color: dotColor, width: 1.5)
                  : null,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 24, top: 8, bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (showTime) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(
                        timeLabel(activity),
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: _metaColor,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                  ],
                  Expanded(
                    child: Text(
                      activity.title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        height: 1.35,
                      ),
                    ),
                  ),
                  if (didNot)
                    const Padding(
                      padding: EdgeInsets.only(left: 8, top: 1),
                      child: _RetainTag(),
                    )
                  else if (duration.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(left: 8, top: 2),
                      child: Text(
                        duration,
                        style: const TextStyle(
                          fontSize: 11,
                          color: _metaColor,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                ],
              ),
              if (meta.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    meta.join(' · '),
                    style: const TextStyle(
                      fontSize: 12,
                      color: _metaColor,
                      height: 1.5,
                    ),
                  ),
                ),
              if (showRawText && rawText.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '原话：$rawText',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: _softColor,
                      height: 1.5,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

List<String> _metaParts(TimelineActivity activity) {
  final parts = <String>[activity.category];
  if (activity.behaviorKind == 'did_not') {
    if (activity.valence == 'positive') {
      parts.add('自律');
    } else if (activity.valence == 'negative') {
      parts.add('未完成');
    }
  }
  if (activity.outcomes.isNotEmpty) {
    parts.addAll(activity.outcomes.take(2));
    if (activity.outcomes.length > 2) {
      parts.add('+${activity.outcomes.length - 2}');
    }
  }
  if (activity.timePrecision == 'period' || activity.timePrecision == 'day') {
    final recordedAt = activity.inputAt.toLocal();
    parts.add('记录于 ${_hhmm(recordedAt)}');
  }
  return parts;
}

String _hhmm(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

Set<String> _lastActivityIds(List<TimelineActivity> activities) {
  final lastByEntry = <String, TimelineActivity>{};
  for (final activity in activities) {
    final current = lastByEntry[activity.entryId];
    if (current == null || _compareActivities(activity, current) > 0) {
      lastByEntry[activity.entryId] = activity;
    }
  }
  return lastByEntry.values.map((activity) => activity.id).toSet();
}

int _compareActivities(TimelineActivity left, TimelineActivity right) {
  final byOccurredAt = left.occurredAt.compareTo(right.occurredAt);
  if (byOccurredAt != 0) return byOccurredAt;
  final byInputAt = left.inputAt.compareTo(right.inputAt);
  if (byInputAt != 0) return byInputAt;
  return left.id.compareTo(right.id);
}

class _RetainTag extends StatelessWidget {
  const _RetainTag();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: const Color(0xFFFDF7EE),
        border: Border.all(color: const Color(0xFFEBC79A)),
        borderRadius: BorderRadius.circular(6),
      ),
      child: const Text(
        '忍住',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: Color(0xFF9A6A2F),
        ),
      ),
    );
  }
}

/// A pending (failed or parsed-with-no-activity) entry row.
class PendingRow extends StatefulWidget {
  const PendingRow({super.key, required this.entry, required this.onReparse});

  final PendingEntry entry;
  final Future<void> Function(PendingEntry entry) onReparse;

  @override
  State<PendingRow> createState() => _PendingRowState();
}

class _PendingRowState extends State<PendingRow> {
  bool _reparsing = false;

  Future<void> _reparse() async {
    if (_reparsing) return;
    setState(() => _reparsing = true);
    try {
      await widget.onReparse(widget.entry);
    } catch (_) {
      // The page reports the failure; keep the row tappable for a retry.
    } finally {
      if (mounted) setState(() => _reparsing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final failed = widget.entry.status == 'failed';
    final label = failed ? '未解析' : '没识别出行为';
    final rawText = widget.entry.rawText.trim();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 7, left: 4),
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: failed ? const Color(0xFFC9483B) : _softColor,
                  width: 1.5,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: failed
                              ? const Color(0xFFC9483B)
                              : const Color(0xFF5C6963),
                        ),
                      ),
                    ),
                    TextButton(
                      key: Key('reparse-${widget.entry.id}'),
                      onPressed: _reparsing ? null : _reparse,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 32),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(_reparsing ? '解析中…' : '重新解析'),
                    ),
                  ],
                ),
                if (rawText.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '原话：$rawText',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: _softColor,
                        height: 1.5,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
