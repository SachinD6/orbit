import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/orbit_feedback.dart';
import '../ui/orbit_icons.dart';
import '../ui/tokens.dart';
import '../vault/vault_service.dart';
import 'rewind_view.dart';

class RewindScreen extends ConsumerStatefulWidget {
  const RewindScreen({
    super.key,
    required this.folderId,
    required this.folderName,
  });

  final String? folderId;
  final String folderName;

  @override
  ConsumerState<RewindScreen> createState() => _RewindScreenState();
}

class _RewindScreenState extends ConsumerState<RewindScreen> {
  var _ops = const <OrbitOp>[];
  var _current = const <String, OrbitNode>{};
  var _loaded = false;
  var _failed = false;
  var _position = 1.0;
  var _startMillis = 0;
  var _endMillis = 0;
  final Set<String> _pending = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final service = ref.read(vaultServiceProvider);
      final ops = await service.operations();
      final nodes = await ref.read(databaseProvider).allNodes();
      if (!mounted) return;
      final start = ops.isEmpty
          ? 0
          : ops.map((op) => op.clock.physicalMillis).reduce(min);
      final latest = ops.isEmpty
          ? start
          : ops.map((op) => op.clock.physicalMillis).reduce(max);
      setState(() {
        _ops = ops;
        _current = {for (final node in nodes) node.id: node};
        _startMillis = start;
        _endMillis = max(DateTime.now().millisecondsSinceEpoch, latest);
        _position = 1;
        _loaded = true;
        _failed = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _loaded = true;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      backgroundColor: OrbitColors.background,
      appBar: AppBar(
        leading: IconButton(
          tooltip: l10n.actionBack,
          icon: const OrbitIcon(OrbitGlyph.back),
          onPressed: () {
            HapticFeedback.selectionClick();
            Navigator.of(context).maybePop();
          },
        ),
        title: Text(l10n.rewindTitle),
      ),
      body: SafeArea(child: _body(context)),
    );
  }

  Widget _body(BuildContext context) {
    final l10n = context.l10n;
    if (_failed) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(OrbitSpacing.six),
          child: Text(
            l10n.rewindLoadFailed,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: OrbitColors.textSecondary,
                ),
          ),
        ),
      );
    }
    if (!_loaded) return const Center(child: OrbitLoadingBlock());
    if (_ops.isEmpty) {
      return OrbitEmptyState(
        glyph: OrbitGlyph.history,
        title: l10n.rewindEmptyTitle,
        body: l10n.rewindEmptyBody,
      );
    }
    final now = _clockAt(_endMillis);
    final loadThumbnail = ref.read(vaultServiceProvider).thumbnailEntryFor;
    final view = rewindView(
      ops: _ops,
      folderId: widget.folderId,
      bound: _clockAt(_millisAt(_position)),
      current: _current,
      now: now,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(context, view),
        Expanded(
          child: view.entries.isEmpty
              ? Center(
                  child: Text(l10n.rewindNothingAtTime),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(
                    OrbitSpacing.four,
                    OrbitSpacing.two,
                    OrbitSpacing.four,
                    OrbitSpacing.two,
                  ),
                  itemCount: view.entries.length,
                  itemBuilder: (context, index) => Padding(
                    padding: const EdgeInsets.only(bottom: OrbitSpacing.two),
                    child: _row(context, view.entries[index], loadThumbnail),
                  ),
                ),
        ),
        _timeline(context),
      ],
    );
  }

  Widget _header(BuildContext context, RewindView view) {
    final name = view.folderName.isEmpty ? widget.folderName : view.folderName;
    final folderId = widget.folderId;
    final pending = folderId != null && _pending.contains(folderId);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.four,
        OrbitSpacing.three,
        OrbitSpacing.four,
        OrbitSpacing.one,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              name,
              style: Theme.of(context).textTheme.titleMedium,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (view.folderRestoreName != null && folderId != null)
            TextButton(
              onPressed: pending
                  ? null
                  : () => _rename(folderId, view.folderRestoreName!),
              child: pending
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(context.l10n.rewindRestoreName),
            ),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    RewindEntry entry,
    ThumbnailLoader loadThumbnail,
  ) {
    final folder = entry.node.kind == NodeKind.folder;
    final theme = Theme.of(context);
    final actions = _actions(context, entry);
    final row = Material(
      color: OrbitColors.surfaceRaised,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OrbitRadii.large),
        side: BorderSide(color: OrbitColors.hairline.withOpacity(0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          OrbitSpacing.three,
          OrbitSpacing.three - 2,
          OrbitSpacing.three,
          OrbitSpacing.one,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (folder)
                  TypeTile(name: entry.node.name, folder: true, size: 44)
                else
                  FileTile(
                    nodeId: entry.node.id,
                    name: entry.node.name,
                    size: 44,
                    loadThumbnail: loadThumbnail,
                  ),
                const SizedBox(width: OrbitSpacing.three),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.node.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        folder
                            ? context.l10n.commonFolder
                            : context.l10n.commonFile,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (actions != null) ...[
              const SizedBox(height: OrbitSpacing.one),
              Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: OrbitSpacing.one,
                children: actions,
              ),
            ],
          ],
        ),
      ),
    );
    return entry.goneNow ? Opacity(opacity: 0.68, child: row) : row;
  }

  List<Widget>? _actions(BuildContext context, RewindEntry entry) {
    final l10n = context.l10n;
    final pending = _pending.contains(entry.node.id);
    if (entry.goneNow) {
      return [
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: OrbitSpacing.three - 2,
            vertical: 4,
          ),
          decoration: BoxDecoration(
            color: OrbitColors.textSecondary.withOpacity(0.12),
            borderRadius: BorderRadius.circular(OrbitRadii.full),
          ),
          child: Text(
            l10n.rewindDeleted,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ),
        TextButton.icon(
          onPressed: pending ? null : () => _restore(entry.node),
          icon: pending
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const OrbitIcon(OrbitGlyph.restore, size: 18),
          label: Text(l10n.actionRestore),
        ),
      ];
    }
    final name = entry.restoreName;
    if (name == null) return null;
    return [
      TextButton.icon(
        onPressed: pending ? null : () => _rename(entry.node.id, name),
        icon: pending
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const OrbitIcon(OrbitGlyph.history, size: 18),
        label: Text(l10n.rewindRestoreName),
      ),
    ];
  }

  Widget _timeline(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.four,
        OrbitSpacing.two,
        OrbitSpacing.four,
        OrbitSpacing.four,
      ),
      child: OrbitCard(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            OrbitSpacing.four,
            OrbitSpacing.four,
            OrbitSpacing.four,
            OrbitSpacing.two,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconBadge(
                    glyph: OrbitGlyph.history,
                    color: OrbitColors.accent,
                    filled: true,
                    size: 34,
                  ),
                  const SizedBox(width: OrbitSpacing.three),
                  Flexible(
                    child: Text(
                      _formatTime(_millisAt(_position)),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              Slider(
                value: _position,
                onChanged: (value) => setState(() => _position = value),
                semanticFormatterCallback: (value) =>
                    _formatTime(_millisAt(value)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  int _millisAt(double position) {
    if (_endMillis <= _startMillis) return _endMillis;
    final span = _endMillis - _startMillis;
    return _startMillis + (span * position).round();
  }

  HybridClock _clockAt(int millis) => HybridClock(
        physicalMillis: millis,
        counter: 1 << 30,
        deviceId: '~',
      );

  Future<void> _restore(OrbitNode node) async {
    if (_pending.contains(node.id)) return;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    setState(() => _pending.add(node.id));
    try {
      await ref.read(vaultServiceProvider).restoreNode(node.id);
      OrbitToast.showOn(messenger, l10n.libraryRestored(node.name));
    } on VaultServiceException catch (error) {
      OrbitToast.showOn(messenger, error.message);
    } on Object {
      OrbitToast.showOn(messenger, l10n.libraryRestoreFailed);
    }
    if (!mounted) return;
    await _load();
    if (mounted) setState(() => _pending.remove(node.id));
  }

  Future<void> _rename(String nodeId, String name) async {
    if (_pending.contains(nodeId)) return;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    setState(() => _pending.add(nodeId));
    try {
      await ref.read(vaultServiceProvider).rename(nodeId, name);
      OrbitToast.showOn(messenger, l10n.rewindRenamedTo(name));
    } on VaultServiceException catch (error) {
      OrbitToast.showOn(messenger, error.message);
    } on Object {
      OrbitToast.showOn(messenger, l10n.rewindRenameFailed);
    }
    if (!mounted) return;
    await _load();
    if (mounted) setState(() => _pending.remove(nodeId));
  }

  String _formatTime(int millis) => formatFullDate(millis, l10n: context.l10n);
}
