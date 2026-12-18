import 'package:med_ui/med_ui.dart';

/// How a camera step ended, for the screen to word. Stable values, no copy.
enum CameraOutcome { read, cancelled, blocked, failed, noText }

/// Maps a stable [code] from a [CaptureUnavailable]-style result.
CameraOutcome cameraOutcomeFor(String code) =>
    code == 'permission_denied' ? CameraOutcome.blocked : CameraOutcome.failed;

/// The words for an outcome that needs telling; null when there is nothing
/// to say (a read succeeded, or the patient backed out on purpose).
String? cameraMessage(MedL10n l, CameraOutcome o) => switch (o) {
  CameraOutcome.read || CameraOutcome.cancelled => null,
  CameraOutcome.blocked => l.cameraBlocked,
  CameraOutcome.failed => l.cameraFailed,
  CameraOutcome.noText => l.noTextRead,
};
