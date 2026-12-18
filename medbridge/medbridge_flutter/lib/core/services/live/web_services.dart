import 'package:flutter_riverpod/misc.dart' show Override;

import '../device_services.dart';
import 'unavailable_services.dart';

/// The browser build: no camera pipeline, no local reminders, no push. The
/// screens offer typing, pasting and the synthetic samples instead.
Future<List<Override>> liveServiceOverrides() async => [
  docScanProvider.overrideWithValue(const NoDocScan()),
  bottleCameraProvider.overrideWithValue(const NoBottleCamera()),
  ocrProvider.overrideWithValue(const NoOcr()),
  barcodeProvider.overrideWithValue(const NoBarcode()),
  reminderSchedulerProvider.overrideWithValue(const NoReminders()),
  pushProvider.overrideWithValue(const NoPush('unsupported')),
];
