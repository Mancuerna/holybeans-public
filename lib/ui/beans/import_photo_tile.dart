import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:holybeans/l10n/app_localizations.dart';

class ImportPhotoTile extends StatelessWidget {
  const ImportPhotoTile({
    super.key,
    required this.photo,
    required this.selected,
    required this.onChanged,
  });
  final Uint8List photo;
  final bool selected;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => CheckboxListTile(
    secondary: Image.memory(
      photo,
      width: 52,
      height: 52,
      cacheWidth: 120,
      fit: BoxFit.cover,
    ),
    title: Text(AppLocalizations.of(context).importCoverPhoto),
    value: selected,
    onChanged: onChanged == null ? null : (value) => onChanged!(value == true),
  );
}
