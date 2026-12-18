import 'dart:io';

import 'package:holybeans/data/services/atomic_json_file.dart';
import 'package:holybeans/domain/water_stock.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

/// Bottles available on this device. Recipes always store the dry salt mass.
class WaterStockSettings {
  WaterStockSettings(File file) : _json = AtomicJsonFile(file);

  final AtomicJsonFile _json;

  static Future<WaterStockSettings> open() async {
    final directory = await getApplicationSupportDirectory();
    return WaterStockSettings(
      File(path.join(directory.path, 'water_stocks.json')),
    );
  }

  Future<Map<StockKey, WaterStock>> load() async {
    final entries = await _json.read();
    if (entries == null) return {};
    if (entries is! List<Object?>) {
      throw const FormatException('Invalid stocks');
    }
    final stocks = entries.map(WaterStock.fromJson);
    return {for (final stock in stocks) stock.key: stock};
  }

  Future<void> save(Iterable<WaterStock> stocks) =>
      _json.write(stocks.map((stock) => stock.toJson()).toList());
}
