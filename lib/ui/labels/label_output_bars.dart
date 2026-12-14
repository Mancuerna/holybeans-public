import 'package:flutter/material.dart';
import 'package:holybeans/data/services/label_printer.dart';
import 'package:holybeans/domain/label_template.dart';
import 'package:holybeans/l10n/app_localizations.dart';

class LabelSourceBar extends StatelessWidget {
  const LabelSourceBar({
    super.key,
    required this.kind,
    required this.portionLabel,
    required this.paper,
    required this.onSource,
    required this.onSetup,
  });
  final LabelKind kind;
  final String? portionLabel;
  final LabelPaper paper;
  final VoidCallback onSource;
  final VoidCallback onSetup;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(
          child: TextButton.icon(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 6),
            ),
            onPressed: onSource,
            icon: Icon(
              kind == LabelKind.coffee ? Icons.coffee_outlined : Icons.ac_unit,
            ),
            label: Text(
              kind == LabelKind.coffee
                  ? s.labelCoffee
                  : portionLabel ?? s.frozen,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        Flexible(
          flex: 2,
          child: Tooltip(
            message: s.labelSetup,
            child: TextButton.icon(
              key: const ValueKey('label-setup'),
              icon: const Icon(Icons.tune),
              onPressed: onSetup,
              label: Text(
                '${paper.model.label} · ${paper.label}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class LabelOutputBar extends StatelessWidget {
  const LabelOutputBar({
    super.key,
    required this.printer,
    required this.copies,
    required this.locked,
    required this.keyboardOpen,
    required this.feedback,
    required this.error,
    required this.onConnection,
    required this.onExport,
    required this.onPrint,
  });
  final LabelPrinter printer;
  final int copies;
  final bool locked;
  final bool keyboardOpen;
  final String? feedback;
  final bool error;
  final VoidCallback onConnection;
  final VoidCallback? onExport;
  final VoidCallback? onPrint;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (feedback case final message?)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 64),
            child: SingleChildScrollView(
              child: Text(
                message,
                key: const ValueKey('label-feedback'),
                style: TextStyle(
                  color: error ? Theme.of(context).colorScheme.error : null,
                ),
              ),
            ),
          ),
        if (locked) const LinearProgressIndicator(),
        if (!keyboardOpen)
          ListenableBuilder(
            listenable: printer,
            builder: (context, _) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Tooltip(
                    message: s.labelExport,
                    child: OutlinedButton(
                      key: const ValueKey('label-export'),
                      onPressed: onExport,
                      child: const Icon(Icons.ios_share),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _connectionButton(context, s),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey('label-print'),
                      onPressed: printer.connected ? onPrint : null,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      icon: copies > 1
                          ? null
                          : const Icon(Icons.print_outlined),
                      label: Text(
                        locked && printer.printing
                            ? s.labelPrinting
                            : copies > 1
                            ? '${s.labelPrintAction} ×$copies'
                            : s.labelPrintAction,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _connectionButton(BuildContext context, AppLocalizations s) {
    const key = ValueKey('label-connection');
    final icon = Icon(
      printer.connected ? Icons.bluetooth_connected : Icons.bluetooth,
    );
    // Reserve room for the quantity before the user commits to a print job.
    final minWidth = copies > 1 ? 440.0 : 370.0;
    if (MediaQuery.sizeOf(context).width <
        MediaQuery.textScalerOf(context).scale(minWidth)) {
      return IconButton(
        key: key,
        tooltip: s.labelConnection,
        icon: icon,
        onPressed: onConnection,
      );
    }
    return Tooltip(
      message: s.labelConnection,
      child: TextButton.icon(
        key: key,
        icon: icon,
        onPressed: onConnection,
        label: Text(s.labelPrinter),
      ),
    );
  }
}
