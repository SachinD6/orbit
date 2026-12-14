import 'package:flutter/material.dart';

import 'core_index/index.dart';
import 'core_models/models.dart';

void main() {
  runApp(const OrbitApp());
}

HybridClock _seedClock() => const HybridClock(
      physicalMillis: 1700000000000,
      counter: 0,
      deviceId: 'demo-device',
    );

OrbitIndex seededDemoIndex() {
  final clock = _seedClock();
  final index = OrbitIndex()
    ..addNode(
      OrbitNode(
        id: 'demo-folder',
        parentId: null,
        name: 'Demo folder',
        kind: NodeKind.folder,
        createdClock: clock,
        updatedClock: clock,
      ),
    )
    ..addNode(
      OrbitNode(
        id: 'demo-file',
        parentId: 'demo-folder',
        name: 'demo.txt',
        kind: NodeKind.fileNode,
        createdClock: clock,
        updatedClock: clock,
      ),
    );
  return index;
}

class OrbitApp extends StatelessWidget {
  const OrbitApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Orbit',
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal)),
      home: const LibraryScreen(),
    );
  }
}

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final nodes = seededDemoIndex().childrenOf(null);
    final demoFile = seededDemoIndex().childrenOf('demo-folder');
    return Scaffold(
      appBar: AppBar(title: const Text('Orbit library')),
      body: ListView(
        children: [
          for (final node in nodes)
            ListTile(
              leading: Icon(
                node.kind == NodeKind.folder
                    ? Icons.folder_outlined
                    : Icons.description_outlined,
              ),
              title: Text(node.name),
              subtitle: Text(node.kind.name),
            ),
          for (final node in demoFile)
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: Text(node.name),
              subtitle: const Text('Seeded demo file'),
            ),
        ],
      ),
    );
  }
}
