import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core_models/models.dart';
import '../db/database.dart';
import '../main.dart';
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
      appBar: AppBar(
        title: TextField(
          key: const ValueKey('search-field'),
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: 'Search names',
            border: InputBorder.none,
          ),
          onChanged: _onChanged,
        ),
      ),
      body: SafeArea(child: _body(context)),
    );
  }

  Widget _body(BuildContext context) {
    if (_query.isEmpty) {
      return const Center(child: Text('Type a name to search.'));
    }
    if (_failed) {
      return const Center(child: Text('Could not search.'));
    }
    if (_results.isEmpty) {
      return _answered
          ? const Center(child: Text('No matches.'))
          : const SizedBox.shrink();
    }
    return ListView.builder(
      itemCount: _results.length,
      itemBuilder: (context, index) => _row(context, _results[index]),
    );
  }

  Widget _row(BuildContext context, NodeRow row) {
    final isFolder = row.kind == NodeKind.folder.index;
    return ListTile(
      leading: Icon(
        isFolder ? Icons.folder_outlined : Icons.description_outlined,
      ),
      title: Text(row.name),
      onTap: () {
        if (isFolder) {
          Navigator.of(context).pop(row);
        } else {
          _openFile(row);
        }
      },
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
