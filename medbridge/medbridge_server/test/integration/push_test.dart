import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:medbridge_server/src/generated/protocol.dart';
import 'package:medbridge_server/src/services/alert_service.dart';
import 'package:medbridge_server/src/services/fcm_push_sender.dart';
import 'package:test/test.dart';

import 'support/scenario.dart';
import 'test_tools/serverpod_test_tools.dart';

void main() {
  withServerpod('Push devices and FCM (F7)', (sb, endpoints) {
    final session = sb.build();

    test('register, re-register on another account, unregister', () async {
      final a = await createUser(session, {});
      final b = await createUser(session, {});
      await endpoints.push.register(as(sb, a), 'tok-1', 'android');
      await endpoints.push.register(as(sb, a), 'tok-1', 'android');
      expect(await PushDevice.db.count(session), 1);

      // Same phone, someone else signs in: the token moves to them.
      await endpoints.push.register(as(sb, b), 'tok-1', 'android');
      final row = (await PushDevice.db.find(session)).single;
      expect(row.userId, b);

      // A cannot remove B's device; B can.
      await endpoints.push.unregister(as(sb, a), 'tok-1');
      expect(await PushDevice.db.count(session), 1);
      await endpoints.push.unregister(as(sb, b), 'tok-1');
      expect(await PushDevice.db.count(session), 0);
    });

    test('bad tokens and platforms are refused', () async {
      final a = await createUser(session, {});
      await expectLater(
        endpoints.push.register(as(sb, a), '  ', 'android'),
        throwsA(isA<AccessDeniedException>()),
      );
      await expectLater(
        endpoints.push.register(as(sb, a), 'tok', 'fax'),
        throwsA(isA<AccessDeniedException>()),
      );
    });

    test('FCM gets only the PHI-free text; stale tokens are dropped', () async {
      final user = await createUser(session, {});
      await endpoints.push.register(as(sb, user), 'live', 'android');
      await endpoints.push.register(as(sb, user), 'gone', 'ios');
      final bodies = <Map<String, dynamic>>[];
      final fake = MockClient((req) async {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        bodies.add(body);
        final token = (body['message'] as Map)['token'];
        return token == 'gone'
            ? http.Response('{"error":{"status":"NOT_FOUND"}}', 404)
            : http.Response('{"name":"projects/p/messages/1"}', 200);
      });
      final sender = FcmPushSender(
        projectId: 'demo-project',
        authClient: () async => fake,
      );
      final text = AlertService.pushText('R.');
      await sender.send(session, [user.toString()], text);

      expect(bodies, hasLength(2));
      for (final b in bodies) {
        final note = (b['message'] as Map)['notification'] as Map;
        expect(note, {'title': 'MedBridge', 'body': text});
      }
      final left = await PushDevice.db.find(session);
      expect(left.map((d) => d.token), ['live']);
    });

    test('a service account without project_id is refused', () {
      expect(
        () =>
            FcmPushSender.fromServiceAccountJson('{"type":"service_account"}'),
        throwsFormatException,
      );
    });
  });
}
