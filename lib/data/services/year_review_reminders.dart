import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:holybeans/data/services/reminder_id.dart';
import 'package:timezone/timezone.dart' as tz;

typedef YearReviewNotice = ({DateTime due, String title, String body});

abstract interface class YearReviewReminders {
  Future<void> updateYearReview(YearReviewNotice? notice);
}

String yearReviewPayload(int year) => 'holybeans:year-review:$year';

int? yearFromReviewPayload(String value) => int.tryParse(
  RegExp(r'^holybeans:year-review:([0-9]{4})$').firstMatch(value)?.group(1) ??
      '',
);

Future<void> scheduleYearReview(
  FlutterLocalNotificationsPlugin plugin,
  YearReviewNotice? notice,
) async {
  final pending = (await plugin.pendingNotificationRequests())
      .where((p) => p.id == yearReviewReminderId)
      .firstOrNull;
  // Older versions could allocate any negative ID to a freezer reminder.
  if (pending != null && yearFromReviewPayload(pending.payload ?? '') == null) {
    return;
  }
  if (notice == null) {
    if (pending != null) await plugin.cancel(id: yearReviewReminderId);
    return;
  }
  if (!notice.due.isAfter(DateTime.now())) return;
  await plugin.zonedSchedule(
    id: yearReviewReminderId,
    scheduledDate: tz.TZDateTime.from(notice.due, tz.UTC),
    title: notice.title,
    body: notice.body,
    payload: yearReviewPayload(notice.due.year),
    androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    notificationDetails: const NotificationDetails(
      android: AndroidNotificationDetails(
        'year_review',
        'HolyBeans Rewind',
        icon: 'ic_stat_holybeans',
      ),
    ),
  );
}
