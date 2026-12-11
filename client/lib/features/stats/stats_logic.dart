import 'package:flutter/material.dart';

import '../../data/day_period_models.dart';

const Color _down = Color(0xFFC9483B);
const Color _flat = Color(0xFF96A29C);

/// Count comparison rendered after a number: `↑3` / `↓2` / `→`.
String countDelta(int current, int previous) {
  final difference = current - previous;
  if (difference > 0) return '↑$difference';
  if (difference < 0) return '↓${-difference}';
  return '→';
}

/// Mood comparison with one decimal: `↑0.2` / `↓0.1` / `→` / `—`.
String moodDelta(double? current, double? previous) {
  if (current == null || previous == null) return '—';
  final difference = current - previous;
  if (difference.abs() < 0.05) return '→';
  final amount = difference.abs().toStringAsFixed(1);
  return difference > 0 ? '↑$amount' : '↓$amount';
}

Color countDeltaColor(BuildContext context, int current, int previous) {
  final difference = current - previous;
  if (difference > 0) return Theme.of(context).colorScheme.primary;
  if (difference < 0) return _down;
  return _flat;
}

Color moodDeltaColor(BuildContext context, double? current, double? previous) {
  if (current == null || previous == null) return _flat;
  final difference = current - previous;
  if (difference.abs() < 0.05) return _flat;
  return difference > 0 ? Theme.of(context).colorScheme.primary : _down;
}

/// Behavior rows sorted by total count, then duration, then name.
List<BehaviorStat> sortBehaviors(List<BehaviorStat> behaviors) {
  final sorted = [...behaviors];
  sorted.sort((left, right) {
    final byTotal = right.totalCount.compareTo(left.totalCount);
    if (byTotal != 0) return byTotal;
    final byDuration = right.durationMinutes.compareTo(left.durationMinutes);
    if (byDuration != 0) return byDuration;
    return left.behaviorKey.compareTo(right.behaviorKey);
  });
  return sorted;
}

/// Picks the behavior for the "most worth attention" hero card.
///
/// Candidates need `didCount >= 2` (spec §6.4 / Appendix B). The largest
/// absolute change wins, ties prefer positive change and then count. When the
/// best change is zero, the candidate with the most `did` (then longest
/// duration) takes over. Returns `null` when there is no candidate, so a
/// period with only single occurrences shows the quiet prompt.
BehaviorStat? pickHeroBehavior(List<BehaviorStat> behaviors) {
  int score(BehaviorStat behavior) =>
      (behavior.didCount - behavior.previousDidCount).abs();

  final candidates =
      behaviors.where((behavior) => behavior.didCount >= 2).toList();
  if (candidates.isEmpty) return null;
  candidates.sort((left, right) {
    final byScore = score(right).compareTo(score(left));
    if (byScore != 0) return byScore;
    final leftPositive = left.didCount - left.previousDidCount > 0;
    final rightPositive = right.didCount - right.previousDidCount > 0;
    if (leftPositive != rightPositive) return leftPositive ? -1 : 1;
    final byCount = right.didCount.compareTo(left.didCount);
    if (byCount != 0) return byCount;
    return left.behaviorKey.compareTo(right.behaviorKey);
  });
  if (score(candidates.first) > 0) return candidates.first;

  // Zero change across every candidate: stay inside the candidate set.
  candidates.sort((left, right) {
    final byCount = right.didCount.compareTo(left.didCount);
    if (byCount != 0) return byCount;
    final byDuration = right.durationMinutes.compareTo(left.durationMinutes);
    if (byDuration != 0) return byDuration;
    return left.behaviorKey.compareTo(right.behaviorKey);
  });
  return candidates.first;
}
