import 'package:flutter/material.dart';
import 'package:holybeans/core/diagnostics.dart';
import 'package:holybeans/data/database/journal_write_gate.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/settings/diagnostics_page.dart';

String journalWriteErrorText(
  BuildContext context,
  Object? error,
  String fallback,
) {
  if (error is! JournalReadOnlyException) return fallback;
  final s = AppLocalizations.of(context);
  return s.driveWriteChecking;
}

void showOperationError(BuildContext context, Object error, String fallback) {
  if (!context.mounted) return;
  if (error is! JournalReadOnlyException) {
    final reports = Diagnostics.current;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(fallback),
        action: reports != null && reports.recent.isNotEmpty
            ? SnackBarAction(
                label: AppLocalizations.of(context).reportsTitle,
                onPressed: () {
                  if (context.mounted) DiagnosticsPage.open(context, reports);
                },
              )
            : null,
      ),
    );
    return;
  }
  final s = AppLocalizations.of(context);
  final message = journalWriteErrorText(context, error, fallback);
  showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(fallback),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(s.driveWriteDismiss),
        ),
      ],
    ),
  );
}
