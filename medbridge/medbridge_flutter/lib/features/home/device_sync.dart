import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:med_ui/med_ui.dart';
import 'package:medbridge_client/medbridge_client.dart' show ScheduleView;

import '../../core/app_settings.dart';
import '../../core/providers.dart';
import '../../core/services/device_services.dart';
import '../../data/app_data.dart';
import '../../data/local/local_store.dart';
import '../../data/med_repository.dart';
import '../today/today_model.dart';

/// The last reminder sync, so Today can say when reminders are blocked.
class ReminderStatusNotifier extends Notifier<ReminderSyncResult?> {
  @override
  ReminderSyncResult? build() => null;
  void set(ReminderSyncResult r) => state = r;
}

final reminderStatusProvider =
    NotifierProvider<ReminderStatusNotifier, ReminderSyncResult?>(
      ReminderStatusNotifier.new,
    );

/// Keeps this phone's dose reminders and push registration in step with the
/// signed-in account. The server's schedule stays the source of truth: each
/// sync replaces every pending reminder.
class DeviceSync {
  DeviceSync(this._ref);
  final Ref _ref;
  StreamSubscription<String>? _refreshes;
  String? _token;

  /// Schedules reminders for the patient's own doses. A caregiver viewing
  /// someone else's plan gets none on this phone.
  Future<ReminderSyncResult> syncReminders(
    List<ScheduleView> views, {
    required bool ownPlan,
  }) async {
    final lang = _ref.read(settingsProvider).lang?.name ?? 'en';
    final l = lookupMedL10n(Locale(lang));
    final reminders = ownPlan
        ? remindersFor(
            views,
            nowUtc: _ref.read(clockProvider).now().toUtc(),
            utcOffsetMin: deviceUtcOffsetMin(),
            title: l.reminderTitle,
            body: l.reminderBody,
          )
        : const <Reminder>[];
    final result = await _ref
        .read(reminderSchedulerProvider)
        .replaceAll(reminders);
    _ref.read(reminderStatusProvider.notifier).set(result);
    return result;
  }

  /// Registers this phone for care-team alerts, and again whenever FCM
  /// rotates the token.
  Future<PushTokenResult> registerPush() async {
    final push = _ref.read(pushProvider);
    final result = await push.token();
    if (result case PushToken(:final token, :final platform)) {
      _token = token;
      await _ref.read(repositoryProvider).registerPush(token, platform);
      _refreshes ??= push.tokenRefreshes.listen((next) {
        _token = next;
        unawaited(
          _ref
              .read(repositoryProvider)
              .registerPush(next, platform)
              .catchError((Object e) => debugPrint('Push re-register: $e')),
        );
      });
    }
    return result;
  }

  /// Signing out stops reminders and alerts on this phone first, then ends
  /// the session (the unregister call needs it).
  Future<void> signOut() async {
    await _ref.read(reminderSchedulerProvider).clear();
    final token = _token;
    if (token != null) {
      try {
        await _ref.read(repositoryProvider).unregisterPush(token);
      } on Exception catch (e) {
        debugPrint('Push unregister failed: $e');
      }
    }
    _token = null;
    await _refreshes?.cancel();
    _refreshes = null;
    // Last chance to send writes saved offline, then remove this person's
    // data from the phone before the next person signs in.
    try {
      await _ref.read(syncServiceProvider).flush();
    } on Object catch (e) {
      debugPrint('Outbox flush at sign-out failed: ${e.runtimeType}');
    }
    await _ref.read(localStoreProvider).wipe();
    await _ref.read(repositoryProvider).signOut();
  }

  Future<void> dispose() async => _refreshes?.cancel();
}

final deviceSyncProvider = Provider<DeviceSync>((ref) {
  final sync = DeviceSync(ref);
  ref.onDispose(() => unawaited(sync.dispose()));
  return sync;
});
