import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:holybeans/domain/bean_exchange.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:share_plus/share_plus.dart';

Future<bool> shareBeanFile(
  BuildContext context,
  List<SharedBean> cards,
  String filename,
) async {
  final bytes = utf8.encode(encodeBeans(cards));
  // Android's incoming file handler accepts at most one MiB.
  if (bytes.length > 1024 * 1024) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context).beanFileTooLarge)),
    );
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
