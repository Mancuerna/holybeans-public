import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/regional_dates.dart';

String bagCode(String id) => id.length > 8 ? id.substring(0, 8) : id;

String bagLabel(CoffeeLot lot, AppLocalizations s) {
  final code = bagCode(lot.id);
  final roast = DateTime.tryParse(lot.roastDate ?? '');
  return [
    '${s.bag} · $code',
    if (roast != null) formatRegionalDate(roast, regionalLocale),
  ].join(' · ');
}

/// Keep the code visible even when two bags share their roast date.
String detailBagLabel(CoffeeLot lot, AppLocalizations s) {
  final bag = '${s.bag} ${bagCode(lot.id)}';
  final roast = DateTime.tryParse(lot.roastDate ?? '');
  return roast == null
      ? bag
      : '$bag (${formatRegionalDate(roast, regionalLocale)})';
}
