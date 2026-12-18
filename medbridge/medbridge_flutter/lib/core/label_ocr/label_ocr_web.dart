import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;

import 'package:web/web.dart' as web;

import 'label_ocr.dart';

/// Tesseract.js, pinned. Loaded on first use only; its worker, WebAssembly
/// core and English data come from the same CDN. Recognition runs in the
/// page: the photo itself never leaves the browser.
const _tesseractUrl =
    'https://cdn.jsdelivr.net/npm/tesseract.js@5.1.1/dist/tesseract.min.js';

/// Upper bounds so a stalled download or a struggling phone ends in a
/// clear "couldn't read" instead of an endless spinner.
const _loadTimeout = Duration(seconds: 90);
const _readTimeout = Duration(seconds: 120);

LabelOcr createLabelOcr() => _WebLabelOcr();

class _WebLabelOcr implements LabelOcr {
  Future<void>? _loading;

  @override
  bool get available => true;

  @override
  Future<OcrOutcome> pickAndRead({
    void Function()? onPicked,
    void Function(double? progress)? onProgress,
    bool cameraOnly = true,
    int maxSidePx = 1600,
  }) async {
    // Open the picker first, synchronously inside the tap.
    final file = _pickImage(cameraOnly: cameraOnly);
    _loading ??= _loadTesseract();
    final picked = await file;
    if (picked == null) return const OcrCancelled();
    onPicked?.call();
    onProgress?.call(null);
    try {
      await _loading!.timeout(_loadTimeout);
      final image = await _shrink(picked, maxSidePx);
      final options = JSObject()
        ..setProperty(
          'logger'.toJS,
          ((JSObject m) {
            final status = m.getProperty<JSAny?>('status'.toJS);
            final progress = m.getProperty<JSAny?>('progress'.toJS);
            if (status.isA<JSString>() &&
                (status! as JSString).toDart.contains('recogniz') &&
                progress.isA<JSNumber>()) {
              onProgress?.call((progress! as JSNumber).toDartDouble);
            }
          }).toJS,
        );
      final tesseract = web.window.getProperty<JSObject>('Tesseract'.toJS);
      final result = await tesseract
          .callMethod<JSPromise<JSObject>>(
            'recognize'.toJS,
            image,
            'eng'.toJS,
            options,
          )
          .toDart
          .timeout(_readTimeout);
      final data = result.getProperty<JSObject>('data'.toJS);
      final text = data.getProperty<JSString>('text'.toJS).toDart;
      final lines = labelLines(text);
      return lines.isEmpty ? const OcrFailed() : OcrRead(lines);
    } on Object {
      _loading = null; // let the next tap retry the download
      return const OcrFailed();
    }
  }

  /// A hidden file input; with [cameraOnly], `capture` makes phones open the
  /// rear camera, else they offer the camera or a saved picture. It is
  /// attached to the page because some mobile browsers do not report a
  /// chosen file from a detached input.
  Future<web.File?> _pickImage({required bool cameraOnly}) {
    final done = Completer<web.File?>();
    final input = web.HTMLInputElement()
      ..type = 'file'
      ..accept = 'image/*'
      ..style.display = 'none';
    if (cameraOnly) input.setAttribute('capture', 'environment');
    void finish(web.File? f) {
      if (!done.isCompleted) done.complete(f);
      input.remove();
    }

    input
      ..addEventListener(
        'change',
        ((web.Event _) => finish(input.files?.item(0))).toJS,
      )
      ..addEventListener('cancel', ((web.Event _) => finish(null)).toJS);
    web.document.body!.append(input);
    input.click();
    return done.future;
  }

  /// Draws the photo onto a canvas at most [maxSidePx] on its long side
  /// (orientation from the photo applied). Falls back to the original file
  /// if the browser cannot decode it here.
  Future<JSObject> _shrink(web.File file, int maxSidePx) async {
    try {
      final bitmap = await web.window.createImageBitmap(file).toDart;
      final scale = math.min(
        1,
        maxSidePx / math.max(bitmap.width, bitmap.height),
      );
      final w = (bitmap.width * scale).round();
      final h = (bitmap.height * scale).round();
      final canvas = web.HTMLCanvasElement()
        ..width = w
        ..height = h;
      (canvas.getContext('2d')! as web.CanvasRenderingContext2D).drawImage(
        bitmap,
        0,
        0,
        w,
        h,
      );
      bitmap.close();
      return canvas;
    } on Object {
      return file;
    }
  }

  Future<void> _loadTesseract() {
    if (web.window.has('Tesseract')) return Future.value();
    final done = Completer<void>();
    final script = web.HTMLScriptElement()
      ..src = _tesseractUrl
      ..crossOrigin = 'anonymous';
    script
      ..addEventListener('load', ((web.Event _) => done.complete()).toJS)
      ..addEventListener(
        'error',
        ((web.Event _) {
          script.remove();
          done.completeError(StateError('OCR load'));
        }).toJS,
      );
    web.document.head!.append(script);
    return done.future;
  }
}
