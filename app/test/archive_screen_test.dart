import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/library/archive_screen.dart';
import 'package:orbit/library/archive_service.dart';
import 'package:orbit/ui/theme.dart';
import 'package:orbit/ui/tokens.dart';

class _FakeArchiveService implements ArchiveService {
  List<ArchiveEntryInfo> entries = const [];
  Object? listError;
  var listCalls = 0;
  Completer<ArchiveExtractResult>? pendingExtract;
  ArchiveExtractResult result = const ArchiveExtractResult(
    extractedFiles: 0,
    extractedFolders: 0,
    skippedEntries: 0,
    errors: [],
  );
  String? lastNodeId;
  String? lastParentId;
  String? lastName;

  @override
  int get maxArchiveBytes => maxArchiveInputBytes;

  @override
  int get maxEntries => maxArchiveEntryCount;

  @override
  int get maxEntryBytes => maxArchiveSingleEntryBytes;

  @override
  int get maxTotalUncompressedBytes => maxArchiveTotalUncompressedBytes;

  @override
  Future<List<ArchiveEntryInfo>> listEntries(
    String nodeId, {
    String? name,
  }) async {
    listCalls++;
    final error = listError;
    if (error != null) throw error;
    return entries;
  }

  @override
  Future<ArchiveExtractResult> extractAll(
    String nodeId, {
    required String? parentId,
    String? name,
    void Function(int done, int total)? onProgress,
  }) async {
    lastNodeId = nodeId;
    lastParentId = parentId;
    lastName = name;
    final total = entries.length;
    onProgress?.call(0, total);
    final pending = pendingExtract;
    if (pending != null) {
      onProgress?.call(1, total);
      return pending.future;
    }
    onProgress?.call(total, total);
    return result;
  }

  @override
  Future<String> createZip({
    required String? parentId,
    required List<ArchiveInput> inputs,
    String zipName = 'archive.zip',
  }) =>
      throw UnimplementedError();

  @override
  Future<String> createZipFromNodes(
    List<String> nodeIds, {
    required String? parentId,
    String zipName = 'archive.zip',
  }) =>
      throw UnimplementedError();
}

const _entries = [
  ArchiveEntryInfo(
    path: 'docs/',
    size: 0,
    compressedSize: 0,
    isDirectory: true,
  ),
  ArchiveEntryInfo(
    path: 'docs/readme.txt',
    size: 12,
    compressedSize: 8,
    isDirectory: false,
  ),
  ArchiveEntryInfo(
    path: 'photos/2024/a very long photo name for layout checks.jpg',
    size: 2048,
    compressedSize: 1500,
    isDirectory: false,
  ),
];

Widget _app(
  _FakeArchiveService service, {
  bool dark = false,
  String name = 'bundle.zip',
  String? parentId = 'dest-1',
}) {
  return ProviderScope(
    child: MaterialApp(
      theme: orbitTheme(dark: dark),
      home: ArchiveScreen(
        nodeId: 'zip-node',
        name: name,
        parentId: parentId,
        service: service,
      ),
    ),
  );
}

void main() {
  tearDown(() => setOrbitDarkMode(false));

  testWidgets('shows entries, extracts with progress, and reports results',
      (tester) async {
    final service = _FakeArchiveService()
      ..entries = _entries
      ..pendingExtract = Completer<ArchiveExtractResult>();
    await tester.pumpWidget(_app(service));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('archive-screen')), findsOneWidget);
    expect(find.byKey(const ValueKey('archive-back')), findsOneWidget);
    expect(find.text('2 files'), findsOneWidget);
    expect(find.text('1 folder'), findsOneWidget);
    expect(find.text('docs/readme.txt'), findsOneWidget);
    expect(
      find.text('photos/2024/a very long photo name for layout checks.jpg'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('archive-extract-all')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('archive-extract-all')));
    await tester.pump();
    expect(find.text('Extracting 1/3'), findsOneWidget);
    expect(service.lastNodeId, 'zip-node');
    expect(service.lastParentId, 'dest-1');
    expect(service.lastName, 'bundle.zip');

    service.pendingExtract!.complete(
      const ArchiveExtractResult(
        extractedFiles: 2,
        extractedFolders: 1,
        skippedEntries: 1,
        errors: ['../evil.txt: Skipped unsafe path'],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('archive-result')), findsOneWidget);
    expect(
      find.textContaining('Extracted 2 files and 1 folder.'),
      findsWidgets,
    );
    expect(find.textContaining('Skipped 1 entry.'), findsWidgets);
    expect(find.text('../evil.txt: Skipped unsafe path'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('archive-open-library')),
      findsOneWidget,
    );
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('shows an error and retries loading', (tester) async {
    final service = _FakeArchiveService()
      ..listError = const FormatException(
        'Encrypted ZIP archives are not supported.',
      );
    await tester.pumpWidget(_app(service));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('archive-error')), findsOneWidget);
    expect(
      find.text('Encrypted ZIP archives are not supported.'),
      findsOneWidget,
    );
    expect(service.listCalls, 1);

    service
      ..listError = null
      ..entries = _entries;
    await tester.tap(find.byKey(const ValueKey('archive-retry')));
    await tester.pumpAndSettle();

    expect(service.listCalls, 2);
    expect(find.byKey(const ValueKey('archive-error')), findsNothing);
    expect(find.text('docs/readme.txt'), findsOneWidget);
  });

  testWidgets('empty archives show the empty state and disable extraction',
      (tester) async {
    final service = _FakeArchiveService()..entries = const [];
    await tester.pumpWidget(_app(service));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('archive-empty')), findsOneWidget);
    expect(find.text('Empty archive'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.byKey(const ValueKey('archive-extract-all')),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('200 percent text has no overflow in list and result states',
      (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final service = _FakeArchiveService()
      ..entries = _entries
      ..pendingExtract = Completer<ArchiveExtractResult>();
    await tester.pumpWidget(_app(service));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('archive-extract-all')));
    await tester.pump();
    expect(tester.takeException(), isNull);

    service.pendingExtract!.complete(
      const ArchiveExtractResult(
        extractedFiles: 2,
        extractedFolders: 1,
        skippedEntries: 1,
        errors: [
          'a-very-long-unsafe-entry-name-that-should-wrap-nicely-in-the-result-card.txt: '
              'Skipped unsafe path',
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('archive-result')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders in dark mode', (tester) async {
    final service = _FakeArchiveService()..entries = _entries;
    await tester.pumpWidget(_app(service, dark: true));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('archive-screen')), findsOneWidget);
    expect(find.text('docs/readme.txt'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
