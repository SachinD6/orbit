import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../db/database.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../transfers/transfer_queue.dart';
import '../transfers/transfer_ui.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/orbit_feedback.dart';
import '../ui/orbit_icons.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';

class TransfersScreen extends ConsumerStatefulWidget {
  const TransfersScreen({super.key});

  @override
  ConsumerState<TransfersScreen> createState() => _TransfersScreenState();
}

class _TransfersScreenState extends ConsumerState<TransfersScreen> {
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  ScaffoldMessengerState get _messenger => _messengerKey.currentState!;

  TransferQueue get _queue => ref.read(transferQueueProvider);

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final jobs = ref.watch(transferJobsProvider);
    return ScaffoldMessenger(
      key: _messengerKey,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(child: _body(context, jobs)),
      ),
    );
  }

  Widget _header(
    BuildContext context,
    ThemeData theme,
    AppLocalizations l10n,
    List<TransferJobView> active,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.four,
        OrbitSpacing.three,
        OrbitSpacing.four,
        OrbitSpacing.two,
      ),
      child: Row(
        children: [
          Material(
            color: OrbitColors.surfaceRaised,
            shape: CircleBorder(
              side: BorderSide(color: OrbitColors.hairline),
            ),
            clipBehavior: Clip.antiAlias,
            child: IconButton(
              key: const ValueKey('transfers-back'),
              tooltip: l10n.actionBack,
              onPressed: () {
                HapticFeedback.selectionClick();
                ref.read(transfersOpenProvider.notifier).state = false;
              },
              icon: const OrbitIcon(OrbitGlyph.back),
            ),
          ),
          const SizedBox(width: OrbitSpacing.three),
          Expanded(
            child: Text(
              l10n.transfersTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.displaySmall,
            ),
          ),
          if (active.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: OrbitSpacing.three,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: OrbitColors.accentSoft,
                borderRadius: BorderRadius.circular(OrbitRadii.full),
              ),
              child: Text(
                l10n.transfersActiveCount(active.length),
                style: orbitTabularStyle(
                  theme.textTheme.labelMedium?.copyWith(
                    color: OrbitColors.accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _cardPadding(Widget child) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.four,
        0,
        OrbitSpacing.four,
        OrbitSpacing.three,
      ),
      child: child,
    );
  }

  Widget _body(BuildContext context, AsyncValue<List<JobRow>> jobsAsync) {
    final rows = jobsAsync.valueOrNull;
    final views =
        rows == null ? const <TransferJobView>[] : transferJobsFromRows(rows);
    final active = activeTransferJobs(views);
    final completed = completedTransferJobs(views);
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final loadThumbnail = ref.read(vaultServiceProvider).thumbnailEntryFor;
    final hasError = jobsAsync.hasError;
    final loading = rows == null;
    final empty = !hasError && !loading && active.isEmpty && completed.isEmpty;
    final itemCount = hasError || loading || empty
        ? 2
        : 1 + active.length + (completed.isNotEmpty ? 1 + completed.length : 0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final inset =
            constraints.maxWidth > 720 ? (constraints.maxWidth - 720) / 2 : 0.0;
        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(inset, 0, inset, 112),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    if (index == 0) {
                      return _header(context, theme, l10n, active);
                    }
                    if (hasError) {
                      return _message(context, l10n.transfersLoadFailed);
                    }
                    if (loading) return const OrbitLoadingBlock();
                    if (empty) {
                      return Padding(
                        padding: const EdgeInsets.only(
                          top: OrbitSpacing.eight,
                        ),
                        child: OrbitEmptyState(
                          glyph: OrbitGlyph.upload,
                          title: l10n.transfersEmptyTitle,
                          body: l10n.transfersEmptyBody,
                          primaryLabel: l10n.transfersBrowseLibrary,
                          onPrimary: _browseLibrary,
                        ),
                      );
                    }
                    final activeIndex = index - 1;
                    if (activeIndex < active.length) {
                      final view = active[activeIndex];
                      return _cardPadding(
                        _TransferJobCard(
                          key: ValueKey('transfer-job-${view.id}'),
                          view: view,
                          onPause: () => _act(() => _queue.pause(view.id)),
                          onResume: () => _act(() => _queue.resume(view.id)),
                          onCancel: () => _act(() => _queue.cancel(view.id)),
                          onRetry: () => _act(() => _queue.retry(view.id)),
                          onPrioritize: () =>
                              _act(() => _queue.prioritize(view.id)),
                        ),
                      );
                    }
                    final completedIndex = activeIndex - active.length;
                    if (completedIndex == 0) {
                      return SectionHeading(l10n.transfersCompletedSection);
                    }
                    final view = completed[completedIndex - 1];
                    return _cardPadding(
                      _TransferJobCard(
                        key: ValueKey('transfer-job-${view.id}'),
                        view: view,
                        loadThumbnail: loadThumbnail,
                      ),
                    );
                  },
                  childCount: itemCount,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _message(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.all(OrbitSpacing.six),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: Theme.of(context)
            .textTheme
            .bodyMedium
            ?.copyWith(color: OrbitColors.textSecondary),
      ),
    );
  }

  void _browseLibrary() {
    ref.read(transfersOpenProvider.notifier).state = false;
    ref.read(selectedTabProvider.notifier).state = 0;
  }

  Future<void> _act(Future<void> Function() action) async {
    try {
      await action();
    } on StateError catch (error) {
      if (!mounted) return;
      final message = error.message.toString();
      OrbitToast.showOn(
        _messenger,
        message.isEmpty ? context.l10n.transfersActionUnavailable : message,
      );
    }
  }
}

enum _PendingAction { pause, resume, cancel, retry, prioritize }

class _TransferJobCard extends StatefulWidget {
  const _TransferJobCard({
    super.key,
    required this.view,
    this.loadThumbnail,
    this.onPause,
    this.onResume,
    this.onCancel,
    this.onRetry,
    this.onPrioritize,
  });

  final TransferJobView view;
  final ThumbnailLoader? loadThumbnail;
  final Future<void> Function()? onPause;
  final Future<void> Function()? onResume;
  final Future<void> Function()? onCancel;
  final Future<void> Function()? onRetry;
  final Future<void> Function()? onPrioritize;

  @override
  State<_TransferJobCard> createState() => _TransferJobCardState();
}

class _TransferJobCardState extends State<_TransferJobCard> {
  DateTime? _sampleTime;
  int? _sampleBytes;
  double? _bytesPerSecond;
  _PendingAction? _pending;
  var _confirming = false;

  @override
  void initState() {
    super.initState();
    if (widget.view.state == JobState.active) _startSample();
  }

  @override
  void didUpdateWidget(covariant _TransferJobCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.view.state != JobState.active) {
      _resetSpeed();
      return;
    }
    if (oldWidget.view.state != JobState.active || _sampleTime == null) {
      _startSample();
      return;
    }
    final bytes = widget.view.job.bytesDone;
    final previous = _sampleBytes;
    if (previous != null && bytes > previous) {
      final now = DateTime.now();
      final elapsed = now.difference(_sampleTime!);
      if (elapsed > Duration.zero) {
        _bytesPerSecond = (bytes - previous) * 1000000 / elapsed.inMicroseconds;
        _sampleTime = now;
        _sampleBytes = bytes;
      }
    }
  }

  Future<void> _run(
    _PendingAction action,
    Future<void> Function() callback,
  ) async {
    if (_pending != null) return;
    HapticFeedback.selectionClick();
    setState(() => _pending = action);
    try {
      await callback();
    } finally {
      if (mounted) setState(() => _pending = null);
    }
  }

  Future<void> _confirmCancel(Future<void> Function() callback) async {
    if (_pending != null || _confirming) return;
    _confirming = true;
    final l10n = context.l10n;
    final view = widget.view;
    final confirmed = await OrbitConfirmDialog.show(
      context,
      key: ValueKey('transfer-cancel-dialog-${view.id}'),
      confirmKey: ValueKey('transfer-cancel-confirm-${view.id}'),
      cancelKey: ValueKey('transfer-cancel-dismiss-${view.id}'),
      title: l10n.cancelUploadConfirmTitle,
      body: l10n.cancelUploadConfirmBody(view.job.name),
      confirmLabel: l10n.actionCancel,
      cancelLabel: l10n.actionClose,
      destructive: true,
    );
    _confirming = false;
    if (!confirmed || !mounted) return;
    await _run(_PendingAction.cancel, callback);
  }

  String _label(_PendingAction action, String idle) {
    final l10n = context.l10n;
    return switch (_pending) {
      _PendingAction.pause when action == _PendingAction.pause =>
        l10n.transfersPausing,
      _PendingAction.resume when action == _PendingAction.resume =>
        l10n.transfersResuming,
      _PendingAction.cancel when action == _PendingAction.cancel =>
        l10n.transfersCancelling,
      _PendingAction.retry when action == _PendingAction.retry =>
        l10n.transfersRetrying,
      _PendingAction.prioritize when action == _PendingAction.prioritize =>
        l10n.transfersPrioritizing,
      _ => idle,
    };
  }

  void _startSample() {
    _sampleTime = DateTime.now();
    _sampleBytes = widget.view.job.bytesDone;
    _bytesPerSecond = null;
  }

  void _resetSpeed() {
    _sampleTime = null;
    _sampleBytes = null;
    _bytesPerSecond = null;
  }

  String _speedLabel(UploadJob job) {
    final l10n = context.l10n;
    final speed = _bytesPerSecond;
    if (speed == null || speed <= 0) return l10n.transfersEstimating;
    final remaining =
        job.bytesTotal > job.bytesDone ? job.bytesTotal - job.bytesDone : 0;
    final etaSeconds = (remaining / speed).ceil();
    return l10n.transfersSpeedLeft(
      formatTransferSpeed(speed),
      formatTransferEta(etaSeconds),
    );
  }

  Color _stateColor(JobState state) => switch (state) {
        JobState.active => OrbitColors.accent,
        JobState.queued => OrbitColors.textSecondary,
        JobState.paused => OrbitColors.warning,
        JobState.failed => OrbitColors.danger,
        JobState.complete => OrbitColors.success,
        JobState.cancelled => OrbitColors.textSecondary,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final view = widget.view;
    final job = view.job;
    final error = job.error;
    final controls = _controls();
    final progress = job.bytesTotal <= 0
        ? 0.0
        : (job.bytesDone / job.bytesTotal).clamp(0.0, 1.0);
    final color = job.staging ? OrbitColors.accent : _stateColor(view.state);
    return OrbitCard(
      child: Padding(
        padding: const EdgeInsets.all(OrbitSpacing.three + 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                FileTile(
                  key: ValueKey(
                    'transfer-file-${view.id}-${view.state.index}-${job.staging}',
                  ),
                  nodeId: job.nodeId,
                  name: job.name,
                  size: 44,
                  loadThumbnail: view.state == JobState.complete
                      ? widget.loadThumbnail
                      : null,
                ),
                const SizedBox(width: OrbitSpacing.three),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        job.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: OrbitSpacing.two,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: color.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(OrbitRadii.full),
                          border: Border.all(color: color.withOpacity(0.24)),
                        ),
                        child: Text(
                          _stateLabel(view.state, staging: job.staging),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: color,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!job.staging) ...[
                  const SizedBox(width: OrbitSpacing.two),
                  Text(
                    '${(progress * 100).round()}%',
                    style: orbitTabularStyle(
                      theme.textTheme.titleSmall?.copyWith(
                        color: color,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            if (view.state == JobState.failed &&
                error != null &&
                error.isNotEmpty) ...[
              const SizedBox(height: OrbitSpacing.two),
              Text(
                error,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: OrbitColors.danger),
              ),
            ],
            const SizedBox(height: OrbitSpacing.three),
            _TransferProgressBar(progress: progress, color: color),
            const SizedBox(height: OrbitSpacing.two),
            if (view.job.partCount > 1) ...[
              _PartMap(segments: partSegmentStates(view)),
              const SizedBox(height: OrbitSpacing.two),
            ],
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.transfersPartsProgress(
                      job.partsDone,
                      job.partCount,
                    ),
                    style: orbitTabularStyle(theme.textTheme.bodySmall),
                  ),
                ),
                Text(
                  l10n.transfersBytesProgress(
                    formatBytes(job.bytesDone),
                    formatBytes(job.bytesTotal),
                  ),
                  style: orbitTabularStyle(theme.textTheme.bodySmall),
                ),
              ],
            ),
            if (view.state == JobState.active && !job.staging) ...[
              const SizedBox(height: 2),
              Text(
                _speedLabel(job),
                key: ValueKey('transfer-speed-${view.id}'),
                style: orbitTabularStyle(
                  theme.textTheme.bodySmall?.copyWith(
                    color: OrbitColors.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            if (controls.isNotEmpty) ...[
              const SizedBox(height: OrbitSpacing.three),
              Wrap(
                spacing: OrbitSpacing.two,
                runSpacing: OrbitSpacing.two,
                children: controls,
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _stateLabel(JobState state, {bool staging = false}) {
    final l10n = context.l10n;
    if (staging) return l10n.transfersPreparing;
    return switch (state) {
      JobState.active => l10n.transfersStateUploading,
      JobState.queued => l10n.transfersStateWaiting,
      JobState.paused => l10n.transfersStatePaused,
      JobState.failed => l10n.transfersStateFailed,
      JobState.complete => l10n.transfersStateComplete,
      JobState.cancelled => l10n.transfersStateCancelled,
    };
  }

  List<Widget> _controls() {
    final l10n = context.l10n;
    final view = widget.view;
    final id = view.id;
    final name = view.job.name;
    final busy = _pending != null;
    final pending = _pending;
    if (view.job.staging) {
      return [
        _actionButton(
          key: ValueKey('transfer-cancel-$id'),
          glyph: OrbitGlyph.close,
          label: _label(_PendingAction.cancel, l10n.actionCancel),
          semanticLabel: l10n.transferCancelSemantics(name),
          onPressed:
              busy ? null : _callback(_PendingAction.cancel, widget.onCancel),
          secondary: true,
          pending: pending == _PendingAction.cancel,
        ),
      ];
    }
    switch (view.state) {
      case JobState.active:
        return [
          _actionButton(
            key: ValueKey('transfer-pause-$id'),
            glyph: OrbitGlyph.pause,
            label: _label(_PendingAction.pause, l10n.transferPause),
            semanticLabel: l10n.transferPauseSemantics(name),
            onPressed:
                busy ? null : _callback(_PendingAction.pause, widget.onPause),
            pending: pending == _PendingAction.pause,
          ),
          _actionButton(
            key: ValueKey('transfer-cancel-$id'),
            glyph: OrbitGlyph.close,
            label: _label(_PendingAction.cancel, l10n.actionCancel),
            semanticLabel: l10n.transferCancelSemantics(name),
            onPressed:
                busy ? null : _callback(_PendingAction.cancel, widget.onCancel),
            secondary: true,
            pending: pending == _PendingAction.cancel,
          ),
        ];
      case JobState.queued:
        return [
          _actionButton(
            key: ValueKey('transfer-prioritize-$id'),
            glyph: OrbitGlyph.priority,
            label: _label(
              _PendingAction.prioritize,
              l10n.transferPrioritize,
            ),
            semanticLabel: l10n.transferPrioritizeSemantics(name),
            onPressed: busy
                ? null
                : _callback(_PendingAction.prioritize, widget.onPrioritize),
            pending: pending == _PendingAction.prioritize,
          ),
          _actionButton(
            key: ValueKey('transfer-cancel-$id'),
            glyph: OrbitGlyph.close,
            label: _label(_PendingAction.cancel, l10n.actionCancel),
            semanticLabel: l10n.transferCancelSemantics(name),
            onPressed:
                busy ? null : _callback(_PendingAction.cancel, widget.onCancel),
            secondary: true,
            pending: pending == _PendingAction.cancel,
          ),
        ];
      case JobState.paused:
        return [
          _actionButton(
            key: ValueKey('transfer-resume-$id'),
            glyph: OrbitGlyph.play,
            label: _label(_PendingAction.resume, l10n.transferResume),
            semanticLabel: l10n.transferResumeSemantics(name),
            onPressed:
                busy ? null : _callback(_PendingAction.resume, widget.onResume),
            pending: pending == _PendingAction.resume,
          ),
          _actionButton(
            key: ValueKey('transfer-cancel-$id'),
            glyph: OrbitGlyph.close,
            label: _label(_PendingAction.cancel, l10n.actionCancel),
            semanticLabel: l10n.transferCancelSemantics(name),
            onPressed:
                busy ? null : _callback(_PendingAction.cancel, widget.onCancel),
            secondary: true,
            pending: pending == _PendingAction.cancel,
          ),
        ];
      case JobState.failed:
        return [
          _actionButton(
            key: ValueKey('transfer-retry-$id'),
            glyph: OrbitGlyph.rotate,
            label: _label(_PendingAction.retry, l10n.actionRetry),
            semanticLabel: l10n.transferRetrySemantics(name),
            onPressed:
                busy ? null : _callback(_PendingAction.retry, widget.onRetry),
            pending: pending == _PendingAction.retry,
          ),
          _actionButton(
            key: ValueKey('transfer-cancel-$id'),
            glyph: OrbitGlyph.close,
            label: _label(_PendingAction.cancel, l10n.actionCancel),
            semanticLabel: l10n.transferCancelSemantics(name),
            onPressed:
                busy ? null : _callback(_PendingAction.cancel, widget.onCancel),
            secondary: true,
            pending: pending == _PendingAction.cancel,
          ),
        ];
      case JobState.complete:
      case JobState.cancelled:
        return const [];
    }
  }

  VoidCallback? _callback(
    _PendingAction action,
    Future<void> Function()? callback,
  ) {
    if (callback == null) return null;
    if (action == _PendingAction.cancel) {
      return () => _confirmCancel(callback);
    }
    return () => _run(action, callback);
  }

  Widget _actionButton({
    required Key key,
    required OrbitGlyph glyph,
    required String label,
    required String semanticLabel,
    required VoidCallback? onPressed,
    bool secondary = false,
    bool pending = false,
  }) {
    final Widget iconWidget = pending
        ? SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: secondary ? OrbitColors.textSecondary : OrbitColors.accent,
            ),
          )
        : OrbitIcon(glyph, size: 18);
    final Widget button = secondary
        ? TextButton.icon(
            key: key,
            onPressed: onPressed,
            style: TextButton.styleFrom(
              foregroundColor: OrbitColors.textSecondary,
            ),
            icon: iconWidget,
            label: Text(label),
          )
        : OutlinedButton.icon(
            key: key,
            onPressed: onPressed,
            style: OutlinedButton.styleFrom(
              backgroundColor: OrbitColors.accentSoft,
              foregroundColor: OrbitColors.accent,
              disabledBackgroundColor: OrbitColors.surface,
              disabledForegroundColor: OrbitColors.textSecondary,
              side: BorderSide(color: OrbitColors.accent.withOpacity(0.32)),
            ),
            icon: iconWidget,
            label: Text(label),
          );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Semantics(
        container: true,
        button: true,
        label: semanticLabel,
        child: button,
      ),
    );
  }
}

class _TransferProgressBar extends StatelessWidget {
  const _TransferProgressBar({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final value = progress.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(OrbitRadii.full),
      child: SizedBox(
        height: 6,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: OrbitColors.surface),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: value,
              child: ColoredBox(color: color),
            ),
          ],
        ),
      ),
    );
  }
}

class _PartMap extends StatelessWidget {
  const _PartMap({required this.segments});

  final List<PartSegmentState> segments;

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    if (segments.isEmpty) return const SizedBox.shrink();
    if (segments.length > 80) return const SizedBox.shrink();
    final current = OrbitColors.accent.withOpacity(0.4);
    return ExcludeSemantics(
      child: SizedBox(
        height: 5,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < segments.length; i++) ...[
              if (i > 0) const SizedBox(width: 2),
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: switch (segments[i]) {
                      PartSegmentState.done => OrbitColors.success,
                      PartSegmentState.current => current,
                      PartSegmentState.pending => OrbitColors.hairline,
                    },
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
