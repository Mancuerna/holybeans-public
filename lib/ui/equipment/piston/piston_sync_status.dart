import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:holybeans/data/repositories/piston_repository.dart';
import 'package:holybeans/data/services/meticulous_http.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/equipment/meticulous_pairing.dart';
import 'package:holybeans/ui/equipment/piston/piston_model.dart';

class PistonSyncStatus extends StatelessWidget {
  const PistonSyncStatus(this.model, {super.key});

  final PistonModel model;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final report = model.diagnostics;
    final error = switch (model.pairingFailure) {
      _ when model.loadFailed => s.dataError,
      final failure? => pairingMessage(s, failure),
      null when model.failed => _failure(s),
      _ => null,
    };
    if (error == null && report.pending == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (error != null)
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (report.pending > 0)
            Text(
              '${s.pistonPending(report.pending)} ${_reason(s, report.firstProblem)}',
            ),
          if (model.failed || report.pending > 0)
            TextButton.icon(
              onPressed: () async {
                var message = s.labelDiagnosticsCopied;
                try {
                  await Clipboard.setData(
                    ClipboardData(text: model.diagnosticText),
                  );
                } on PlatformException {
                  message = s.shareCopyFailed;
                }
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(message)));
                }
              },
              icon: const Icon(Icons.copy_outlined),
              label: Text(s.pistonCopyDiagnostics),
            ),
        ],
      ),
    );
  }

  String _failure(AppLocalizations s) {
    final stage = model.diagnostics.stage;
    if (model.problem?.kind == MeticulousFailure.connection ||
        (stage == PistonStage.machine && model.problem?.kind == null)) {
      return s.pistonOffline;
    }
    final message = switch (stage) {
      PistonStage.machine => s.pistonMachineError,
      PistonStage.shotIndex => s.pistonIndexError,
      PistonStage.readings => s.pistonReadingsError,
      PistonStage.storage => s.dataError,
    };
    return '$message ${_reason(s, model.problem)}'.trim();
  }

  String _reason(AppLocalizations s, PistonProblem? problem) =>
      switch ((problem?.kind, problem?.status)) {
        (MeticulousFailure.invalidData, _) => s.pistonInvalidData,
        (MeticulousFailure.tooLarge, _) => s.pistonTooLarge,
        (MeticulousFailure.timeout, _) => s.pistonTimeout,
        (MeticulousFailure.http, final status?) => s.pistonHttpError(status),
        _ => '',
      };
}
