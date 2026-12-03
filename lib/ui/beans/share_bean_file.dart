import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:holybeans/data/services/photo_resizer.dart';
import 'package:holybeans/data/services/photo_store.dart';
import 'package:holybeans/domain/bean_card_photo.dart';
import 'package:holybeans/domain/bean_exchange.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:share_plus/share_plus.dart';

Future<bool> shareBeanFile(
  BuildContext context,
  List<SharedBean> cards,
  String filename, {
  PhotoStore? store,
  Map<SharedBean, String> covers = const {},
}) async {
  final s = AppLocalizations.of(context);
  final pictures = <SharedBean, Uint8List>{};
  if (store != null && covers.isNotEmpty) {
    final include = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.includeCover),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(s.shareWithoutPhoto),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(s.shareWithPhoto),
          ),
        ],
      ),
    );
    if (include == null || !context.mounted) return false;
    if (include) {
      // Empty photo fields account for JSON keys, punctuation and indentation.
      for (final card in covers.keys) {
        pictures[card] = Uint8List(0);
      }
      var remaining =
          beanFileMaxBytes -
          utf8.encode(encodeBeans(cards, photos: pictures)).length;
      // Give smaller covers their full size first, leaving the remaining
      // space for larger ones without holding all originals in memory.
      final files = [
        for (final entry in covers.entries)
          (
            card: entry.key,
            file: store.file(entry.value),
            size: await store.file(entry.value).length(),
          ),
      ]..sort((a, b) => a.size.compareTo(b.size));
      var count = files.length;
      for (final entry in files) {
        final bytes = await entry.file.readAsBytes();
        final fitted = await fitCoverPhoto(
          bytes,
          (remaining ~/ count ~/ 4) * 3,
        );
        if (!context.mounted) return false;
        if (fitted == null) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(s.beanFileTooLarge)));
          return false;
        }
        pictures[entry.card] = fitted;
        remaining -= ((fitted.length + 2) ~/ 3) * 4;
        count--;
      }
    }
  }
  if (!context.mounted) return false;
  final bytes = utf8.encode(encodeBeans(cards, photos: pictures));
  // Android's incoming file handler accepts at most one MiB.
  if (bytes.length > beanFileMaxBytes) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(s.beanFileTooLarge)));
    return false;
  }
  final result = await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(bytes, mimeType: beanFileMimeType)],
      fileNameOverrides: [filename],
    ),
  );
  return result.status != ShareResultStatus.dismissed;
}
