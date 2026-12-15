import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'metadata_sync.dart';

const String _metadataDirectoryName = 'metadata';
const int _sequenceDigits = 12;

/// Local stand-in for the vault metadata channel. Each message is one
/// encrypted op or snapshot, written as `metadata/<seq>.bin`.
class LocalMetadataGateway implements MetadataGateway, MutableMetadataGateway {
  LocalMetadataGateway(this.root);

  final Directory root;

  Directory get _directory =>
      Directory(p.join(root.path, _metadataDirectoryName));

  @override
  Future<void> postMessage(List<int> bytes) async {
    _directory.createSync(recursive: true);
    final sequence = _nextSequence();
    final name = _nameFor(sequence);
    final temp = File(p.join(_directory.path, '$name.tmp'));
    try {
      temp.writeAsBytesSync(bytes, flush: true);
      temp.renameSync(p.join(_directory.path, name));
    } on FileSystemException {
      _deleteQuietly(temp);
      rethrow;
    }
  }

  @override
  Future<List<Uint8List>> loadMessages() async => [
        for (final message in await loadStoredMessages()) message.bytes,
      ];

  @override
  Future<List<StoredMetadataMessage>> loadStoredMessages() async {
    if (!_directory.existsSync()) return [];
    final names = _messageFiles().map((file) => p.basename(file.path)).toList()
      ..sort();
    return [
      for (final name in names)
        StoredMetadataMessage(
          id: name,
          bytes: File(p.join(_directory.path, name)).readAsBytesSync(),
        ),
    ];
  }

  @override
  Future<void> deleteMessages(Iterable<String> ids) async {
    for (final id in ids) {
      if (p.basename(id) != id || _sequenceOf(id) == null) continue;
      _deleteQuietly(File(p.join(_directory.path, id)));
    }
  }

  int _nextSequence() {
    var highest = -1;
    for (final file in _messageFiles()) {
      final sequence = _sequenceOf(p.basename(file.path));
      if (sequence != null && sequence > highest) highest = sequence;
    }
    return highest + 1;
  }

  List<File> _messageFiles() => [
        for (final entity in _directory.listSync())
          if (entity is File && _sequenceOf(p.basename(entity.path)) != null)
            entity,
      ];

  int? _sequenceOf(String name) {
    if (!name.endsWith('.bin')) return null;
    return int.tryParse(name.substring(0, name.length - '.bin'.length));
  }

  String _nameFor(int sequence) =>
      '${sequence.toString().padLeft(_sequenceDigits, '0')}.bin';

  void _deleteQuietly(File file) {
    try {
      if (file.existsSync()) file.deleteSync();
    } on FileSystemException {
      // The next sequence reuses this number and overwrites the temp file.
    }
  }
}
