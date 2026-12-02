import 'package:flutter/material.dart';
import 'package:holybeans/data/services/photo_store.dart';
import 'package:holybeans/domain/coffee_year_inputs.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:holybeans/ui/year_review/year_review_style.dart';
import 'package:intl/intl.dart';

/// Snapshots from the beginning, middle and end of the brewing year.
class YearContactSheet extends StatefulWidget {
  const YearContactSheet({
    super.key,
    required this.entries,
    required this.store,
    required this.photoOf,
  });

  final List<YearBrew> entries;
  final PhotoStore store;
  final Future<String?> Function(YearBrew) photoOf;

  @override
  State<YearContactSheet> createState() => _YearContactSheetState();
}

class _YearContactSheetState extends State<YearContactSheet> {
  late final pictures = _load();

  Future<Map<String, DateTime>> _load() async {
    final entries = widget.entries;
    final result = <String, DateTime>{};
    for (final index in {0, entries.length ~/ 2, entries.length - 1}) {
      final brew = entries[index];
      if (!mounted) break;
      final name = await widget.photoOf(brew);
      if (!mounted) break;
      if (name != null &&
          PhotoStore.isValidName(name) &&
          widget.store.file(name).existsSync()) {
        result.putIfAbsent(
          name,
          () => DateTime.fromMillisecondsSinceEpoch(brew.brewedAtMs),
        );
      }
    }
    return result;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, DateTime>>(
    future: pictures,
    builder: (context, snapshot) {
      final rows = snapshot.data;
      if (rows == null || rows.isEmpty) return const SizedBox.shrink();
      final date = DateFormat.MMMd(regionalLocale.toString());
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            for (final (index, item) in rows.entries.indexed)
              Expanded(
                child: Transform.rotate(
                  angle: index.isOdd ? .035 : -.035,
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    padding: const EdgeInsets.all(5),
                    color: yearPaper,
                    child: Column(
                      children: [
                        Image.file(
                          widget.store.file(item.key),
                          height: 96,
                          width: double.infinity,
                          cacheWidth: 480,
                          fit: BoxFit.cover,
                          semanticLabel: AppLocalizations.of(context)
                              .yearReviewPhoto,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                        Text(
                          date.format(item.value),
                          style: const TextStyle(color: yearInk, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}
