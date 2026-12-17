import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../core/errors/app_failure.dart';

/// A picture ready to store and upload: a fresh JPEG with no metadata.
class PreparedPhoto {
  const PreparedPhoto(this.jpeg, this.width, this.height);

  final Uint8List jpeg;
  final int width;
  final int height;
}

abstract final class PhotoLimits {
  /// Longest edge after resizing.
  static const maxEdge = 2048;
  static const jpegQuality = 85;

  /// Files larger than this are refused before decoding (memory).
  static const maxInputBytes = 40 * 1024 * 1024;

  /// The storage bucket refuses objects above 5 MB.
  static const maxOutputBytes = 5 * 1024 * 1024;

  /// Also enforced by the server (P0413).
  static const perActivity = 10;
}

/// Decodes [input] (JPEG, PNG, WebP, GIF, BMP, TIFF), turns it upright,
/// shrinks it to [PhotoLimits.maxEdge] and writes a new JPEG **without**
/// EXIF (GPS position, camera, time), XMP, ICC or text chunks. Runs in a
/// background isolate. Throws [ValidationFailure] for files it can't read.
Future<PreparedPhoto> preparePhoto(Uint8List input) =>
    Isolate.run(() => preparePhotoSync(input));

PreparedPhoto preparePhotoSync(Uint8List input) {
  if (input.lengthInBytes > PhotoLimits.maxInputBytes) {
    throw const ValidationFailure('That photo is too large (over 40 MB).');
  }
  img.Image? decoded;
  try {
    decoded = img.decodeImage(input);
  } on Object {
    decoded = null;
  }
  if (decoded == null) {
    throw const ValidationFailure(
      "GOTI couldn't read that photo. Use JPEG, PNG or WebP (HEIC and RAW "
      "aren't supported yet).",
    );
  }
  // Apply the EXIF rotation to the pixels, since the EXIF goes.
  var image = img.bakeOrientation(decoded);
  final longest = math.max(image.width, image.height);
  if (longest > PhotoLimits.maxEdge) {
    image = image.width >= image.height
        ? img.copyResize(
            image,
            width: PhotoLimits.maxEdge,
            interpolation: img.Interpolation.average,
          )
        : img.copyResize(
            image,
            height: PhotoLimits.maxEdge,
            interpolation: img.Interpolation.average,
          );
  }
  image
    ..exif = img.ExifData()
    ..iccProfile = null
    ..textData = null;
  final jpeg = img.encodeJpg(image, quality: PhotoLimits.jpegQuality);
  if (jpeg.lengthInBytes > PhotoLimits.maxOutputBytes) {
    throw const ValidationFailure('That photo is too large to share.');
  }
  return PreparedPhoto(jpeg, image.width, image.height);
}

/// True when [jpeg] carries an APP1 (EXIF/XMP) segment. Used by tests and as
/// a last check before upload.
bool hasMetadataSegment(Uint8List jpeg) {
  // JPEG: FFD8, then segments FFxx + 2-byte length until SOS (FFDA).
  var i = 2;
  while (i + 4 <= jpeg.length) {
    if (jpeg[i] != 0xFF) return false;
    final marker = jpeg[i + 1];
    if (marker == 0xDA) return false; // image data starts
    if (marker == 0xE1) return true; // APP1: EXIF or XMP
    final len = (jpeg[i + 2] << 8) | jpeg[i + 3];
    i += 2 + len;
  }
  return false;
}
