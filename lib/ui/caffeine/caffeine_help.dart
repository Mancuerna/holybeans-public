import 'package:flutter/material.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:url_launcher/url_launcher.dart';

class CaffeineHelp extends StatelessWidget {
  const CaffeineHelp({super.key});
  static const sources = {
    'Molecules · 2026': 'https://doi.org/10.3390/molecules31122163',
    'Molecules · 2025': 'https://doi.org/10.3390/molecules30204080',
    'Schmieder et al. · 2023': 'https://doi.org/10.3390/foods12152871',
    'Angeloni et al. · 2019':
        'https://www.sciencedirect.com/science/article/pii/S0963996918308093',
    'James Hoffmann · I Did Caffeine Analysis':
        'https://www.youtube.com/watch?v=etnMr8oUSDo',
    'James Hoffmann · Specialty vs Chains':
        'https://www.youtube.com/watch?v=_HvsxuM7ljs',
    'EFSA · Caffeine': 'https://www.efsa.europa.eu/sites/default/files/corporate_publications/files/efsaexplainscaffeine150527.pdf',
    'FDA · Caffeine': 'https://www.fda.gov/consumers/consumer-updates/spilling-beans-how-much-caffeine-too-much',
  };

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.caffeineHow)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(s.caffeineExplanation),
          const SizedBox(height: 24),
          Text(
            s.caffeineSources,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          for (final source in sources.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(source.key),
              trailing: const Icon(Icons.open_in_new),
              onTap: () async {
                try {
                  if (await launchUrl(Uri.parse(source.value))) return;
                } on Exception {
                  // Some devices have no external application to handle this link.
                }
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(s.caffeineLinkError)));
                }
              },
            ),
        ],
      ),
    );
  }
}
