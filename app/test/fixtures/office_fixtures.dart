import 'dart:typed_data';

void putU16(Uint8List bytes, int offset, int value) {
  bytes[offset] = value & 0xFF;
  bytes[offset + 1] = (value >> 8) & 0xFF;
}

void putU32(Uint8List bytes, int offset, int value) {
  bytes[offset] = value & 0xFF;
  bytes[offset + 1] = (value >> 8) & 0xFF;
  bytes[offset + 2] = (value >> 16) & 0xFF;
  bytes[offset + 3] = (value >> 24) & 0xFF;
}

void putU64(Uint8List bytes, int offset, int value) {
  putU32(bytes, offset, value & 0xFFFFFFFF);
  putU32(bytes, offset + 4, value >> 32);
}

List<int> utf16leBytes(String text) {
  final out = <int>[];
  for (final code in text.runes) {
    if (code <= 0xFFFF) {
      out
        ..add(code & 0xFF)
        ..add((code >> 8) & 0xFF);
    } else {
      final value = code - 0x10000;
      final high = 0xD800 | (value >> 10);
      final low = 0xDC00 | (value & 0x3FF);
      out
        ..add(high & 0xFF)
        ..add((high >> 8) & 0xFF)
        ..add(low & 0xFF)
        ..add((low >> 8) & 0xFF);
    }
  }
  return out;
}

Uint8List buildCompoundFile(
  Map<String, List<int>> streams, {
  bool forceDifat = false,
}) {
  const sectorSize = 512;
  const miniSectorSize = 64;
  const miniCutoff = 4096;
  const endOfChain = 0xFFFFFFFE;
  const freeSector = 0xFFFFFFFF;
  const fatSectorValue = 0xFFFFFFFD;
  const difatSectorValue = 0xFFFFFFFC;

  final sectors = <Uint8List>[];
  final links = <int, int>{};

  int addSector(List<int>? data) {
    final sector = Uint8List(sectorSize);
    if (data != null) {
      final length = data.length < sectorSize ? data.length : sectorSize;
      sector.setRange(0, length, data);
    }
    sectors.add(sector);
    return sectors.length - 1;
  }

  ({int start, int size, int sectorCount}) allocateRegular(List<int> data) {
    if (data.isEmpty) {
      return (start: endOfChain, size: 0, sectorCount: 0);
    }
    final ids = <int>[];
    for (var offset = 0; offset < data.length; offset += sectorSize) {
      final end = offset + sectorSize;
      final chunk =
          end <= data.length ? data.sublist(offset, end) : data.sublist(offset);
      ids.add(addSector(chunk));
    }
    for (var i = 0; i < ids.length; i++) {
      links[ids[i]] = i + 1 < ids.length ? ids[i + 1] : endOfChain;
    }
    return (start: ids.first, size: data.length, sectorCount: ids.length);
  }

  final miniData = <int>[];
  final miniFat = <int>[];
  final streamEntries = <({String name, int start, int size})>[];

  for (final entry in streams.entries) {
    final data = entry.value;
    if (data.isEmpty) {
      streamEntries.add((name: entry.key, start: endOfChain, size: 0));
      continue;
    }
    if (data.length < miniCutoff) {
      final count = (data.length + miniSectorSize - 1) ~/ miniSectorSize;
      final firstMini = miniFat.length;
      for (var i = 0; i < count; i++) {
        final miniIndex = miniFat.length;
        miniFat.add(endOfChain);
        if (i > 0) miniFat[miniIndex - 1] = miniIndex;
        miniFat[miniIndex] = endOfChain;
        final start = i * miniSectorSize;
        final end = start + miniSectorSize;
        if (end <= data.length) {
          miniData.addAll(data.sublist(start, end));
        } else {
          miniData.addAll(data.sublist(start));
          miniData.addAll(List<int>.filled(end - data.length, 0));
        }
      }
      streamEntries.add((
        name: entry.key,
        start: firstMini,
        size: data.length,
      ));
    }
  }

  final rootStream = allocateRegular(miniData);
  List<int> miniFatBytes = const [];
  if (miniFat.isNotEmpty) {
    miniFatBytes = <int>[];
    for (final entry in miniFat) {
      final value = Uint8List(4);
      putU32(value, 0, entry);
      miniFatBytes.addAll(value);
    }
  }
  final miniFatStream = allocateRegular(miniFatBytes);
  final miniFatSectorCount =
      (miniFatBytes.length + sectorSize - 1) ~/ sectorSize;

  for (final entry in streams.entries) {
    if (streams[entry.key]!.length >= miniCutoff) {
      final data = entry.value;
      final allocated = allocateRegular(data);
      streamEntries.add((
        name: entry.key,
        start: allocated.start,
        size: allocated.size,
      ));
    }
  }

  final sortedStreams = streamEntries;
  final directoryBytes = <int>[];
  final directory = Uint8List((sortedStreams.length + 1) * 128);
  void writeEntry(
    int index,
    String name,
    int type,
    int start,
    int size, {
    int child = 0xFFFFFFFF,
    int right = 0xFFFFFFFF,
  }) {
    final base = index * 128;
    final units = name.codeUnits;
    for (var i = 0; i < units.length && i < 31; i++) {
      putU16(directory, base + i * 2, units[i]);
    }
    putU16(directory, base + 64, (units.length + 1) * 2);
    directory[base + 66] = type;
    directory[base + 67] = 1;
    putU32(directory, base + 68, 0xFFFFFFFF);
    putU32(directory, base + 72, right);
    putU32(directory, base + 76, child);
    putU32(directory, base + 116, start);
    putU64(directory, base + 120, size);
  }

  writeEntry(
    0,
    'Root Entry',
    5,
    rootStream.start,
    rootStream.size,
    child: sortedStreams.isEmpty ? 0xFFFFFFFF : 1,
  );
  for (var i = 0; i < sortedStreams.length; i++) {
    final entry = sortedStreams[i];
    writeEntry(
      i + 1,
      entry.name,
      2,
      entry.start,
      entry.size,
      right: i + 1 < sortedStreams.length ? i + 2 : 0xFFFFFFFF,
    );
  }
  directoryBytes.addAll(directory);
  final directoryStream = allocateRegular(directoryBytes);

  var fatSectorCount = 1;
  late int difatSectorCount;
  while (true) {
    difatSectorCount = forceDifat
        ? (fatSectorCount + 126) ~/ 127
        : (fatSectorCount > 109 ? (fatSectorCount - 109 + 126) ~/ 127 : 0);
    final needed = sectors.length + fatSectorCount + difatSectorCount;
    if (fatSectorCount * (sectorSize ~/ 4) >= needed) break;
    fatSectorCount++;
  }
  final fatSectorIds = <int>[];
  for (var i = 0; i < fatSectorCount; i++) {
    fatSectorIds.add(addSector(null));
  }
  final difatSectorIds = <int>[];
  for (var i = 0; i < difatSectorCount; i++) {
    difatSectorIds.add(addSector(null));
  }

  final totalSectors = sectors.length;
  final fatEntries = List<int>.filled(totalSectors, freeSector);
  links.forEach((sector, next) {
    fatEntries[sector] = next;
  });
  for (final id in fatSectorIds) {
    fatEntries[id] = fatSectorValue;
  }
  for (final id in difatSectorIds) {
    fatEntries[id] = difatSectorValue;
  }
  for (var i = 0; i < fatSectorIds.length; i++) {
    final sector = sectors[fatSectorIds[i]];
    final baseIndex = i * (sectorSize ~/ 4);
    for (var j = 0; j < sectorSize ~/ 4; j++) {
      final index = baseIndex + j;
      final value = index < fatEntries.length ? fatEntries[index] : freeSector;
      putU32(sector, j * 4, value);
    }
  }

  final remainingFatIds = forceDifat
      ? fatSectorIds
      : (fatSectorIds.length > 109 ? fatSectorIds.sublist(109) : <int>[]);
  for (var i = 0; i < difatSectorIds.length; i++) {
    final sector = sectors[difatSectorIds[i]];
    final start = i * 127;
    for (var j = 0; j < 127; j++) {
      final index = start + j;
      final value =
          index < remainingFatIds.length ? remainingFatIds[index] : freeSector;
      putU32(sector, j * 4, value);
    }
    final next =
        i + 1 < difatSectorIds.length ? difatSectorIds[i + 1] : endOfChain;
    putU32(sector, 127 * 4, next);
  }

  final header = Uint8List(sectorSize);
  header.setRange(0, 8, [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]);
  putU16(header, 24, 0x003E);
  putU16(header, 26, 3);
  putU16(header, 28, 0xFFFE);
  putU16(header, 30, 9);
  putU16(header, 32, 6);
  putU32(header, 40, 0);
  putU32(header, 44, fatSectorCount);
  putU32(header, 48, directoryStream.start);
  putU32(header, 52, 0);
  putU32(header, 56, miniCutoff);
  putU32(
    header,
    60,
    miniFatSectorCount > 0 ? miniFatStream.start : endOfChain,
  );
  putU32(header, 64, miniFatSectorCount);
  putU32(
    header,
    68,
    difatSectorIds.isNotEmpty ? difatSectorIds.first : endOfChain,
  );
  putU32(header, 72, difatSectorIds.length);
  for (var i = 0; i < 109; i++) {
    final value = forceDifat
        ? freeSector
        : (i < fatSectorIds.length && i < 109 ? fatSectorIds[i] : freeSector);
    putU32(header, 76 + i * 4, value);
  }

  final totalLength = sectorSize + sectors.length * sectorSize;
  final result = Uint8List(totalLength);
  result.setRange(0, sectorSize, header);
  for (var i = 0; i < sectors.length; i++) {
    result.setRange(
      sectorSize + i * sectorSize,
      sectorSize + (i + 1) * sectorSize,
      sectors[i],
    );
  }
  return result;
}

// PPT record helpers

List<int> pptRecord(
  int type,
  List<int> body, {
  int version = 0,
  int instance = 0,
}) {
  final out = Uint8List(8 + body.length);
  final first = ((instance & 0xFFF) << 4) | (version & 0xF);
  putU16(out, 0, first);
  putU16(out, 2, type);
  putU32(out, 4, body.length);
  out.setRange(8, out.length, body);
  return out;
}

List<int> pptContainer(
  int type,
  List<List<int>> children, {
  int instance = 0,
}) {
  final body = <int>[];
  for (final child in children) {
    body.addAll(child);
  }
  return pptRecord(type, body, version: 0xF, instance: instance);
}

List<int> pptTextChars(String text) => pptRecord(0x0FA0, utf16leBytes(text));

List<int> pptTextBytes(List<int> bytes) => pptRecord(0x0FA8, bytes);

List<int> pptTextHeader() => pptRecord(0x0F9F, [0, 0, 0, 0]);

List<int> pptSlidePersist(int slideId) {
  final body = Uint8List(20);
  putU32(body, 0, slideId + 100);
  putU32(body, 4, 0);
  putU32(body, 8, 0);
  putU32(body, 12, slideId);
  putU32(body, 16, 0);
  return pptRecord(0x03F3, body);
}

List<int> pptSlideAtom() {
  final body = Uint8List(24);
  putU32(body, 0, 1);
  putU32(body, 12, 1);
  return pptRecord(0x03EF, body, version: 2);
}

List<int> _pptDrawingWith(List<List<int>> textAtoms) => pptContainer(
      0x040C,
      [
        pptContainer(0xF002, [
          for (final atom in textAtoms) ...[pptTextHeader(), atom],
        ]),
      ],
    );

List<int> pptSlideContainer(List<List<int>> textAtoms) => pptContainer(
      0x03EE,
      [pptSlideAtom(), _pptDrawingWith(textAtoms)],
    );

List<int> pptDocumentContainer({int slideCount = 2, List<List<int>>? outline}) {
  final slideListChildren = <List<int>>[];
  for (var i = 0; i < slideCount; i++) {
    slideListChildren.add(pptSlidePersist(i + 1));
    if (outline != null && i < outline.length) {
      slideListChildren.add(outline[i]);
    }
  }
  return pptContainer(0x03E8, [
    pptContainer(0x0FF0, slideListChildren, instance: 0),
  ]);
}

const List<int> cp1252PriceLine = [
  0x50,
  0x72,
  0x69,
  0x63,
  0x65,
  0x20,
  0x80,
  0x35,
  0x20,
  0x97,
  0x20,
  0x93,
  0x71,
  0x75,
  0x6F,
  0x74,
  0x65,
  0x64,
  0x94,
  0x0B,
  0x6E,
  0x65,
  0x78,
  0x74,
];

Uint8List legacyPptFixture({
  bool forceDifat = false,
  bool outlineOnly = false,
}) {
  final List<int> stream;
  if (outlineOnly) {
    stream = [
      ...pptDocumentContainer(
        slideCount: 2,
        outline: [
          pptTextChars('Outline slide one'),
          pptTextBytes([
            0x4F,
            0x75,
            0x74,
            0x6C,
            0x69,
            0x6E,
            0x65,
            0x20,
            0x64,
            0x65,
            0x63,
            0x6B
          ]),
        ],
      ),
    ];
  } else {
    final slideOne = pptSlideContainer([
      pptTextChars('First slide café 世界\u000Bsecond line'),
    ]);
    final slideTwo = pptSlideContainer([
      pptTextBytes(cp1252PriceLine),
    ]);
    final notes = pptContainer(0x03F0, [
      pptRecord(0x03F1, List<int>.filled(8, 0), version: 1),
      _pptDrawingWith([pptTextChars('Hidden notes text')]),
    ]);
    final master = pptContainer(0x03F8, [
      _pptDrawingWith([pptTextChars('Master layout text')]),
    ]);
    stream = [
      ...pptDocumentContainer(slideCount: 2),
      ...slideOne,
      ...notes,
      ...slideTwo,
      ...master,
    ];
  }
  return buildCompoundFile(
    {'PowerPoint Document': stream},
    forceDifat: forceDifat,
  );
}

Uint8List encryptedOleFixture() {
  return buildCompoundFile({
    'EncryptionInfo': [0x04, 0x00, 0x04, 0x00, 0x40, 0x00, 0x00, 0x00],
    'EncryptedPackage': List<int>.filled(96, 0xAB),
  });
}
