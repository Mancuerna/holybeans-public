import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/services/freeze_reminders.dart';
import 'package:holybeans/domain/freeze_reminder.dart';

class _LegacyPlugin extends Fake implements FlutterLocalNotificationsPlugin {
  _LegacyPlugin(this.payload);
  final String payload;
  final cancelled = <(int, String?)>[];

  @override
  Future<List<PendingNotificationRequest>>
  pendingNotificationRequests() async => [
    PendingNotificationRequest(-22, null, null, payload),
    const PendingNotificationRequest(12, null, null, 'brew'),
    const PendingNotificationRequest(
      -42,
      null,
      null,
      'holybeans:year-review:2026',
    ),
  ];

  @override
  Future<List<ActiveNotification>> getActiveNotifications() async => [
    ActiveNotification(id: -19, tag: payload),
    ActiveNotification(id: 0, tag: payload),
  ];

  @override
  Future<void> cancel({required int id, String? tag}) async =>
      cancelled.add((id, tag));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('migrates only legacy freeze alerts and maps the muted bag back to the journal', () async {
    final first = DateTime(2026, 12, 17, 10);
    final target = (
      coffee: 'coffee',
      lot: 'bag',
      due: first.millisecondsSinceEpoch,
    );
    final payload = freezePayload(target);
    final plugin = _LegacyPlugin(payload);
    final bridge = AndroidFreezeReminders(plugin);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = AndroidFreezeReminders.channel;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'reconcile');
      expect(call.arguments, [
        {
          'payload': payload,
          'first': first.toIso8601String(),
          'title': 'Freeze',
          'body': 'Coffee',
          'stop': 'Stop',
        },
      ]);
      return [payload];
    });
    for (var i = 0; i < 2; i++) {
      final muted = await bridge.reconcile([
        (target: target, title: 'Freeze', body: 'Coffee', stop: 'Stop'),
      ]);
      expect(muted, [target]);
    }
    expect(plugin.cancelled, [(-22, payload), (-19, payload)]);
  });
}
