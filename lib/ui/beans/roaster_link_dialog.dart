import 'package:flutter/material.dart';
import 'package:holybeans/data/services/nano_import.dart';
import 'package:holybeans/data/services/roaster_page.dart';
import 'package:holybeans/domain/https_link.dart';
import 'package:holybeans/domain/nano_import.dart';
import 'package:holybeans/domain/roaster_product.dart';
import 'package:holybeans/l10n/app_localizations.dart';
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
  late Future<String?> _status = nanoStatus();

  Future<RoasterProduct?> _enrich(RoasterProduct product) async {
    final s = AppLocalizations.of(context);
    final prompt = nanoPrompt(product);
    Map<String, NanoFact> facts = {};
    var message = prompt == null ? s.nanoSkipped : s.nanoEmpty;
    try {
      if (prompt != null) {
        if (await _status == 'downloadable') {
          if (await nanoChannel.invokeMethod<bool>('download') != true) {
            throw StateError('download');
          }
        }
        final output = await nanoChannel.invokeMethod<String>(
          'generate',
          prompt,
        );
        facts = nanoFacts(product, output ?? '');
      }
    } catch (_) {
      message = s.nanoFailure;
    }
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return null;
    final selected = facts.keys.toSet();
    final labels = {
      'country': s.country,
      'region': s.region,
      'farm': s.farm,
      'producer': s.producer,
      'variety': s.variety,
      'process': s.process,
      'harvest': s.harvest,
      'tastingNotes': s.nanoNotes,
    };
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          scrollable: true,
          title: Text(s.nanoReview),
          content: facts.isEmpty
              ? Text(message)
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final entry in facts.entries)
                      CheckboxListTile(
                        value: selected.contains(entry.key),
                        title: Text(
                          '${labels[entry.key]} · ${entry.value.value}',
                        ),
                        subtitle: Text(entry.value.quote),
                        onChanged: (on) => update(() {
                          if (on == true) {
                            selected.add(entry.key);
                          } else {
                            selected.remove(entry.key);
                          }
                        }),
                      ),
                  ],
                ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(s.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(s.nanoContinue),
            ),
          ],
        ),
      ),
    );
    return accepted == true
        ? applyNanoFacts(product, {for (final k in selected) k: facts[k]!})
        : product;
  }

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
        final reviewed = await _enrich(product);
        if (!mounted ||
            reviewed == null ||
            ModalRoute.of(context)?.isCurrent != true) {
          return;
        }
        product = reviewed;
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
      title: Text(product?.bean.name ?? s.roasterLink),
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
                FutureBuilder<String?>(
                  future: _status,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return Text(s.nanoChecking);
                    }
                    final status = snapshot.data;
                    if (status == null && !snapshot.hasError) {
                      return const SizedBox.shrink();
                    }
                    if (status != 'available' && status != 'downloadable') {
                      final message = switch (status) {
                        'downloading' => s.nanoDownloading,
                        'unavailable' => s.nanoUnavailable,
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
                        snapshot.data == 'downloadable'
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
