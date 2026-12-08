import 'package:flutter/material.dart';
import 'package:holybeans/data/services/nano_import.dart';
import 'package:holybeans/data/services/roaster_page.dart';
import 'package:holybeans/domain/https_link.dart';
import 'package:holybeans/domain/nano_import.dart';
import 'package:holybeans/domain/roaster_product.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/beans/nano_review_dialog.dart';
import 'package:holybeans/ui/beans/roaster_link_help.dart';
import 'package:holybeans/ui/core/formatters.dart';
import 'package:intl/intl.dart';

typedef RoasterSelection = ({RoasterProduct product, BagOffer? bag});

class RoasterLinkDialog extends StatefulWidget {
  const RoasterLinkDialog({super.key, this.read = readRoasterPage});
  final Future<RoasterProduct> Function(Uri, {required bool spanish}) read;

  @override
  State<RoasterLinkDialog> createState() => _RoasterLinkDialogState();
}

class _RoasterLinkDialogState extends State<RoasterLinkDialog> {
  final _link = TextEditingController();
  RoasterProduct? _product;
  bool _loading = false;
  String? _error;
  bool _useNano = false;
  late Future<NanoAvailability> _status = nanoStatus();

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    if (_loading) return;
    final s = AppLocalizations.of(context);
    final link = httpsLink(_link.text.trim());
    if (link == null) {
      setState(() => _error = s.roasterInvalidUrl);
      return;
    }
    setState(() {
      _error = null;
      _loading = true;
    });
    try {
      var product = await widget.read(
        Uri.parse(link),
        spanish: Localizations.localeOf(context).languageCode == 'es',
      );
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (_useNano) {
        final suggestions = await suggestNanoFacts(product, await _status);
        if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
        final selected = await reviewNanoSuggestions(context, suggestions);
        if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
        if (selected.isNotEmpty) product = applyNanoFacts(product, selected);
      }
      if (product.offers.length <= 1) {
        Navigator.pop(context, (
          product: product,
          bag: product.offers.firstOrNull,
        ));
      } else {
        setState(() => _product = product);
      }
    } on Exception {
      if (mounted) setState(() => _error = s.roasterReadError);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final product = _product;
    final locale = s.localeName;
    return AlertDialog(
      scrollable: true,
      title: product != null
          ? Text(product.bean.name)
          : Row(
              children: [
                Expanded(child: Text(s.roasterLink)),
                IconButton(
                  tooltip: s.roasterHelpTitle,
                  icon: const Icon(Icons.info_outline),
                  onPressed: _loading
                      ? null
                      : () => showDialog<void>(
                          context: context,
                          builder: (_) => const RoasterLinkHelp(),
                        ),
                ),
              ],
            ),
      content: product == null
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: _link,
                  autofocus: true,
                  enabled: !_loading,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  onSubmitted: (_) => _read(),
                  decoration: InputDecoration(
                    labelText: s.shopUrl,
                    hintText: 'https://…',
                    errorText: _error,
                    errorMaxLines: 3,
                  ),
                ),
                FutureBuilder<NanoAvailability>(
                  future: _status,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return Text(s.nanoChecking);
                    }
                    final status = snapshot.data;
                    if (status == NanoAvailability.unsupported) {
                      return const SizedBox.shrink();
                    }
                    if (status != NanoAvailability.available &&
                        status != NanoAvailability.downloadable) {
                      final message = switch (status) {
                        NanoAvailability.downloading => s.nanoDownloading,
                        NanoAvailability.unavailable => s.nanoUnavailable,
                        _ => s.nanoStatusError,
                      };
                      return Column(
                        children: [
                          Text(message),
                          TextButton(
                            onPressed: _loading
                                ? null
                                : () => setState(() {
                                    _useNano = false;
                                    _status = nanoStatus();
                                  }),
                            child: Text(s.retry),
                          ),
                        ],
                      );
                    }
                    return CheckboxListTile(
                      value: _useNano,
                      title: Text(
                        snapshot.data == NanoAvailability.downloadable
                            ? s.nanoDownload
                            : s.nanoFill,
                      ),
                      onChanged: _loading
                          ? null
                          : (value) => setState(() => _useNano = value == true),
                    );
                  },
                ),
                if (_loading) const LinearProgressIndicator(),
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.roasterChooseBag),
                for (final bag in product.offers)
                  ListTile(
                    title: Text(
                      [
                        if (bag.grams case final grams?)
                          '${NumberFormat.decimalPattern(locale).format(grams)} g',
                        if (bag.price != null && bag.currency != null)
                          formatCafeCurrency(bag.price!, bag.currency!, locale),
                      ].join(' · '),
                    ),
                    onTap: () =>
                        Navigator.pop(context, (product: product, bag: bag)),
                  ),
                TextButton(
                  onPressed: () =>
                      Navigator.pop(context, (product: product, bag: null)),
                  child: Text(s.roasterSkipBag),
                ),
              ],
            ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s.cancel),
        ),
        if (product == null)
          FilledButton(
            onPressed: _loading ? null : _read,
            child: Text(s.roasterRead),
          ),
      ],
    );
  }
}
