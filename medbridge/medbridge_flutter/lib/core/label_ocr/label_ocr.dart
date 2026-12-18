import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'label_ocr_stub.dart'
    if (dart.library.js_interop) 'label_ocr_web.dart'
    as impl;

/// Outcome of reading a bottle photo.
sealed class OcrOutcome {
  const OcrOutcome();
}

/// The text read from the photo, one label line per entry.
final class OcrRead extends OcrOutcome {
  const OcrRead(this.lines);
  final List<String> lines;
}

/// The person closed the picker without choosing a photo.
final class OcrCancelled extends OcrOutcome {
  const OcrCancelled();
}

/// No readable text, or the text reader could not load.
final class OcrFailed extends OcrOutcome {
  const OcrFailed();
}

/// Reads label text from a bottle photo, on the device. In the browser the
/// photo comes from the camera (phones) or a file (computers) and is read
/// by Tesseract.js in the page; the image is never uploaded or stored.
abstract interface class LabelOcr {
  /// Whether photo reading is offered on this platform.
  bool get available;

  /// Opens the camera / file picker and reads the chosen photo. Must be
  /// called straight from a tap: browsers only open pickers on a gesture.
  /// [onPicked] fires once a photo is chosen (show "reading" only then: a
  /// closed picker is not always reported); [onProgress] reports reading
  /// progress, 0–1, or `null` while the text reader is still loading.
  /// [cameraOnly] opens the rear camera straight away on phones (bottles);
  /// off, phones offer the camera or a saved picture (discharge pages).
  /// [maxSidePx] caps the photo's long side before reading: a full page
  /// needs more pixels than a bottle label.
  Future<OcrOutcome> pickAndRead({
    void Function()? onPicked,
    void Function(double? progress)? onProgress,
    bool cameraOnly = true,
    int maxSidePx = 1600,
  });
}

final labelOcrProvider = Provider<LabelOcr>((ref) => impl.createLabelOcr());

/// Cleans raw OCR text into label lines: trims, drops blanks and lines with
/// no letters (barcodes, dotted rules).
List<String> labelLines(String raw) => [
  for (final l in raw.split('\n'))
    if (RegExp('[A-Za-z]{2,}').hasMatch(l))
      l.trim().replaceAll(RegExp(r'\s+'), ' '),
];
