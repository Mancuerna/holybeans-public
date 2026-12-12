import 'package:flutter/material.dart';
import 'package:holybeans/data/repositories/journal_inputs.dart';
import 'package:holybeans/l10n/app_localizations.dart';

String openCuppingMessage(BuildContext context, OpenCuppingException error) {
  final date = DateTime.fromMillisecondsSinceEpoch(error.createdAtMs);
  final local = MaterialLocalizations.of(context);
  final label = error.name.isEmpty
      ? '${local.formatShortDate(date)} ${local.formatTimeOfDay(TimeOfDay.fromDateTime(date))}'
      : error.name;
  return AppLocalizations.of(context).openCuppingDependency(label);
}
