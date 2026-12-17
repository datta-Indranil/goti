import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/errors/app_failure.dart';
import 'package:goti/photos/photo_processing.dart';
import 'package:image/image.dart' as img;

/// A camera-like JPEG: GPS position, camera make, and a 90° rotation flag.
Uint8List cameraJpeg({
  int width = 3000,
  int height = 2000,
  int orientation = 6,
}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(200, 90, 24));
  // A marker in the top-left corner, to check the rotation is applied.
  img.fillRect(
    image,
    x1: 0,
    y1: 0,
    x2: 99,
    y2: 99,
    color: img.ColorRgb8(0, 0, 255),
  );
  image.exif.imageIfd
    ..make = 'TestCam'
    ..orientation = orientation;
  image.exif.gpsIfd
    ..gpsLatitudeRef = 'N'
    ..gpsLatitude = 23.780573
    ..gpsLongitudeRef = 'E'
    ..gpsLongitude = 90.419268;
  return img.encodeJpg(image, quality: 90);
}

void main() {
  test('the test image really carries GPS EXIF', () {
    final bytes = cameraJpeg();
    expect(hasMetadataSegment(bytes), isTrue);
    final decoded = img.decodeJpg(bytes)!;
    expect(decoded.exif.gpsIfd.gpsLatitude, closeTo(23.78, 0.01));
  });

  test('removes EXIF (GPS, camera) and every APP1 segment', () {
    final out = preparePhotoSync(cameraJpeg());
    expect(hasMetadataSegment(out.jpeg), isFalse);
    final decoded = img.decodeJpg(out.jpeg)!;
    expect(decoded.exif.isEmpty, isTrue);
    expect(
      latin1.decode(out.jpeg, allowInvalid: true),
      isNot(contains('TestCam')),
    );
  });

  test('turns the picture upright and caps the long edge at 2048 px', () {
    // Orientation 6 = rotate 90° clockwise: 3000×2000 becomes 2000×3000.
    final out = preparePhotoSync(cameraJpeg());
    expect(out.width, 1365);
    expect(out.height, 2048);
    final decoded = img.decodeJpg(out.jpeg)!;
    // After a clockwise turn the blue corner is at the top right.
    final topRight = decoded.getPixel(decoded.width - 10, 10);
    expect(topRight.b, greaterThan(150));
    expect(topRight.r, lessThan(100));
  });

  test('small pictures keep their size', () {
    final out = preparePhotoSync(
      cameraJpeg(width: 800, height: 600, orientation: 1),
    );
    expect((out.width, out.height), (800, 600));
  });

  test('PNG input works too', () {
    final png = img.encodePng(img.Image(width: 40, height: 30));
    final out = preparePhotoSync(png);
    expect((out.width, out.height), (40, 30));
    expect(out.jpeg.sublist(0, 2), [0xFF, 0xD8]);
  });

  test('unreadable files are refused with a clear message', () {
    expect(
      () => preparePhotoSync(Uint8List.fromList(utf8.encode('not a picture'))),
      throwsA(
        isA<ValidationFailure>().having(
          (f) => f.message,
          'message',
          contains('HEIC'),
        ),
      ),
    );
  });

  test('runs in a background isolate', () async {
    final out = await preparePhoto(
      cameraJpeg(width: 400, height: 300, orientation: 1),
    );
    expect(hasMetadataSegment(out.jpeg), isFalse);
  });
}
