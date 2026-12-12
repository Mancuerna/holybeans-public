import 'package:flutter/material.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/beans/open_cupping_message.dart';
import 'package:holybeans/ui/beans/share_bean_flow.dart';
import 'package:holybeans/ui/core/journal_sheet.dart';
import 'package:holybeans/ui/labels/label_print_flow.dart';
import 'package:holybeans/ui/shell/journal_actions.dart';
import 'package:holybeans/ui/sync/journal_write_feedback.dart';

/// Actions for a bean card, with deletion available only before its first brew.
class BeanMenu extends StatelessWidget {
  const BeanMenu({
    super.key,
    required this.coffee,
    required this.canDelete,
    required this.actions,
  });

  final Coffee coffee;
  final bool canDelete;
  final JournalActions actions;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return IconButton(
      key: ValueKey('bean-menu-${coffee.id}'),
      tooltip: s.moreOptions,
      icon: const Icon(Icons.more_vert),
      onPressed: () async {
        final archived = coffee.archivedAtMs != null;
        final value = await showJournalSheet<String>(
          context,
          (_) => JournalSheet(
            title: coffee.name,
            subtitle: coffee.roaster,
            children: [
              JournalAction('edit', s.menuEdit, Icons.edit_outlined),
              JournalAction(
                'share',
                s.shareBeanCard,
                Icons.ios_share_rounded,
                key: const ValueKey('bean-share-card'),
              ),
              JournalAction(
                'print-label',
                s.labelPrint,
                Icons.print_outlined,
                key: const ValueKey('bean-print-label'),
              ),
              const Divider(),
              JournalAction(
                'archive',
                archived ? s.restore : s.menuArchive,
                archived ? Icons.unarchive_outlined : Icons.archive_outlined,
              ),
              if (canDelete)
                JournalAction(
                  'delete',
                  s.delete,
                  Icons.delete_outline_rounded,
                  destructive: true,
                ),
            ],
          ),
        );
        if (!context.mounted || value == null) return;
        switch (value) {
          case 'edit':
            await actions.navigation.addCoffee(coffee);
          case 'share':
            if (context.mounted) {
              await showShareBeanSheet(context, actions, coffee);
            }
          case 'print-label':
            if (context.mounted) {
              await showCoffeeLabelPage(context, actions, coffee);
            }
          case 'archive':
            if (coffee.archivedAtMs == null) {
              await actions.commands.confirmCoffeeArchive(coffee);
            } else {
              try {
                await actions.commands.mutations.setCoffeeArchived(
                  coffee.id,
                  archived: false,
                );
              } catch (error, stack) {
                reportError(error, stack);
                if (context.mounted) {
                  showOperationError(context, error, s.saveFailed);
                }
              }
            }
          case 'delete':
            if (context.mounted) await _delete(context, s);
        }
      },
    );
  }

  Future<void> _delete(BuildContext context, AppLocalizations s) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('delete-bean-dialog'),
        title: Text(s.deleteBeanTitle),
        content: Text(s.deleteBeanDescription(coffee.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(s.cancel),
          ),
          FilledButton(
            key: const ValueKey('delete-bean-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(s.delete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final files = await actions.commands.mutations.deleteUnusedCoffee(
        coffee.id,
      );
      await actions.read.photos?.deleteBestEffort(files);
      actions.navigation.message(s.beanDeleted);
    } on OpenCuppingException catch (error) {
      if (context.mounted) {
        actions.navigation.message(openCuppingMessage(context, error));
      }
    } on CoffeeHasBrewsException {
      actions.navigation.message(s.deleteBeanHasBrews);
    } catch (error, stack) {
      reportError(error, stack);
      if (context.mounted) {
        showOperationError(context, error, s.deleteBeanFailed);
      }
    }
  }
}
