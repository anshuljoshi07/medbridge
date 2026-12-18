import 'dart:convert';

import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import 'package:serverpod/serverpod.dart';

import '../generated/protocol.dart';
import 'push_sender.dart';

/// Password key holding the Firebase service-account JSON (HUMAN, B0).
const fcmServiceAccountKey = 'fcmServiceAccount';

/// Sends pushes with Firebase Cloud Messaging (HTTP v1). The text is the
/// PHI-free alert line from `AlertService.pushText`; nothing else is sent.
class FcmPushSender implements PushSender {
  /// Creates a sender for [projectId] that gets an authorized HTTP client
  /// from [authClient] (a service-account client in production, a fake in
  /// tests).
  FcmPushSender({required this.projectId, required this.authClient});

  /// A sender from the service-account JSON in the server passwords.
  factory FcmPushSender.fromServiceAccountJson(String json) {
    final map = jsonDecode(json) as Map<String, dynamic>;
    final projectId = map['project_id'] as String?;
    if (projectId == null || projectId.isEmpty) {
      throw const FormatException('Service account JSON has no project_id');
    }
    final credentials = ServiceAccountCredentials.fromJson(map);
    http.Client? cached;
    return FcmPushSender(
      projectId: projectId,
      // The googleapis_auth client refreshes its access token by itself.
      authClient: () async => cached ??= await clientViaServiceAccount(
        credentials,
        const ['https://www.googleapis.com/auth/firebase.messaging'],
      ),
    );
  }

  /// Firebase project id.
  final String projectId;

  /// Returns an HTTP client that adds a valid OAuth token.
  final Future<http.Client> Function() authClient;

  Uri get _endpoint => Uri.https(
    'fcm.googleapis.com',
    '/v1/projects/$projectId/messages:send',
  );

  @override
  Future<void> send(Session session, List<String> userIds, String text) async {
    final ids = [
      for (final id in userIds)
        if (UuidValue.fromString(id) case final u) u,
    ];
    if (ids.isEmpty) return;
    final devices = await PushDevice.db.find(
      session,
      where: (d) => d.userId.inSet(ids.toSet()),
    );
    if (devices.isEmpty) return;
    final client = await authClient();
    var sent = 0;
    for (final device in devices) {
      final response = await client.post(
        _endpoint,
        headers: {'content-type': 'application/json'},
        body: jsonEncode({
          'message': {
            'token': device.token,
            'notification': {'title': 'MedBridge', 'body': text},
          },
        }),
      );
      if (response.statusCode == 200) {
        sent++;
      } else if (_isStale(response)) {
        // The app was uninstalled or the token rotated: stop sending to it.
        await PushDevice.db.deleteRow(session, device);
      } else {
        session.log(
          'FCM send failed: HTTP ${response.statusCode}',
          level: LogLevel.warning,
        );
      }
    }
    session.log('push sent to $sent of ${devices.length} device(s)');
  }

  static bool _isStale(http.Response r) =>
      r.statusCode == 404 ||
      (r.statusCode == 400 && r.body.contains('UNREGISTERED'));
}
