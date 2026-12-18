import 'dart:async';
import 'dart:io';

import 'package:cunning_document_scanner/cunning_document_scanner.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../device_services.dart';
import 'unavailable_services.dart';

// The only file that imports the camera, ML Kit, scanner, notification and
// Firebase plugins. Compiled for Android and iOS; the browser build gets
// web_services.dart instead (see live_services.dart).

/// Builds the live overrides once, in bootstrap().
Future<List<Override>> liveServiceOverrides() async {
  final reminders = await LocalReminderScheduler.create();
  final push = await FcmPushService.create();
  return [
    docScanProvider.overrideWithValue(const NativeDocScan()),
    bottleCameraProvider.overrideWithValue(SystemCameraBottle()),
    ocrProvider.overrideWithValue(MlKitOcr()),
    barcodeProvider.overrideWithValue(MobileScannerBarcode()),
    reminderSchedulerProvider.overrideWithValue(reminders),
    pushProvider.overrideWithValue(push),
  ];
}

Future<void> _deleteQuietly(CapturedImage image) async {
  try {
    await File(image.path).delete();
  } on FileSystemException {
    // Already gone (the OS may clear its cache first): nothing to keep.
  }
}

/// The OS document scanner: ML Kit's on Android, VisionKit on iOS.
class NativeDocScan implements DocScanService {
  const NativeDocScan();

  @override
  bool get isAvailable => true;

  @override
  Future<CaptureResult> scanPages() async {
    try {
      final result = await CunningDocumentScanner.scanDocuments(
        noOfPages: 20,
      );
      if (result == null || result.images.isEmpty) {
        return const CaptureCancelled();
      }
      return Captured([for (final p in result.images) CapturedImage(p)]);
    } on CunningDocumentScannerException catch (e) {
      return CaptureUnavailable(
        e.code == 'permission_denied' ? 'permission_denied' : 'failed',
      );
    } on PlatformException {
      return const CaptureUnavailable('failed');
    }
  }

  @override
  Future<void> discard(CapturedImage image) => _deleteQuietly(image);
}

/// The system camera UI, one photo per call. It needs no CAMERA permission
/// of its own and no custom viewfinder.
class SystemCameraBottle implements BottleCameraService {
  final _picker = ImagePicker();

  @override
  bool get isAvailable => true;

  @override
  Future<CaptureResult> takePhoto() async {
    try {
      final file = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 2000,
        imageQuality: 90,
      );
      if (file == null) return const CaptureCancelled();
      return Captured([CapturedImage(file.path)]);
    } on PlatformException catch (e) {
      return CaptureUnavailable(
        e.code == 'camera_access_denied' ? 'permission_denied' : 'no_camera',
      );
    }
  }

  @override
  Future<void> discard(CapturedImage image) => _deleteQuietly(image);
}

/// ML Kit Latin-script text recognition, on the device.
class MlKitOcr implements OcrService {
  final _recognizer = TextRecognizer();

  @override
  Future<OcrResult> read(CapturedImage image) async {
    try {
      final text = await _recognizer.processImage(
        InputImage.fromFilePath(image.path),
      );
      final lines = [for (final b in text.blocks) ...b.lines]
        ..sort((a, b) {
          final dy = a.boundingBox.top.compareTo(b.boundingBox.top);
          return dy != 0
              ? dy
              : a.boundingBox.left.compareTo(b.boundingBox.left);
        });
      return OcrText([
        for (final l in lines)
          if (l.text.trim().isNotEmpty) l.text.trim(),
      ]);
    } on PlatformException {
      return const OcrFailed('failed');
    }
  }
}

/// Barcodes from a still photo (mobile_scanner's image analysis).
class MobileScannerBarcode implements BarcodeService {
  final _controller = MobileScannerController(autoStart: false);

  @override
  Future<BarcodeResult> read(CapturedImage image) async {
    try {
      final capture = await _controller.analyzeImage(
        image.path,
        formats: const [
          BarcodeFormat.upcA,
          BarcodeFormat.ean13,
          BarcodeFormat.dataMatrix,
        ],
      );
      final raw = capture?.barcodes
          .map((b) => b.rawValue)
          .whereType<String>()
          .firstOrNull;
      return raw == null ? const BarcodeNone() : BarcodeFound(raw);
    } on MobileScannerException {
      return const BarcodeFailed('failed');
    } on PlatformException {
      return const BarcodeFailed('failed');
    }
  }
}

/// Dose reminders through the OS notification scheduler, in the device's
/// own time zone so a reminder at 08:00 stays at 08:00 across DST.
class LocalReminderScheduler implements ReminderScheduler {
  LocalReminderScheduler._(this._plugin);
  final FlutterLocalNotificationsPlugin _plugin;

  static const _channel = AndroidNotificationDetails(
    'dose_reminders',
    'Dose reminders',
    channelDescription: 'When a medicine is due',
    importance: Importance.high,
    priority: Priority.high,
  );

  static Future<LocalReminderScheduler> create() async {
    tzdata.initializeTimeZones();
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
    } on Object catch (e) {
      // Unknown zone name: fall back to UTC instants, which still fire at
      // the right moment; only DST shifts are lost.
      debugPrint('Time zone lookup failed: $e');
    }
    final plugin = FlutterLocalNotificationsPlugin();
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    return LocalReminderScheduler._(plugin);
  }

  Future<bool> _permitted() async {
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      return await android.requestNotificationsPermission() ?? false;
    }
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null) {
      return await ios.requestPermissions(alert: true, sound: true) ?? false;
    }
    return false;
  }

  @override
  Future<ReminderSyncResult> replaceAll(List<Reminder> reminders) async {
    await _plugin.cancelAll();
    if (reminders.isEmpty) return const RemindersScheduled(0);
    if (!await _permitted()) {
      return const RemindersBlocked('permission_denied');
    }
    for (final r in reminders) {
      await _plugin.zonedSchedule(
        id: r.id,
        title: r.title,
        body: r.body,
        scheduledDate: tz.TZDateTime.from(r.atUtc, tz.local),
        notificationDetails: const NotificationDetails(
          android: _channel,
          iOS: DarwinNotificationDetails(),
        ),
        // Inexact needs no exact-alarm permission; a few minutes' drift is
        // fine for a dose window of two hours (A8.3 missedWindowMin).
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
    return RemindersScheduled(reminders.length);
  }

  @override
  Future<void> clear() => _plugin.cancelAll();
}

/// FCM. Off unless the build passes the Firebase project's public client
/// settings as --dart-define values (see deploy/README.md).
class FcmPushService implements PushService {
  FcmPushService._(this._messaging);
  final FirebaseMessaging _messaging;

  static const _apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const _appId = String.fromEnvironment('FIREBASE_APP_ID');
  static const _senderId = String.fromEnvironment('FIREBASE_SENDER_ID');
  static const _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');

  static Future<PushService> create() async {
    if ([_apiKey, _appId, _senderId, _projectId].any((v) => v.isEmpty)) {
      return const NoPush('not_configured');
    }
    try {
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: _apiKey,
          appId: _appId,
          messagingSenderId: _senderId,
          projectId: _projectId,
        ),
      );
      return FcmPushService._(FirebaseMessaging.instance);
    } on FirebaseException catch (e) {
      debugPrint('Firebase init failed: ${e.code}');
      return const NoPush('init_failed');
    }
  }

  String get _platform => Platform.isIOS ? 'ios' : 'android';

  @override
  Future<PushTokenResult> token() async {
    try {
      final settings = await _messaging.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        return const PushUnavailable('permission_denied');
      }
      // The server sends through the HTTP v1 `token` field, which takes a
      // registration token, not the installation ID that register() gives.
      // ignore: deprecated_member_use
      final t = await _messaging.getToken();
      return t == null
          ? const PushUnavailable('no_token')
          : PushToken(t, _platform);
    } on FirebaseException catch (e) {
      return PushUnavailable(e.code);
    }
  }

  @override
  // Same reason as getToken above.
  // ignore: deprecated_member_use
  Stream<String> get tokenRefreshes => _messaging.onTokenRefresh;
}
