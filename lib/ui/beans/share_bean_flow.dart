import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/stock.dart';
import 'package:holybeans/data/services/photo_resizer.dart';
import 'package:holybeans/data/services/photo_store.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/beans/bean_share_sheet.dart';
import 'package:holybeans/ui/beans/bean_share_text.dart';
import 'package:holybeans/ui/beans/share_bean_sheet.dart';
import 'package:holybeans/ui/core/form_widgets.dart';
import 'package:holybeans/ui/shell/journal_actions.dart';
import 'package:share_plus/share_plus.dart';

Future<List<Uint8List>> loadBeanSharePhotos(
  PhotoStore store,
  List<String> names,
) async {
  final photos = <Uint8List>[];
  for (final name in names) {
    try {
      final bytes = await store.file(name).readAsBytes();
      if (await photoDimensions(bytes) != null) photos.add(bytes);
    } catch (error, stack) {
      reportError(error, stack);
    }
  }
  return photos;
}

Future<void> showShareBeanSheet(
  BuildContext context,
  JournalActions actions,
  Coffee coffee,
) async {
  final s = AppLocalizations.of(context);
  try {
    final repository = actions.read.queries;
    final components = await repository.coffeeComponents(coffee.id);
    final lots = await repository.coffeeLots(coffee.id);
    final store = actions.read.photos;
    if (!context.mounted) return;
    final result = await showFormSheet<BeanShareResult>(
      context,
      BeanShareSheet(
        rows: beanShareRows(
          s,
          coffee,
          components,
          CoffeeStock(
            lots: lots.where((lot) => lot.archivedAtMs == null).toList(),
            portions: actions.read.portions,
          ),
        ),
        loadPhotos: store == null
            ? null
            : () async => loadBeanSharePhotos(
                store,
                await repository.coffeePhotos(coffee.id),
              ),
      ),
    );
    if (result == null || !context.mounted) return;
    if (result.transfer) {
      await showBeanTransferSheet(context, actions.read, coffee);
      return;
    }
    await SharePlus.instance.share(
      ShareParams(
        text: result.text,
        files: result.image == null
            ? null
            : [XFile.fromData(result.image!, mimeType: 'image/png')],
        fileNameOverrides: result.image == null
            ? null
            : ['holybeans-coffee.png'],
      ),
    );
  } catch (error, stack) {
    reportError(error, stack);
    actions.navigation.message(s.shareFailed);
  }
}
