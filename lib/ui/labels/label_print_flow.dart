import 'package:flutter/material.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/preferences/label_output_preferences.dart';
import 'package:holybeans/data/services/gap_label_printer.dart';
import 'package:holybeans/data/services/label_printer.dart';
import 'package:holybeans/data/services/label_printer_cleanup.dart';
import 'package:holybeans/data/services/marklife_printer.dart';
import 'package:holybeans/data/services/paired_device_file.dart';
import 'package:holybeans/data/services/pm240_printer.dart';
import 'package:holybeans/domain/gap_printer_protocol.dart';
import 'package:holybeans/domain/label_printer_profile.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/labels/label_print_page.dart';
import 'package:holybeans/ui/shell/journal_actions.dart';

Future<void> showCoffeeLabelPage(
  BuildContext context,
  JournalActions actions,
  Coffee coffee, {
  String? initialPortionId,
}) async {
  final printers = <LabelPrinter>[];
  final s = AppLocalizations.of(context);
  try {
    final repository = actions.read.queries;
    final settings = actions.commands.templateSettings;
    final components = await repository.coffeeComponents(coffee.id);
    final lots = await repository.coffeeLots(coffee.id);
    final configuration = await settings.load();
    final outputPreferences = await LabelOutputPreferences.open();
    final lotIds = lots.map((l) => l.id).toSet();
    final portions = (await repository.watchFrozenPortions().first)
        .where(
          (p) =>
              lotIds.contains(p.lotId) &&
              p.thawedAtMs == null &&
              p.remainingGrams > 0,
        )
        .toList();
    final initialPortion = portions
        .where((p) => p.id == initialPortionId)
        .firstOrNull;
    if (initialPortionId != null && initialPortion == null) {
      actions.navigation.message(s.labelOpenFailed);
      return;
    }
    for (final model in LabelPrinterModel.values) {
      if (model.narrowGap) {
        final printer = GapLabelPrinter(
          model == LabelPrinterModel.pristarP15
              ? GapPrinterModel.p15
              : GapPrinterModel.fichero,
          store: await PairedDeviceFile.open('${model.name}.json'),
        );
        printers.add(printer);
        await printer.load();
        continue;
      }
      if (model == LabelPrinterModel.typonosPm240) {
        final printer = Pm240Printer(
          store: await PairedDeviceFile.open('typonos_pm240.json'),
        );
        printers.add(printer);
        await printer.load();
        continue;
      }
      if (model == LabelPrinterModel.marklifeP12) {
        final printer = MarklifePrinter(
          await PairedDeviceFile.open('marklife_p12.json'),
        );
        printers.add(printer);
        await printer.load();
        continue;
      }
      final printer = NiimbotLabelPrinter(
        await PairedDeviceFile.open('niimbot_${model.name}.json'),
        model: model,
      );
      printers.add(printer);
      await printer.load();
    }
    if (!context.mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => LabelPrintPage(
          coffee: coffee,
          components: components,
          lots: lots,
          portions: portions,
          initialPortion: initialPortion,
          templates: configuration.labelTemplates,
          defaults: configuration.labelDefaults,
          settings: settings,
          outputPreferences: outputPreferences,
          printer: printers.first,
          otherPrinters: printers.skip(1).toList(),
        ),
      ),
    );
  } catch (error, stack) {
    reportError(error, stack);
    actions.navigation.message(s.labelOpenFailed);
  } finally {
    await closeLabelPrinters(printers);
  }
}
