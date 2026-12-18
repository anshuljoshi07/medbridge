import 'package:flutter_riverpod/flutter_riverpod.dart';

// Device capabilities the app cannot exercise inside `flutter test`: the
// camera, the document scanner, on-device text and barcode reading, local
// reminders and push. Each is an interface over value types with a typed
// outcome; the one live implementation per platform is wired in bootstrap(),
// and tests install the hand-written fakes in test/support.

/// A photo written to a temporary file for one read. Callers hand it back to
/// the service that made it (`discard`) as soon as the text is read: images
/// are never kept (A11).
final class CapturedImage {
  const CapturedImage(this.path);
  final String path;
}

/// The outcome of asking the user for photos.
sealed class CaptureResult {
  const CaptureResult();
}

final class Captured extends CaptureResult {
  const Captured(this.images);
  final List<CapturedImage> images;
}

/// The user backed out of the camera or scanner.
final class CaptureCancelled extends CaptureResult {
  const CaptureCancelled();
}

/// No camera here, or permission was refused. [code] is stable
/// (`no_camera`, `permission_denied`, `failed`); the screen picks the words.
final class CaptureUnavailable extends CaptureResult {
  const CaptureUnavailable(this.code);
  final String code;
}

/// Native document scanner for the after-visit summary pages (F2).
abstract interface class DocScanService {
  /// Whether this device has a scanner at all; when false the screen offers
  /// typing and pasting only.
  bool get isAvailable;

  /// Opens the scanner; edge detection and cropping happen in the OS UI.
  Future<CaptureResult> scanPages();

  Future<void> discard(CapturedImage image);
}

/// One still photo of a bottle label per call (F3). Several calls while the
/// patient turns the bottle give the multi-frame read A7.2 expects.
abstract interface class BottleCameraService {
  bool get isAvailable;
  Future<CaptureResult> takePhoto();
  Future<void> discard(CapturedImage image);
}

/// Text read from one image.
sealed class OcrResult {
  const OcrResult();
}

/// Lines in reading order (top to bottom, then left to right).
final class OcrText extends OcrResult {
  const OcrText(this.lines);
  final List<String> lines;
}

final class OcrFailed extends OcrResult {
  const OcrFailed(this.code);
  final String code;
}

/// On-device text recognition (ML Kit). Nothing leaves the phone.
abstract interface class OcrService {
  Future<OcrResult> read(CapturedImage image);
}

sealed class BarcodeResult {
  const BarcodeResult();
}

/// The raw digits of a UPC-A / GS1 code. Turning them into NDCs is pure
/// med_core work (A6.2), not the scanner's.
final class BarcodeFound extends BarcodeResult {
  const BarcodeFound(this.raw);
  final String raw;
}

final class BarcodeNone extends BarcodeResult {
  const BarcodeNone();
}

final class BarcodeFailed extends BarcodeResult {
  const BarcodeFailed(this.code);
  final String code;
}

/// Reads a barcode from a photo already taken for OCR (the fast path).
abstract interface class BarcodeService {
  Future<BarcodeResult> read(CapturedImage image);
}

/// One local reminder. [title] and [body] carry no PHI: no drug names, no
/// doses (A11). [id] is stable for the same dose so a resync replaces it.
final class Reminder {
  const Reminder({
    required this.id,
    required this.atUtc,
    required this.title,
    required this.body,
    this.route,
  });

  final int id;
  final DateTime atUtc;
  final String title;
  final String body;

  /// Where tapping it should land, e.g. `/today`.
  final String? route;
}

sealed class ReminderSyncResult {
  const ReminderSyncResult();
}

final class RemindersScheduled extends ReminderSyncResult {
  const RemindersScheduled(this.count);
  final int count;
}

/// The patient turned notifications off, or this platform has none.
final class RemindersBlocked extends ReminderSyncResult {
  const RemindersBlocked(this.code);
  final String code;
}

/// Local dose reminders (flutter_local_notifications + timezone).
abstract interface class ReminderScheduler {
  /// Replaces every pending reminder with [reminders]: the schedule on the
  /// server is the source of truth, so a resync is a full replace.
  Future<ReminderSyncResult> replaceAll(List<Reminder> reminders);

  /// Called when the patient signs out.
  Future<void> clear();
}

sealed class PushTokenResult {
  const PushTokenResult();
}

final class PushToken extends PushTokenResult {
  const PushToken(this.token, this.platform);
  final String token;

  /// `android`, `ios` or `web`, as the server's push endpoint expects.
  final String platform;
}

final class PushUnavailable extends PushTokenResult {
  const PushUnavailable(this.code);
  final String code;
}

/// Firebase Cloud Messaging. Care-team alerts arrive this way; the text is
/// generic, with no PHI (A11).
abstract interface class PushService {
  Future<PushTokenResult> token();

  /// New tokens after FCM rotates one; each must be registered again.
  Stream<String> get tokenRefreshes;
}

// The provider is the DI: each throws until bootstrap() (or a test)
// overrides it, so a forgotten wiring fails loudly.

final docScanProvider = Provider<DocScanService>(
  (ref) => throw UnimplementedError('override docScanProvider in bootstrap'),
);

final bottleCameraProvider = Provider<BottleCameraService>(
  (ref) => throw UnimplementedError('override bottleCameraProvider'),
);

final ocrProvider = Provider<OcrService>(
  (ref) => throw UnimplementedError('override ocrProvider in bootstrap'),
);

final barcodeProvider = Provider<BarcodeService>(
  (ref) => throw UnimplementedError('override barcodeProvider in bootstrap'),
);

final reminderSchedulerProvider = Provider<ReminderScheduler>(
  (ref) => throw UnimplementedError('override reminderSchedulerProvider'),
);

final pushProvider = Provider<PushService>(
  (ref) => throw UnimplementedError('override pushProvider in bootstrap'),
);
