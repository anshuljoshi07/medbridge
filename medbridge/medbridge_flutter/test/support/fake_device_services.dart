import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:medbridge/core/services/device_services.dart';
import 'package:medbridge/data/local/local_store.dart';
import 'package:medbridge/data/local/memory_store.dart';

// Hand-written fakes for every device service. Each can be told to fail,
// so the screens' unhappy paths are tested as hard as the happy ones.

class FakeDocScan implements DocScanService {
  FakeDocScan({this.next = const CaptureCancelled(), this.isAvailable = true});
  CaptureResult next;
  @override
  final bool isAvailable;
  final discarded = <String>[];

  @override
  Future<CaptureResult> scanPages() async => next;

  @override
  Future<void> discard(CapturedImage image) async => discarded.add(image.path);
}

class FakeBottleCamera implements BottleCameraService {
  FakeBottleCamera({List<CaptureResult>? shots, this.isAvailable = true})
    : shots = [...?shots];
  final List<CaptureResult> shots;
  @override
  final bool isAvailable;
  final discarded = <String>[];

  @override
  Future<CaptureResult> takePhoto() async =>
      shots.isEmpty ? const CaptureCancelled() : shots.removeAt(0);

  @override
  Future<void> discard(CapturedImage image) async => discarded.add(image.path);
}

/// Returns the text registered for each image path; unknown paths read as
/// a failure.
class FakeOcr implements OcrService {
  FakeOcr([Map<String, List<String>>? text]) : text = text ?? {};
  final Map<String, List<String>> text;

  @override
  Future<OcrResult> read(CapturedImage image) async {
    final lines = text[image.path];
    return lines == null ? const OcrFailed('failed') : OcrText(lines);
  }
}

class FakeBarcode implements BarcodeService {
  FakeBarcode([this.codes = const {}]);
  final Map<String, String> codes;
  int reads = 0;

  @override
  Future<BarcodeResult> read(CapturedImage image) async {
    reads++;
    final raw = codes[image.path];
    return raw == null ? const BarcodeNone() : BarcodeFound(raw);
  }
}

class FakeReminders implements ReminderScheduler {
  FakeReminders({this.blocked = false});
  bool blocked;
  List<Reminder> pending = [];
  int syncs = 0;
  bool cleared = false;

  @override
  Future<ReminderSyncResult> replaceAll(List<Reminder> reminders) async {
    syncs++;
    pending = [];
    if (blocked && reminders.isNotEmpty) {
      return const RemindersBlocked('permission_denied');
    }
    pending = [...reminders];
    return RemindersScheduled(reminders.length);
  }

  @override
  Future<void> clear() async {
    cleared = true;
    pending = [];
  }
}

class FakePush implements PushService {
  FakePush({this.result = const PushUnavailable('not_configured')});
  PushTokenResult result;
  final refreshes = StreamController<String>.broadcast();

  @override
  Future<PushTokenResult> token() async => result;

  @override
  Stream<String> get tokenRefreshes => refreshes.stream;
}

/// One set of fakes plus the overrides that install them.
class FakeDevices {
  FakeDevices({
    FakeDocScan? docScan,
    FakeBottleCamera? camera,
    FakeOcr? ocr,
    FakeBarcode? barcode,
    FakeReminders? reminders,
    FakePush? push,
  }) : docScan = docScan ?? FakeDocScan(isAvailable: false),
       camera = camera ?? FakeBottleCamera(isAvailable: false),
       ocr = ocr ?? FakeOcr(),
       barcode = barcode ?? FakeBarcode(),
       reminders = reminders ?? FakeReminders(),
       push = push ?? FakePush();

  final FakeDocScan docScan;
  final FakeBottleCamera camera;
  final FakeOcr ocr;
  final FakeBarcode barcode;
  final FakeReminders reminders;
  final FakePush push;

  /// The phone's store, in memory.
  final MemoryLocalStore store = MemoryLocalStore();

  List<Override> get overrides => [
    docScanProvider.overrideWithValue(docScan),
    bottleCameraProvider.overrideWithValue(camera),
    ocrProvider.overrideWithValue(ocr),
    barcodeProvider.overrideWithValue(barcode),
    reminderSchedulerProvider.overrideWithValue(reminders),
    pushProvider.overrideWithValue(push),
    localStoreProvider.overrideWithValue(store),
  ];
}
