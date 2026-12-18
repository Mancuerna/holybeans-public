import 'dart:io';

import 'package:holybeans/data/preferences/water_target_settings.dart';

class FakeWaterTargetSettings extends WaterTargetSettings {
  FakeWaterTargetSettings() : super(File('unused'));
  bool value = true;
  @override
  Future<bool> load() async => value;
  @override
  Future<void> save(bool visible) async {
    value = visible;
  }
}
