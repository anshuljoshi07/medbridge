import 'package:serverpod/serverpod.dart';

import '../core/access.dart';
import '../generated/protocol.dart';

/// Push-notification registration for the signed-in user's phone (F7).
class PushEndpoint extends Endpoint {
  @override
  bool get requireLogin => true;

  /// Platforms a token may come from.
  static const platforms = {'android', 'ios', 'web'};

  /// Remembers [token] for the caller. A token moves to the newest user who
  /// registers it (a shared phone after a sign-out and sign-in).
  Future<void> register(Session session, String token, String platform) async {
    final userId = callerId(session);
    final t = token.trim();
    if (t.isEmpty || t.length > 4096 || !platforms.contains(platform)) {
      throw AccessDeniedException(message: 'Not a valid push token.');
    }
    await session.db.transaction((tx) async {
      final existing = await PushDevice.db.findFirstRow(
        session,
        where: (d) => d.token.equals(t),
        transaction: tx,
      );
      final row = PushDevice(
        userId: userId,
        token: t,
        platform: platform,
        updatedAt: DateTime.now().toUtc(),
      );
      if (existing == null) {
        await PushDevice.db.insertRow(session, row, transaction: tx);
      } else {
        await PushDevice.db.updateRow(
          session,
          row.copyWith(id: existing.id),
          transaction: tx,
        );
      }
    });
  }

  /// Forgets [token] if it belongs to the caller (sign-out on this phone).
  Future<void> unregister(Session session, String token) async {
    final userId = callerId(session);
    await PushDevice.db.deleteWhere(
      session,
      where: (d) => d.token.equals(token.trim()) & d.userId.equals(userId),
    );
  }
}
