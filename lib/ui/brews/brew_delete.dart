import 'package:flutter/material.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/form_widgets.dart' show fieldNumber;
import 'package:holybeans/ui/shell/journal_actions.dart';
import 'package:holybeans/ui/sync/journal_write_feedback.dart';

/// Whether [brew] can be deleted: not when it was archived with its coffee,
/// whose stock still counts its dose (see `deleteBrew`).
bool canDeleteBrew(Brew brew, Coffee? coffee) =>
    coffee?.archivedAtMs == null && brew.archivedByCoffee != true;

/// Asks before deleting [brew], with its curve and photos, and says what
/// happened. A counted dose goes back to its coffee, even when archived.
Future<void> deleteBrewAfterConfirming(
  BuildContext context,
  JournalActions actions,
  Brew brew,
) async {
  final s = AppLocalizations.of(context);
  try {
    final returns = await actions.read.queries.brewStockReturn(brew);
    if (!context.mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('delete-brew-dialog'),
        title: Text(s.deleteBrewTitle),
        scrollable: true,
        content: Text(
          [
            s.deleteBrewDescription,
            if (brew.stockReviewPending != true) ...[
              for (final portion in returns.portions)
                s.deleteBrewGivesBackFrozen(
                  '${fieldNumber(portion.grams)} g',
                  portion.label,
                ),
              if (returns.availableGrams > 0)
                s.deleteBrewGivesBack(
                  '${fieldNumber(returns.availableGrams)} g',
                ),
            ],
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(s.cancel),
          ),
          FilledButton(
            key: const ValueKey('delete-brew-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(s.delete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final files = await actions.commands.mutations.deleteBrew(brew.id);
    await actions.read.photos?.deleteBestEffort(files);
    actions.navigation.message(s.brewDeleted);
  } on BrewArchivedWithCoffeeException {
    actions.navigation.message(s.restoreCoffeeFirst);
  } catch (error, stack) {
    reportError(error, stack);
    if (context.mounted) showOperationError(context, error, s.deleteBrewFailed);
  }
}
