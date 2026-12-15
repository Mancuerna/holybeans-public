import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/services/freeze_reminders.dart';
import 'package:holybeans/data/services/rate_reminders.dart';
import 'package:holybeans/domain/freeze_reminder.dart';
import 'package:patrol/patrol.dart';

void main() {
  patrolTest(
    'Android reschedules each physical bag and preserves a brew reminder',
    ($) async {
      final (service, _) = await LocalRateReminders.start(onOpen: (_) {});
      final plugin = FlutterLocalNotificationsPlugin();
      final now = DateTime.now();
      FreezeNotice notice(String lot, int days) => (
        target: (
          coffee: 'patrol-coffee',
          lot: lot,
          due: now.add(Duration(days: days)).millisecondsSinceEpoch,
        ),
        title: 'Freeze coffee',
        stop: 'Stop reminding me',
        body: 'Rest complete for $lot',
      );
      // These two lot IDs deliberately collide under the notification ID hash.
      final a = notice('80afb216060d77d1', 1);
      final b = notice('016c88bd37c2ed56', 2);
      final edited = notice('016c88bd37c2ed56', 3);
      const brew = 'patrol-brew';
      Future<Set<String?>> pending() async => {
        for (final p in await plugin.pendingNotificationRequests())
          if (p.payload == brew) p.payload,
        ...?await AndroidFreezeReminders.channel.invokeListMethod<String>(
          'pending',
        ),
      };
      final previous = await service.freezeHours();
      try {
        await service.setFreezeHours(24);
        await service.schedule(
          brewId: brew,
          after: const Duration(days: 2),
          title: 'Rate coffee',
          body: 'Rate the brew',
        );
        await service.reconcileFreeze([a, b]);
        expect(await pending(), {
          brew,
          freezePayload(a.target),
          freezePayload(b.target),
        });
        await service.reconcileFreeze([edited]);
        await service.reconcileFreeze([edited]);
        expect(await pending(), {brew, freezePayload(edited.target)});
        await service.reconcileFreeze([notice('expired', -1)]);
        expect(await pending(), hasLength(2));
        await service.setFreezeHours(0);
        expect(await pending(), {brew});
      } finally {
        await service.reconcileFreeze([]);
        await service.setFreezeHours(previous);
        await service.cancel(brew);
      }
    },
  );
}
