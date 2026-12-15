import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../db/database.dart';
import '../main.dart';
import '../ui/components.dart';
import '../ui/tokens.dart';
import '../viewer/viewer_screen.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  var _results = const <NodeRow>[];
  var _query = '';
  var _answered = true;
  var _failed = false;
  var _request = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    final query = value.trim();
    final request = ++_request;
    setState(() {
      _query = query;
      _results = const [];
      _answered = query.isEmpty;
      _failed = false;
    });
    if (query.isNotEmpty) _search(query, request);
  }

  Future<void> _search(String query, int request) async {
    try {
      final rows = await ref.read(databaseProvider).searchByName(query);
      if (!mounted || request != _request) return;
      setState(() {
        _results = rows;
        _answered = true;
      });
    } on Object {
      if (!mounted || request != _request) return;
      setState(() {
        _failed = true;
        _answered = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: OrbitColors.background,
      appBar: AppBar(
        titleSpacing: 0,
        title: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: OrbitColors.surface,
            borderRadius: BorderRadius.circular(OrbitRadii.full),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.search,
                size: 20,
                color: OrbitColors.textSecondary,
              ),
              const SizedBox(width: OrbitSpacing.two),
              Expanded(
                child: TextField(
                  key: const ValueKey('search-field'),
                  controller: _controller,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  style: Theme.of(context).textTheme.bodyLarge,
                  decoration: const InputDecoration(
                    hintText: 'Search names',
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                  onChanged: _onChanged,
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (_query.isNotEmpty)
            IconButton(
              key: const ValueKey('search-clear'),
              tooltip: 'Clear search',
              onPressed: () {
                _controller.clear();
                _onChanged('');
              },
              icon: const Icon(Icons.close),
            ),
          const SizedBox(width: OrbitSpacing.two),
        ],
      ),
      body: SafeArea(child: _body(context)),
    );
  }

  Widget _body(BuildContext context) {
    if (_query.isEmpty) {
      return const OrbitEmptyState(
        icon: Icons.search,
        title: 'Search your vault',
        body: 'Type a name to search. Matching stays on this phone.',
      );
    }
    if (_failed) {
      return const OrbitEmptyState(
        icon: Icons.search_off,
        title: 'Could not search.',
        body: 'Try again in a moment.',
      );
    }
    if (_results.isEmpty) {
      return _answered
          ? const OrbitEmptyState(
              icon: Icons.search_off,
              title: 'No matches.',
              body: 'Try a shorter prefix or another name.',
            )
          : const SizedBox.shrink();
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.two,
        OrbitSpacing.two,
        OrbitSpacing.two,
        OrbitSpacing.six,
      ),
      itemCount: _results.length,
      itemBuilder: (context, index) => _row(context, _results[index]),
    );
  }

  Widget _row(BuildContext context, NodeRow row) {
    final folder = row.kind == NodeKind.folder.index;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(OrbitRadii.medium),
        onTap: () {
          if (folder) {
            Navigator.of(context).pop(row);
          } else {
            _openFile(row);
          }
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 68),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: OrbitSpacing.three,
              vertical: OrbitSpacing.two,
            ),
            child: Row(
              children: [
                TypeTile(name: row.name, folder: folder),
                const SizedBox(width: OrbitSpacing.three),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context)
                            .textTheme
                            .bodyLarge
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        folder ? 'Folder' : 'File',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (folder)
                  const Icon(
                    Icons.chevron_right,
                    size: 20,
                    color: OrbitColors.textSecondary,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openFile(NodeRow row) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ViewerScreen(nodeId: row.id, name: row.name),
      ),
    );
  }
}
