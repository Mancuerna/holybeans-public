import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/preferences/brew_monitor_settings.dart';
import 'package:holybeans/ui/settings/brew_monitor_tile.dart';

import 'helpers/ui_test_support.dart';

void main() {
  test(
    'device remembers each mode and defaults safely for invalid files',
    () async {
      final directory = await Directory.systemTemp.createTemp('monitor-');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/monitor.json');
      Future<BrewMonitorSettings> open() =>
          BrewMonitorSettings.open(file: file);
      final settings = await open();
      expect(settings.mode, BrewMonitorMode.manual);
      for (final mode in BrewMonitorMode.values) {
        await settings.save(mode);
        expect((await open()).mode, mode);
      }
      for (final invalid in ['{', '"unknown"']) {
        await file.writeAsString(invalid);
        expect((await open()).mode, BrewMonitorMode.manual);
      }
    },
  );

  testWidgets(
    'the scale setting selects one mode and shows its current value',
    (tester) async {
      final settings = BrewMonitorSettings();
      await tester.pumpWidget(
        localizedApp(
          locale: const Locale('es'),
          home: Scaffold(body: BrewMonitorTile(settings: settings)),
        ),
      );
      expect(find.text('Manual'), findsOneWidget);
      for (final (label, mode) in [
        ('Al girar el móvil', BrewMonitorMode.rotate),
        ('Al iniciar la extracción', BrewMonitorMode.onStart),
        ('Manual', BrewMonitorMode.manual),
      ]) {
        await tester.tap(find.text('Gráfica a pantalla completa'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(label));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(settings.mode, mode);
        expect(find.text(label), findsOneWidget);
      }
    },
  );
}
