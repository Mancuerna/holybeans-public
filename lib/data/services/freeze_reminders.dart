import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:holybeans/data/services/reminder_id.dart';
import 'package:holybeans/domain/freeze_reminder.dart';
import 'package:timezone/timezone.dart' as tz;

typedef FreezeNotice = ({FreezeTarget target, String title, String body});

abstract interface class FreezeReminders {
  Future<void> reconcileFreeze(List<FreezeNotice> wanted);
  Future<bool> requestPermission();
}

class AndroidFreezeReminders {
  AndroidFreezeReminders(this.plugin);
  final FlutterLocalNotificationsPlugin plugin;

  Future<void> reconcile(List<FreezeNotice> wanted) async {
    final pending = {
      for (final p in await plugin.pendingNotificationRequests())
        if (p.id < 0 && parseFreezePayload(p.payload) != null) p.id: p,
    };
    final active = {
      for (final p in await plugin.getActiveNotifications())
        if ((p.id ?? 0) < 0 && parseFreezePayload(p.tag) != null) p.id!: p,
    };
    final now = DateTime.now().millisecondsSinceEpoch;
    final retained = <int>{};
    // Keep ownership across hash collisions, including already delivered alerts.
    final owners = <int, String?>{
      for (final e in active.entries)
        e.key: parseFreezePayload(e.value.tag)?.lot,
      for (final e in pending.entries)
        e.key: parseFreezePayload(e.value.payload)?.lot,
    };
    final idsByLot = {
      for (final entry in owners.entries) entry.value: entry.key,
    };
    final schedules = <int, FreezeNotice>{};
    for (final notice in wanted) {
      final target = notice.target;
      var id = idsByLot[target.lot] ?? -1 - reminderIdFor(target.lot);
      while (id == yearReviewReminderId ||
          (owners.containsKey(id) && owners[id] != target.lot)) {
        id = id == -0x80000000 ? -1 : id - 1;
      }
      owners[id] = target.lot;
      final payload = freezePayload(target);
      final previous = pending[id];
      if (previous?.payload == payload &&
          previous?.title == notice.title &&
          previous?.body == notice.body) {
        retained.add(id);
        continue;
      }
      if (target.due <= now) {
        if (previous == null && active[id]?.tag == payload) retained.add(id);
        continue;
      }
      schedules[id] = notice;
    }
    // Remove obsolete alarms before scheduling replacements. Retry from the
    // platform's actual pending requests after an interrupted reconciliation.
    for (final id in {...pending.keys, ...active.keys}.difference(retained)) {
      await plugin.cancel(id: id, tag: active[id]?.tag ?? pending[id]?.payload);
    }
    for (final entry in schedules.entries) {
      final id = entry.key;
      final notice = entry.value;
      final target = notice.target;
      final payload = freezePayload(target);
      await plugin.zonedSchedule(
        id: id,
        title: notice.title,
        body: notice.body,
        payload: payload,
        scheduledDate: tz.TZDateTime.fromMillisecondsSinceEpoch(
          tz.UTC,
          target.due,
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'freeze_reminders',
            'Coffee freezing reminders',
            tag: payload,
            icon: 'ic_stat_holybeans',
          ),
        ),
      );
    }
  }
}
