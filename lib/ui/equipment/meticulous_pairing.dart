import 'package:flutter/material.dart';
import 'package:holybeans/data/services/meticulous_http.dart';
import 'package:holybeans/l10n/app_localizations.dart';

String pairingMessage(AppLocalizations s, PairingFailure failure) =>
    switch (failure) {
      PairingFailure.required => s.meticulousPairRequired,
      PairingFailure.denied => s.meticulousPairDenied,
      PairingFailure.expired => s.meticulousPairExpired,
      PairingFailure.busy => s.meticulousPairBusy,
      PairingFailure.storage => s.meticulousPairStorage,
      PairingFailure.failed => s.meticulousPairFailed,
    };

PairMeticulous meticulousPairingPrompt(
  BuildContext context, {
  bool Function()? stillCurrent,
}) => (machine, requestAccess) async {
  if (!context.mounted ||
      ModalRoute.of(context)?.isCurrent != true ||
      stillCurrent?.call() == false) {
    return false;
  }
  return await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _PairDialog(machine, requestAccess),
      ) ??
      false;
};

class _PairDialog extends StatefulWidget {
  const _PairDialog(this.machine, this.requestAccess);
  final Uri machine;
  final Future<void> Function() requestAccess;

  @override
  State<_PairDialog> createState() => _PairDialogState();
}

class _PairDialogState extends State<_PairDialog> {
  bool waiting = false;
  PairingFailure? failure;

  Future<void> request() async {
    if (waiting) return;
    setState(() {
      waiting = true;
      failure = null;
    });
    try {
      await widget.requestAccess();
      if (mounted && ModalRoute.of(context)!.isCurrent) {
        Navigator.pop(context, true);
      }
    } on PairingFailure catch (error) {
      if (!mounted) return;
      setState(() {
        waiting = false;
        failure = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text(s.meticulousPairTitle),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.machine.origin,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 12),
          if (waiting) ...[
            Text(s.meticulousPairWaiting),
            const SizedBox(height: 16),
            const LinearProgressIndicator(),
          ] else ...[
            Text(s.meticulousPairIntro),
            if (widget.machine.scheme == 'http') ...[
              const SizedBox(height: 8),
              Text(
                s.meticulousPairHttp,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (failure case final problem?) ...[
              const SizedBox(height: 12),
              Text(
                pairingMessage(s, problem),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(s.cancel),
        ),
        if (!waiting)
          FilledButton(
            onPressed: request,
            child: Text(failure == null ? s.meticulousPairRequest : s.retry),
          ),
      ],
    );
  }
}
