import 'dart:io';

import 'package:serverpod_cloud_storage/serverpod_cloud_storage.dart';

import 'src/cache_busting.dart';
import 'src/pod_setup.dart';
import 'src/seed/seeder.dart';
import 'src/services/alert_service.dart';
import 'src/services/fcm_push_sender.dart';
import 'src/generated/serverpod.dart';
import 'src/web/routes/app_config_route.dart';

/// The starting point of the Serverpod server.
void run(List<String> args) async {
  final pod = createPod(args);

  // Serve all files in the web/static relative directory under /web.
  // These are used by the default web page.
  pod.webServer.addRoute(
    StaticRoute.withCacheBusting(cacheBustingConfig),
    cacheBustingConfig.mountPrefix,
  );

  // Setup the app config route.
  // We build this configuration based on the servers api url and serve it to
  // the flutter app.
  pod.webServer.addRoute(
    AppConfigRoute(apiConfig: pod.config.apiServer),
    '/assets/assets/config.json',
  );

  // Checks if the flutter web app has been built and serves it if it has.
  final appDir = Directory(Uri(path: 'web/app').toFilePath());
  if (appDir.existsSync()) {
    // Serve the flutter web app under /.
    pod.webServer.addRoute(
      FlutterRoute(
        appDir,
        // If building the Flutter app with WASM, set the below parameter to
        // true and add the --wasm flag to the flutter build command.
        enableWasmHeaders: false,
      ),
      '/',
    );
  } else {
    // If the flutter web app has not been built, serve the build app page.
    final defaultRoute = StaticRoute.file(
      File(
        Uri(path: 'web/pages/build_flutter_app.html').toFilePath(),
      ),
    );

    pod.webServer.addMiddleware(
      FallbackMiddleware(
        fallback: defaultRoute,
        on: (response) => response.statusCode == 404,
      ).call,
      '/',
    );

    pod.webServer.addRoute(
      defaultRoute,
      '/**',
    );
  }

  // Configure cloud storage.
  // This setup works with Serverpod Cloud without extra configuration.
  // If you want to use a custom provider for cloud storage, replace these
  // with your preferred provider.
  pod.addCloudStorage(
    await ServerpodCloudProvider.private(
      fallback: () => DatabaseCloudStorage('private'),
    ),
  );
  pod.addCloudStorage(
    await ServerpodCloudProvider.public(
      fallback: () => DatabaseCloudStorage('public'),
    ),
  );

  // Push: FCM once its service account is configured, else log only.
  final fcm = pod.getPassword(fcmServiceAccountKey);
  if (fcm != null && fcm.trim().isNotEmpty) {
    AlertService.sender = FcmPushSender.fromServiceAccountJson(fcm);
  }

  // Start the server.
  await pod.start();

  // Hosted demo: load the synthetic demo data on startup (idempotent), so
  // a fresh database needs no manual seeding. Off unless explicitly set.
  if (Platform.environment['MEDBRIDGE_DEMO_SEED'] == 'true') {
    final session = await pod.createSession(enableLogging: false);
    try {
      await seed(session, withScans: true);
      stdout.writeln('Demo data loaded (synthetic).');
    } finally {
      await session.close();
    }
  }

  // Caregiver alerts: mark missed doses and evaluate triggers every 15 min.
  await pod.futureCalls.cancel('alert-dispatcher');
  await pod.futureCalls
      .callRecurring(identifier: 'alert-dispatcher')
      .every(const Duration(minutes: 15))
      .alertDispatcher
      .dispatch();
}
