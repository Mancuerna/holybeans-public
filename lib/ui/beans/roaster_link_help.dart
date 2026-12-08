import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:url_launcher/url_launcher.dart';

class RoasterLinkHelp extends StatefulWidget {
  const RoasterLinkHelp({super.key});

  @override
  State<RoasterLinkHelp> createState() => _RoasterLinkHelpState();
}

class _RoasterLinkHelpState extends State<RoasterLinkHelp> {
  bool _linkFailed = false;

  Future<void> _openDevices() async {
    final uri = Uri.https('developers.google.com', '/ml-kit/genai/', {
      'hl': Localizations.localeOf(context).languageCode,
    }).replace(fragment: 'prompt-device');
    bool opened;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on PlatformException {
      opened = false;
    } on MissingPluginException {
      opened = false;
    }
    if (mounted) setState(() => _linkFailed = !opened);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text(s.roasterHelpTitle),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(s.roasterHelpRead),
          const SizedBox(height: 12),
          Text(s.roasterHelpNano),
          const SizedBox(height: 12),
          Text(s.roasterHelpReview),
          TextButton.icon(
            onPressed: _openDevices,
            icon: const Icon(Icons.open_in_new),
            label: Text(s.roasterHelpDevices),
          ),
          if (_linkFailed) Text(s.roasterHelpLinkError),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(MaterialLocalizations.of(context).closeButtonLabel),
        ),
      ],
    );
  }
}
