import 'package:flutter/material.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/services/optimize_photos.dart';
import 'package:holybeans/data/services/photo_store.dart';
import 'package:holybeans/l10n/app_localizations.dart';

class OptimizePhotosTile extends StatefulWidget {
  const OptimizePhotosTile({super.key, required this.store});
  final PhotoStore store;
  @override
  State<OptimizePhotosTile> createState() => _OptimizePhotosTileState();
}

class _OptimizePhotosTileState extends State<OptimizePhotosTile> {
  double? progress;
  String? result;
  Future<void> run() async {
    final s = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.optimizePhotos),
        content: Text(s.optimizePhotosHint),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(s.optimizePhotosAction),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => progress = 0);
    try {
      final saved = await optimizePhotos(widget.store, (done, total) {
        if (mounted) setState(() => progress = done / total);
      });
      result = s.optimizePhotosResult(
        saved.count,
        saved.bytes ~/ 1024,
        saved.failed,
      );
    } catch (error, stack) {
      reportError(error, stack);
      result = s.saveFailed;
    } finally {
      if (mounted) setState(() => progress = null);
    }
  }

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.photo_size_select_large),
    title: Text(AppLocalizations.of(context).optimizePhotos),
    subtitle: progress != null
        ? LinearProgressIndicator(value: progress)
        : result == null
        ? null
        : Text(result!),
    onTap: progress == null ? run : null,
  );
}
