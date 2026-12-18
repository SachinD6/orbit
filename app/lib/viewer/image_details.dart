import 'dart:typed_data';
import 'dart:ui' as ui;

/// Decoded pixel dimensions for an image preview.
class ImageDimensions {
  const ImageDimensions({required this.width, required this.height});

  final int width;
  final int height;
}

/// Reads the first frame's pixel size, releasing the codec and image right
/// away so details never keep a decoded bitmap alive.
Future<ImageDimensions?> decodeImageDimensions(Uint8List bytes) async {
  ui.Codec? codec;
  try {
    codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    try {
      return ImageDimensions(width: image.width, height: image.height);
    } finally {
      image.dispose();
    }
  } on Object {
    return null;
  } finally {
    codec?.dispose();
  }
}
