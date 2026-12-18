import '../device_services.dart';

// Stand-ins for a platform without the capability (the browser build, or a
// phone build with push not configured). Each answers with its typed
// "unavailable" outcome so screens fall back to typing and pasting.

class NoDocScan implements DocScanService {
  const NoDocScan();
  @override
  bool get isAvailable => false;
  @override
  Future<CaptureResult> scanPages() async =>
      const CaptureUnavailable('no_camera');
  @override
  Future<void> discard(CapturedImage image) async {}
}

class NoBottleCamera implements BottleCameraService {
  const NoBottleCamera();
  @override
  bool get isAvailable => false;
  @override
  Future<CaptureResult> takePhoto() async =>
      const CaptureUnavailable('no_camera');
  @override
  Future<void> discard(CapturedImage image) async {}
}

class NoOcr implements OcrService {
  const NoOcr();
  @override
  Future<OcrResult> read(CapturedImage image) async =>
      const OcrFailed('unsupported');
}

class NoBarcode implements BarcodeService {
  const NoBarcode();
  @override
  Future<BarcodeResult> read(CapturedImage image) async => const BarcodeNone();
}

class NoReminders implements ReminderScheduler {
  const NoReminders();
  @override
  Future<ReminderSyncResult> replaceAll(List<Reminder> reminders) async =>
      const RemindersBlocked('unsupported');
  @override
  Future<void> clear() async {}
}

class NoPush implements PushService {
  const NoPush(this.code);
  final String code;
  @override
  Future<PushTokenResult> token() async => PushUnavailable(code);
  @override
  Stream<String> get tokenRefreshes => const Stream.empty();
}
