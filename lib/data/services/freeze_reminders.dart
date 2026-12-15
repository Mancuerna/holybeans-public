import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:holybeans/domain/freeze_reminder.dart';

typedef FreezeNotice = ({
  FreezeTarget target,
  String title,
  String body,
  String stop,
});

abstract interface class FreezeReminders {
  /// Returns bags muted from Android while the journal was closed.
  Future<List<FreezeTarget>> reconcileFreeze(List<FreezeNotice> wanted);
  Future<bool> requestPermission();
  Future<int> freezeHours();
  Future<void> setFreezeHours(int hours);
}

class AndroidFreezeReminders {
  AndroidFreezeReminders(this.plugin);
  final FlutterLocalNotificationsPlugin plugin;
  static const channel = MethodChannel('holybeans/freeze');
  bool _migrated = false;

  static Future<String?> start(void Function(String) onOpen) async {
    channel.setMethodCallHandler((call) async {
      if (call.method != 'open') return;
      if (call.arguments case final String payload) {
        if (parseFreezePayload(payload) != null) onOpen(payload);
      }
    });
    final launch = await channel.invokeMethod<String>('take');
    return parseFreezePayload(launch) == null ? null : launch;
  }

  Future<List<FreezeTarget>> reconcile(List<FreezeNotice> wanted) async {
    if (!_migrated) {
      // Retire only old single-shot freezer alarms. Brew and year reminders
      // still use the plugin and must survive the transition.
      for (final p in await plugin.pendingNotificationRequests()) {
        if (p.id < 0 && parseFreezePayload(p.payload) != null) {
          await plugin.cancel(id: p.id, tag: p.payload);
        }
      }
      for (final p in await plugin.getActiveNotifications()) {
        if ((p.id ?? 0) < 0 && parseFreezePayload(p.tag) != null) {
          await plugin.cancel(id: p.id!, tag: p.tag);
        }
      }
      _migrated = true;
    }
    final muted = await channel.invokeListMethod<String>('reconcile', [
      for (final notice in wanted)
        {
          'payload': freezePayload(notice.target),
          'first': DateTime.fromMillisecondsSinceEpoch(notice.target.due)
              .toIso8601String(),
          'title': notice.title,
          'body': notice.body,
          'stop': notice.stop,
        },
    ]);
    return [
      for (final value in muted ?? const <String>[]) ?parseFreezePayload(value),
    ];
  }
}
