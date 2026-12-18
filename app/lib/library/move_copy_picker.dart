import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../db/database.dart';
import '../l10n/l10n.dart';
import '../main.dart';
import '../ui/tokens.dart';
import '../vault/vault_service.dart';

class MoveCopyOutcome {
  const MoveCopyOutcome({required this.success, required this.message});

  final bool success;
  final String message;
}

class PickerCrumb {
  const PickerCrumb({required this.id, required this.name});

  final String id;
  final String name;
}

/// Folder destination picker used for batch move and copy. Only live,
/// non-hidden folders are listed; when moving, selected folders and their
/// subtrees are excluded so a folder cannot land inside itself.
class MoveCopyPicker extends ConsumerStatefulWidget {
  const MoveCopyPicker({
    super.key,
    required this.nodeIds,
    required this.moving,
  });

  final List<String> nodeIds;
  final bool moving;

  @override
  ConsumerState<MoveCopyPicker> createState() => _MoveCopyPickerState();
}

class _MoveCopyPickerState extends ConsumerState<MoveCopyPicker> {
  List<PickerCrumb> _path = const [];
  Set<String> _blocked = const {};
  Set<String> _hidden = const {};
  StreamSubscription<Set<String>>? _hiddenSub;
  var _blockedReady = false;
  var _busy = false;

  String? get _destinationId => _path.isEmpty ? null : _path.last.id;

  @override
  void initState() {
    super.initState();
    final db = ref.read(databaseProvider);
    _hiddenSub = db.watchHiddenIds().listen((ids) {
      if (mounted) setState(() => _hidden = ids);
    });
    _loadBlocked();
  }

  @override
  void dispose() {
    _hiddenSub?.cancel();
    super.dispose();
  }

  Future<void> _loadBlocked() async {
    if (!widget.moving) {
      if (mounted) setState(() => _blockedReady = true);
      return;
    }
    final db = ref.read(databaseProvider);
    final blocked = <String>{};
    for (final id in widget.nodeIds) {
      final row = await db.nodeById(id);
      if (row == null || row.kind != NodeKind.folder.index) continue;
      if (!blocked.add(row.id)) continue;
      final queue = <String>[row.id];
      while (queue.isNotEmpty) {
        final current = queue.removeLast();
        final children = await db.childrenOf(current);
        for (final child in children) {
          if (child.kind != NodeKind.folder.index) continue;
          if (blocked.add(child.id)) queue.add(child.id);
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _blocked = blocked;
      _blockedReady = true;
    });
  }

  Future<void> _newFolder() async {
    final l10n = context.l10n;
    var name = '';
    final entered = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.libraryNewFolder),
        content: TextField(
          key: const ValueKey('new-folder-field'),
          autofocus: true,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: l10n.libraryFolderNameLabel,
          ),
          onChanged: (value) => name = value,
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            key: const ValueKey('new-folder-create'),
            onPressed: () => Navigator.of(dialogContext).pop(name),
            child: Text(l10n.actionCreate),
          ),
        ],
      ),
    );
    if (entered == null || entered.trim().isEmpty || !mounted) return;
    try {
      await ref
          .read(vaultServiceProvider)
          .createFolder(_destinationId, entered.trim());
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.libraryFolderCreateFailed)),
      );
    }
  }

  Future<void> _confirm() async {
    if (_busy) return;
    final l10n = context.l10n;
    setState(() => _busy = true);
    final service = ref.read(vaultServiceProvider);
    final destination = _destinationId;
    final destinationName = _path.isEmpty ? l10n.tabLibrary : _path.last.name;
    try {
      if (widget.moving) {
        await service.moveMany(widget.nodeIds, destination);
      } else {
        await service.copyMany(widget.nodeIds, destination);
      }
      if (!mounted) return;
      final count = widget.nodeIds.length;
      final message = widget.moving
          ? (count == 1
              ? l10n.pickerMovedOne(destinationName)
              : l10n.pickerMovedMany(count, destinationName))
          : (count == 1
              ? l10n.pickerCopiedOne(destinationName)
              : l10n.pickerCopiedMany(count, destinationName));
      Navigator.of(context).pop(
        MoveCopyOutcome(success: true, message: message),
      );
    } on VaultServiceException catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      Navigator.of(context).pop(
        MoveCopyOutcome(success: false, message: error.message),
      );
    } on Object {
      if (!mounted) return;
      setState(() => _busy = false);
      Navigator.of(context).pop(
        MoveCopyOutcome(
          success: false,
          message:
              widget.moving ? l10n.pickerMoveFailed : l10n.pickerCopyFailed,
        ),
      );
    }
  }

  void _openFolder(NodeRow folder) {
    setState(() {
      _path = [
        ..._path,
        PickerCrumb(id: folder.id, name: folder.name),
      ];
    });
  }

  void _jumpTo(int index) {
    if (index >= _path.length) return;
    setState(() => _path = _path.sublist(0, index));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final db = ref.watch(databaseProvider);
    final moving = widget.moving;
    return Scaffold(
      key: const ValueKey('move-copy-picker'),
      backgroundColor: OrbitColors.background,
      appBar: AppBar(
        leading: IconButton(
          tooltip: l10n.actionBack,
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(moving ? l10n.pickerMoveToTitle : l10n.pickerCopyToTitle),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: OrbitSpacing.three,
                ),
                children: [
                  _crumb(l10n.tabLibrary, 0, selected: _path.isEmpty),
                  for (var i = 0; i < _path.length; i++) ...[
                    Center(
                      child: Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: OrbitColors.textSecondary,
                      ),
                    ),
                    _crumb(
                      _path[i].name,
                      i + 1,
                      selected: i == _path.length - 1,
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OrbitSpacing.four,
                OrbitSpacing.one,
                OrbitSpacing.four,
                OrbitSpacing.two,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _path.isEmpty ? l10n.tabLibrary : _path.last.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('picker-new-folder'),
                    onPressed: _newFolder,
                    icon:
                        const Icon(Icons.create_new_folder_outlined, size: 18),
                    label: Text(l10n.libraryNewFolder),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _blockedReady
                  ? StreamBuilder<List<NodeRow>>(
                      stream: db.watchChildrenOf(_destinationId),
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return Center(
                            child: Text(l10n.pickerLoadFailed),
                          );
                        }
                        if (!snapshot.hasData) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        final folders = [
                          for (final row in snapshot.data!)
                            if (row.kind == NodeKind.folder.index &&
                                !_hidden.contains(row.id) &&
                                !(moving && _blocked.contains(row.id)))
                              row,
                        ]..sort(
                            (a, b) => a.name.toLowerCase().compareTo(
                                  b.name.toLowerCase(),
                                ),
                          );
                        if (folders.isEmpty) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(OrbitSpacing.six),
                              child: Text(
                                l10n.pickerNoFolders,
                                style: TextStyle(
                                  color: OrbitColors.textSecondary,
                                ),
                              ),
                            ),
                          );
                        }
                        return ListView.builder(
                          itemCount: folders.length,
                          itemBuilder: (context, index) {
                            final folder = folders[index];
                            return ListTile(
                              key: ValueKey('picker-folder-${folder.id}'),
                              leading: Icon(
                                Icons.folder_outlined,
                                color: OrbitColors.accent,
                              ),
                              title: Text(
                                folder.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: const Icon(
                                Icons.chevron_right_rounded,
                              ),
                              onTap: () => _openFolder(folder),
                            );
                          },
                        );
                      },
                    )
                  : const Center(child: CircularProgressIndicator()),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OrbitSpacing.four,
                OrbitSpacing.three,
                OrbitSpacing.four,
                OrbitSpacing.four,
              ),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('picker-confirm'),
                  onPressed: _busy ? null : _confirm,
                  child: Text(
                    moving ? l10n.pickerMoveHere : l10n.pickerCopyHere,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _crumb(String label, int index, {required bool selected}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: InkWell(
          key: ValueKey('picker-crumb-$index'),
          borderRadius: BorderRadius.circular(OrbitRadii.full),
          onTap: selected ? null : () => _jumpTo(index),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 160),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: selected ? OrbitColors.accent : OrbitColors.surfaceRaised,
              borderRadius: BorderRadius.circular(OrbitRadii.full),
              border: Border.all(
                color: selected ? Colors.transparent : OrbitColors.hairline,
              ),
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: selected
                        ? OrbitColors.onAccent
                        : OrbitColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
        ),
      ),
    );
  }
}
