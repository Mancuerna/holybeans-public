/// Local wall-clock time at the end of the bag's custom resting period.
DateTime? freezeReminderDate(
  DateTime? roast,
  int? restDays, {
  int pauseDays = 0,
}) {
  if (roast == null || restDays == null || restDays <= 0 || restDays > 365) {
    return null;
  }
  return DateTime(
    roast.year,
    roast.month,
    roast.day + restDays + pauseDays,
    10,
  );
}

/// A tap carries both identities and the due time so an old notification
/// cannot open the freezer for a repurposed or rescheduled bag.
typedef FreezeTarget = ({String coffee, String lot, int due});

String freezePayload(FreezeTarget target) => Uri(
  scheme: 'holybeans-freeze',
  pathSegments: [target.coffee, target.lot, target.due.toString()],
).toString();

FreezeTarget? parseFreezePayload(String? value) {
  final uri = Uri.tryParse(value ?? '');
  if (uri == null ||
      uri.scheme != 'holybeans-freeze' ||
      uri.pathSegments.length != 3) {
    return null;
  }
  final parts = uri.pathSegments;
  final due = int.tryParse(parts.last);
  if (parts.first.isEmpty || parts[1].isEmpty || due == null) return null;
  return (coffee: parts.first, lot: parts[1], due: due);
}
