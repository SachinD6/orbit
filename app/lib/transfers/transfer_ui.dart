import 'dart:convert';
import 'dart:math' as math;

import '../core_models/models.dart';
import '../db/database.dart';
import '../ui/format.dart';
import 'transfer_queue.dart';

/// A decoded upload job paired with its persisted row and state.
class TransferJobView {
  const TransferJobView({
    required this.row,
    required this.job,
    required this.state,
  });

  final JobRow row;
  final UploadJob job;
  final JobState state;

  String get id => row.id;

  double get progress {
    final total = job.bytesTotal;
    if (total <= 0) return 0;
    return (job.bytesDone / total).clamp(0.0, 1.0).toDouble();
  }
}

TransferJobView? transferJobFromRow(JobRow row) {
  if (row.kind != uploadJobKind) return null;
  if (row.state < 0 || row.state >= JobState.values.length) return null;
  final state = JobState.values[row.state];
  if (state == JobState.cancelled) return null;
  final UploadJob job;
  try {
    final decoded = jsonDecode(row.payload);
    if (decoded is! Map<String, dynamic>) return null;
    job = UploadJob.fromJson(decoded);
  } on Object {
    return null;
  }
  return TransferJobView(row: row, job: job, state: state);
}

List<TransferJobView> transferJobsFromRows(Iterable<JobRow> rows) {
  final views = <TransferJobView>[];
  for (final row in rows) {
    final view = transferJobFromRow(row);
    if (view != null) views.add(view);
  }
  return views;
}

bool isActiveTransferState(JobState state) =>
    state == JobState.active ||
    state == JobState.queued ||
    state == JobState.paused ||
    state == JobState.failed;

int _activeRank(JobState state) => switch (state) {
      JobState.active => 0,
      JobState.queued => 1,
      JobState.paused => 2,
      JobState.failed => 3,
      _ => 4,
    };

/// Active work first, with queued jobs in the order the queue will run them:
/// priority descending, then creation order.
List<TransferJobView> activeTransferJobs(Iterable<TransferJobView> jobs) {
  final active = [
    for (final job in jobs)
      if (isActiveTransferState(job.state)) job,
  ];
  active.sort((a, b) {
    final byRank = _activeRank(a.state).compareTo(_activeRank(b.state));
    if (byRank != 0) return byRank;
    if (a.state == JobState.queued && b.state == JobState.queued) {
      final byPriority = b.job.priority.compareTo(a.job.priority);
      if (byPriority != 0) return byPriority;
    }
    final byCreated = a.row.createdAt.compareTo(b.row.createdAt);
    if (byCreated != 0) return byCreated;
    return a.row.id.compareTo(b.row.id);
  });
  return active;
}

List<TransferJobView> completedTransferJobs(Iterable<TransferJobView> jobs) {
  final completed = [
    for (final job in jobs)
      if (job.state == JobState.complete) job,
  ];
  completed.sort((a, b) {
    final byUpdated = b.row.updatedAt.compareTo(a.row.updatedAt);
    if (byUpdated != 0) return byUpdated;
    return b.row.id.compareTo(a.row.id);
  });
  return completed;
}

enum PartSegmentState { done, current, pending }

/// At most 40 segments, merging parts evenly when a job has more parts.
List<PartSegmentState> partSegmentStates(TransferJobView view) {
  final partCount = view.job.partCount;
  if (partCount <= 0) return const [];
  final segments = math.min(partCount, 40);
  final partsDone = view.job.partsDone.clamp(0, partCount).toInt();
  final active = view.state == JobState.active;
  return [
    for (var index = 0; index < segments; index++)
      _segmentState(
        start: index * partCount ~/ segments,
        end: (index + 1) * partCount ~/ segments,
        partsDone: partsDone,
        partCount: partCount,
        active: active,
      ),
  ];
}

PartSegmentState _segmentState({
  required int start,
  required int end,
  required int partsDone,
  required int partCount,
  required bool active,
}) {
  if (end <= partsDone) return PartSegmentState.done;
  if (start < partsDone ||
      (active && partsDone < partCount && start == partsDone)) {
    return PartSegmentState.current;
  }
  return PartSegmentState.pending;
}

class TransferPillInfo {
  const TransferPillInfo({
    required this.count,
    required this.progress,
    required this.percent,
  });

  final int count;
  final double progress;
  final int percent;

  String get label =>
      'Uploading $count ${count == 1 ? 'file' : 'files'} · $percent%';
}

/// Progress across active and queued jobs, or null when none are running.
TransferPillInfo? transferPillInfo(Iterable<JobRow> rows) {
  var count = 0;
  var bytesDone = 0;
  var bytesTotal = 0;
  for (final row in rows) {
    final view = transferJobFromRow(row);
    if (view == null) continue;
    if (view.state != JobState.active && view.state != JobState.queued) {
      continue;
    }
    count++;
    final total = view.job.bytesTotal;
    bytesTotal += total;
    bytesDone += view.job.bytesDone.clamp(0, total).toInt();
  }
  if (count == 0) return null;
  final progress = bytesTotal > 0
      ? (bytesDone / bytesTotal).clamp(0.0, 1.0).toDouble()
      : 0.0;
  final percent = (progress * 100).round().clamp(0, 100).toInt();
  return TransferPillInfo(count: count, progress: progress, percent: percent);
}

String formatTransferSpeed(double bytesPerSecond) {
  if (bytesPerSecond <= 0) return '0 B/s';
  return '${formatBytes(bytesPerSecond.round())}/s';
}

String formatTransferEta(int seconds) {
  if (seconds < 60) return '${seconds}s';
  final minutes = seconds ~/ 60;
  final remSeconds = seconds % 60;
  if (minutes < 60) return '${minutes}m ${remSeconds}s';
  final hours = minutes ~/ 60;
  final remMinutes = minutes % 60;
  return '${hours}h ${remMinutes}m';
}
