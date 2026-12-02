import 'dart:convert';

/// Stable positive notification id for a brew (FNV-1a of its ID), since
/// String.hashCode is not guaranteed to be stable across runs.
int reminderIdFor(String brewId) {
  var hash = 0x811c9dc5;
  for (final unit in utf8.encode(brewId)) {
    hash = ((hash ^ unit) * 0x01000193) & 0x7fffffff;
  }
  return hash;
}

/// Dedicated alarm for the annual review, outside the brew reminder range.
const yearReviewReminderId = -0x80000000;
