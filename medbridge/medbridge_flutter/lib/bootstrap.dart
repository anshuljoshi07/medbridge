import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:medbridge_client/medbridge_client.dart';
import 'package:serverpod_auth_idp_flutter/serverpod_auth_idp_flutter.dart';
import 'package:serverpod_flutter/serverpod_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/app_settings.dart';
import 'core/browser_demo.dart';
import 'core/providers.dart';
import 'core/services/live/live_services.dart';
import 'data/local/local_store.dart';
import 'data/local/open_local_store.dart';

/// Composition root: error net first, settings before first paint, real
/// infrastructure injected once via provider overrides.
Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Uncaught: $error\n$stack');
    return true;
  };

  final prefs = await SharedPreferences.getInstance();
  final settings = await AppSettings.load(prefs);

  // The GitHub Pages build has no server: an in-browser stand-in answers
  // every call with synthetic data (see core/browser_demo.dart).
  final (client, demoServer) = kBrowserDemo
      ? await createBrowserDemoClient()
      : (await _serverClient(), null);
  await client.auth.initialize();
  if (kGoogleSignIn && !kBrowserDemo) {
    try {
      await client.auth.initializeGoogleSignIn(
        redirectUri: kIsWeb ? googleRedirectUri : null,
      );
    } on Object catch (e) {
      // Email codes still work; the Google button simply won't sign in.
      debugPrint('Google sign-in setup failed: $e');
    }
  }

  // Camera, scanner, OCR, reminders and push: the one live set for this
  // platform (stand-ins in the browser).
  final devices = await liveServiceOverrides();

  // The phone's encrypted store (A9.3): saved copies and unsent writes.
  final store = await openLocalStore();

  // Licenses for the bundled font.
  LicenseRegistry.addLicense(() async* {
    final text = await rootBundle.loadString(
      'packages/med_ui/assets/fonts/OFL.txt',
    );
    yield LicenseEntryWithLineBreaks(['AtkinsonHyperlegible'], text);
  });

  runApp(
    ProviderScope(
      // No silent automatic retries: a failed load shows its plain-language
      // error and "Try again" instead of an endless loading state.
      retry: (_, _) => null,
      overrides: [
        clientProvider.overrideWithValue(client),
        demoServerProvider.overrideWithValue(demoServer),
        prefsProvider.overrideWithValue(prefs),
        initialSettingsProvider.overrideWithValue(settings),
        localStoreProvider.overrideWithValue(store),
        ...devices,
      ],
      child: const MedBridgeApp(),
    ),
  );
}

/// The real client, talking to the MedBridge server.
Future<Client> _serverClient() async => Client(await getServerUrl())
  ..connectivityMonitor = FlutterConnectivityMonitor()
  ..authSessionManager = FlutterAuthSessionManager();
