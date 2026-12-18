/// Metadata for one embedded audio or subtitle track.
class MediaTrack {
  const MediaTrack({
    required this.index,
    required this.groupIndex,
    required this.trackIndex,
    required this.selected,
    this.language,
    this.label,
    this.codec,
  });

  /// Position in the flattened track list of its type.
  final int index;

  /// Index into the native player track groups.
  final int groupIndex;

  /// Index inside the native track group.
  final int trackIndex;

  final String? language;
  final String? label;
  final String? codec;
  final bool selected;

  String get displayName {
    final trimmedLabel = label?.trim();
    if (trimmedLabel != null && trimmedLabel.isNotEmpty) return trimmedLabel;
    final trimmedLanguage = language?.trim();
    if (trimmedLanguage != null && trimmedLanguage.isNotEmpty) {
      return trimmedLanguage;
    }
    final trimmedCodec = codec?.trim();
    if (trimmedCodec != null && trimmedCodec.isNotEmpty) return trimmedCodec;
    return 'Track ${index + 1}';
  }

  factory MediaTrack.fromMap(Map<Object?, Object?> map) {
    return MediaTrack(
      index: _readInt(map['index']) ?? 0,
      groupIndex: _readInt(map['groupIndex']) ?? 0,
      trackIndex: _readInt(map['trackIndex']) ?? 0,
      language: _readString(map['language']),
      label: _readString(map['label']),
      codec: _readString(map['codec']),
      selected: map['selected'] == true,
    );
  }
}

/// Identifies a selected native track group entry.
class MediaTrackSelection {
  const MediaTrackSelection({
    required this.groupIndex,
    required this.trackIndex,
  });

  final int groupIndex;
  final int trackIndex;

  static MediaTrackSelection? tryParse(Object? value) {
    if (value is! Map) return null;
    final group = _readInt(value['groupIndex']);
    final track = _readInt(value['trackIndex']);
    if (group == null || track == null) return null;
    return MediaTrackSelection(groupIndex: group, trackIndex: track);
  }

  @override
  bool operator ==(Object other) {
    return other is MediaTrackSelection &&
        other.groupIndex == groupIndex &&
        other.trackIndex == trackIndex;
  }

  @override
  int get hashCode => Object.hash(groupIndex, trackIndex);

  @override
  String toString() => 'MediaTrackSelection($groupIndex, $trackIndex)';
}

/// Embedded audio and subtitle tracks with the active selection.
class MediaTracks {
  const MediaTracks({
    this.audioTracks = const [],
    this.subtitleTracks = const [],
    this.selectedAudio,
    this.selectedText,
  });

  static const MediaTracks empty = MediaTracks();

  final List<MediaTrack> audioTracks;
  final List<MediaTrack> subtitleTracks;
  final MediaTrackSelection? selectedAudio;
  final MediaTrackSelection? selectedText;

  bool get hasSubtitles => subtitleTracks.isNotEmpty;
  bool get subtitlesEnabled => selectedText != null;

  factory MediaTracks.fromMap(Map<Object?, Object?> map) {
    final audio = _parseTrackList(map['audioTracks']);
    final subtitles = _parseTrackList(map['subtitleTracks']);
    final audioSelection = MediaTrackSelection.tryParse(map['selectedAudio']) ??
        _selectedIn(audio);
    final textSelection = MediaTrackSelection.tryParse(map['selectedText']) ??
        _selectedIn(subtitles);
    return MediaTracks(
      audioTracks: List.unmodifiable(audio),
      subtitleTracks: List.unmodifiable(subtitles),
      selectedAudio: audioSelection,
      selectedText: textSelection,
    );
  }
}

List<MediaTrack> _parseTrackList(Object? value) {
  if (value is! List) return const [];
  final tracks = <MediaTrack>[];
  for (final entry in value) {
    if (entry is Map) {
      tracks.add(MediaTrack.fromMap(Map<Object?, Object?>.from(entry)));
    }
  }
  return tracks;
}

MediaTrackSelection? _selectedIn(List<MediaTrack> tracks) {
  for (final track in tracks) {
    if (track.selected) {
      return MediaTrackSelection(
        groupIndex: track.groupIndex,
        trackIndex: track.trackIndex,
      );
    }
  }
  return null;
}

int? _readInt(Object? value) {
  if (value is int) return value;
  if (value is num && value.isFinite) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

String? _readString(Object? value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}
