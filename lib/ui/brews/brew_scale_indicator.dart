import 'package:flutter/material.dart';
import 'package:holybeans/data/services/device_feedback.dart';
import 'package:holybeans/data/services/scale.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/scale/scale_readout.dart';

/// The paired scale's connection, visible even before reaching the timer.
class BrewScaleIndicator extends StatelessWidget {
  const BrewScaleIndicator({super.key, required this.scale});

  final Scale scale;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final status = scale.status;
    final (color, mark) = switch (status) {
      DeviceStatus.connected => (colors.tertiary, Icons.check_rounded),
      DeviceStatus.connecting || DeviceStatus.searching => (
        colors.brightness == Brightness.dark
            ? Colors.amber.shade300
            : Colors.orange.shade900,
        Icons.access_time_rounded,
      ),
      _ => (colors.error, Icons.close_rounded),
    };
    final VoidCallback? reconnect = switch (status) {
      DeviceStatus.connected ||
      DeviceStatus.connecting ||
      DeviceStatus.searching => null,
      DeviceStatus.bluetoothOff => const DeviceFeedback().openBluetoothSettings,
      _ => scale.connect,
    };
    final action = status == DeviceStatus.bluetoothOff
        ? s.scaleTurnOnBluetooth
        : s.scaleConnect;
    return IconButton(
      key: const ValueKey('brew-scale-indicator'),
      tooltip: [
        scale.name ?? s.scaleSection,
        scaleStatusLabel(s, status),
        if (reconnect != null) action,
      ].join(' · '),
      onPressed: reconnect,
      icon: SizedBox.square(
        dimension: 32,
        child: Stack(
          children: [
            Icon(Icons.scale_outlined, size: 28, color: color),
            Positioned(
              right: 0,
              bottom: 0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color,
                  border: Border.all(
                    color: colors.surfaceContainerLowest,
                    width: 2,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Icon(
                    mark,
                    size: 12,
                    color: colors.surfaceContainerLowest,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
