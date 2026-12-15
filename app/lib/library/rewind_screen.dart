import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../main.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import '../vault/vault_service.dart';
import 'rewind_view.dart';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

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
    Theme.of(context);
    return Scaffold(
      backgroundColor: OrbitColors.background,
      appBar: AppBar(title: const Text('Rewind')),
      body: SafeArea(child: _body(context)),
    );
  }

  Widget _body(BuildContext context) {
    if (_failed) {
      return const Center(child: Text('Could not load history.'));
    }
    if (!_loaded) return const SizedBox.shrink();
    if (_ops.isEmpty) {
      return const OrbitEmptyState(
        icon: Icons.history,
        title: 'No history yet.',
        body: 'Changes to this folder will appear here once you make them.',
      );
    }
    final now = _clockAt(_endMillis);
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
              ? const Center(
                  child: Text('Nothing in this folder at this time.'),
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
                    child: _row(context, view.entries[index]),
                  ),
                ),
        ),
        _timeline(context),
      ],
    );
  }

  Widget _header(BuildContext context, RewindView view) {
    final name = view.folderName.isEmpty ? widget.folderName : view.folderName;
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
          if (view.folderRestoreName != null)
            TextButton(
              onPressed: () => _rename(
                widget.folderId!,
                view.folderRestoreName!,
              ),
              child: const Text('Restore name'),
            ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, RewindEntry entry) {
    final folder = entry.node.kind == NodeKind.folder;
    final theme = Theme.of(context);
    final actions = _actions(context, entry);
    final row = Material(
      color: OrbitColors.surfaceRaised,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: OrbitColors.hairline),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          OrbitSpacing.three,
          OrbitSpacing.three,
          OrbitSpacing.three,
          OrbitSpacing.one,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                TypeTile(name: entry.node.name, folder: folder, size: 46),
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
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        folder ? 'Folder' : 'File',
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
            'Deleted',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ),
        TextButton.icon(
          onPressed: () => _restore(entry.node),
          icon: const Icon(Icons.restore_rounded, size: 18),
          label: const Text('Restore'),
        ),
      ];
    }
    final name = entry.restoreName;
    if (name == null) return null;
    return [
      TextButton.icon(
        onPressed: () => _rename(entry.node.id, name),
        icon: const Icon(Icons.history_rounded, size: 18),
        label: const Text('Restore name'),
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
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          OrbitSpacing.four,
          OrbitSpacing.four,
          OrbitSpacing.four,
          OrbitSpacing.two,
        ),
        decoration: BoxDecoration(
          gradient: OrbitColors.heroGradient,
          borderRadius: BorderRadius.circular(OrbitRadii.large),
          border: Border.all(color: OrbitColors.heroBorder),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconBadge(
                  icon: Icons.history_rounded,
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
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(vaultServiceProvider).restoreNode(node.id);
      messenger.showSnackBar(
        SnackBar(content: Text('Restored ${node.name}.')),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not restore that item.')),
      );
    }
    await _load();
  }

  Future<void> _rename(String nodeId, String name) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(vaultServiceProvider).rename(nodeId, name);
      messenger.showSnackBar(
        SnackBar(content: Text('Renamed to $name.')),
      );
    } on VaultServiceException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not rename that item.')),
      );
    }
    await _load();
  }

  String _formatTime(int millis) {
    final time = DateTime.fromMillisecondsSinceEpoch(millis);
    final minute = time.minute.toString().padLeft(2, '0');
    return '${time.day} ${_months[time.month - 1]} ${time.year}, '
        '${time.hour}:$minute';
  }
}
