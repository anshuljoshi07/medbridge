import 'dart:convert';

import 'package:clock/clock.dart';

import 'package:med_core/med_core.dart' as core;
import 'package:medbridge_client/medbridge_client.dart';

import '../../core/providers.dart';
import '../../core/services/device_services.dart';

/// One due dose on today's schedule.
class DueDose {
  const DueDose({
    required this.schedule,
    required this.item,
    required this.slot,
    required this.dueUtc,
    this.state,
  });

  final DoseSchedule schedule;
  final PlanItemRow item;
  final core.DoseSlot slot;
  final DateTime dueUtc;
  final DoseState? state;

  String get key => '${schedule.id}@${dueUtc.toIso8601String()}';
}

/// Pure derivation of today's doses from schedules + logged events, with
/// optimistic [pending] states overlaid.
List<DueDose> todaysDoses(
  List<ScheduleView> views,
  Map<String, DoseState> pending, {
  DateTime? nowLocal,
}) {
  final today = nowLocal ?? clock.now();
  final offset = deviceUtcOffsetMin();
  final out = <DueDose>[];
  for (final v in views) {
    if (!v.schedule.active || v.schedule.prn) continue;
    final slots = [
      for (final n in (jsonDecode(v.schedule.slotsJson) as List))
        core.DoseSlot.values.firstWhere((s) => s.name == n),
    ];
    final due = core.dueTimesUtc(slots, today, offset);
    for (var i = 0; i < slots.length; i++) {
      final logged = v.events
          .where((e) => e.dueAt.isAtSameMomentAs(due[i]))
          .firstOrNull;
      final d = DueDose(
        schedule: v.schedule,
        item: v.item,
        slot: slots[i],
        dueUtc: due[i],
      );
      out.add(
        DueDose(
          schedule: d.schedule,
          item: d.item,
          slot: d.slot,
          dueUtc: d.dueUtc,
          state: pending[d.key] ?? logged?.state,
        ),
      );
    }
  }
  return out..sort((a, b) => a.dueUtc.compareTo(b.dueUtc));
}

/// The most reminders kept pending at once (iOS keeps only 64).
const maxPendingReminders = 60;

/// Local reminders for the doses due in the next [days] days after [nowUtc]:
/// one per due moment (several medicines at 08:00 share one), skipping doses
/// already logged. The text is generic, never a drug name (A11). Pure, so
/// the schedule-to-reminder mapping is tested without a device.
List<Reminder> remindersFor(
  List<ScheduleView> views, {
  required DateTime nowUtc,
  required int utcOffsetMin,
  required String title,
  required String body,
  int days = 2,
}) {
  final due = <DateTime>{};
  final localToday = nowUtc.add(Duration(minutes: utcOffsetMin));
  for (final v in views) {
    if (!v.schedule.active || v.schedule.prn) continue;
    final slots = [
      for (final n in (jsonDecode(v.schedule.slotsJson) as List))
        core.DoseSlot.values.firstWhere((s) => s.name == n),
    ];
    for (var d = 0; d < days; d++) {
      final day = DateTime(
        localToday.year,
        localToday.month,
        localToday.day + d,
      );
      for (final t in core.dueTimesUtc(slots, day, utcOffsetMin)) {
        final logged = v.events.any((e) => e.dueAt.isAtSameMomentAs(t));
        // A held medicine gets no reminder until it resumes (A8).
        final held = v.schedule.suspendedUntil?.isAfter(t) ?? false;
        if (t.isAfter(nowUtc) && !logged && !held) due.add(t);
      }
    }
  }
  final sorted = due.toList()..sort();
  return [
    for (final t in sorted.take(maxPendingReminders))
      Reminder(
        // Minutes since the epoch: stable for the same moment, so a resync
        // replaces rather than duplicates.
        id: (t.millisecondsSinceEpoch ~/ 60000) & 0x7fffffff,
        atUtc: t,
        title: title,
        body: body,
      ),
  ];
}
