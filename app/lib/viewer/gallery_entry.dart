import 'package:flutter/foundation.dart';

/// One image in a swipeable viewer gallery.
@immutable
class GalleryEntry {
  const GalleryEntry({required this.nodeId, required this.name});

  final String nodeId;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is GalleryEntry && other.nodeId == nodeId && other.name == name;

  @override
  int get hashCode => Object.hash(nodeId, name);
}
