/// Picks the live device services for the platform being built: the
/// plugin-backed set on Android and iOS, the stand-ins in the browser.
library;

export 'web_services.dart' if (dart.library.io) 'native_services.dart';
