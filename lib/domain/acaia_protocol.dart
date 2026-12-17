import 'dart:math' as math;

// Mirror section 7 of the Acaia Open Protocol for the shared device picker.
// The SDK makes the final identification from the live advertisement.
bool isAcaiaScaleName(String? name) {
  final value = name?.toUpperCase() ?? '';
  return const [
    'ACAIAL',
    'ACAIAM-O',
    'ACAIAP',
    'ACAIAS',
    'CINCO',
    'COSMO',
    'INFOS',
    'LUNAR-',
    'PEARL',
    'PROCHBT',
    'PYXIS',
    'UMBRA',
  ].any(value.startsWith);
}

enum AcaiaButton { start, reset, stop }

/// The SDK skips key items on Pearl, Lunar and Pyxis. Read only those items
/// from its received packets. Key codes from aioacaia (see docs/SOURCES.md).
class AcaiaButtons {
  final _bytes = <int>[];

  Iterable<AcaiaButton> add(List<int> packet) sync* {
    _bytes.addAll(packet);
    while (_bytes.length >= 4) {
      if (_bytes[0] != 0xef ||
          _bytes[1] != 0xdd ||
          !const [8, 12, 13].contains(_bytes[2])) {
        _bytes.removeAt(0);
        continue;
      }
      final size = _bytes[2] == 13 ? 2 : _bytes[3];
      if (size == 0) {
        _bytes.removeRange(0, 2);
        continue;
      }
      final end = size + 3;
      if (_bytes.length < end + 2) break;
      var even = 0;
      var odd = 0;
      for (var i = 3; i < end; i += 2) {
        even += _bytes[i];
        if (i + 1 < end) odd += _bytes[i + 1];
      }
      if (even & 255 != _bytes[end] || odd & 255 != _bytes[end + 1]) {
        _bytes.removeRange(0, 2);
        continue;
      }
      if (_bytes[2] == 12) {
        var i = 4;
        while (i < end) {
          final tag = _bytes[i++];
          final width = switch (tag) {
            5 => 6,
            6 || 8 => 1,
            7 => 3,
            11 => 2,
            _ => 0,
          };
          if (width == 0 || i + width > end) break;
          if (tag == 8) {
            switch (_bytes[i]) {
              case 8:
                yield AcaiaButton.start;
              case 9:
                yield AcaiaButton.reset;
              case 10:
                yield AcaiaButton.stop;
            }
          }
          i += width;
        }
      }
      _bytes.removeRange(0, end + 2);
    }
  }
}

/// One second of fresh SDK weights. Clock and battery updates are not samples.
class AcaiaFlow {
  final _weights = <(int, double)>[];
  double value = 0;

  void reset() {
    _weights.clear();
    value = 0;
  }

  void add(int ms, double grams) {
    if (_weights.isNotEmpty &&
        (ms < _weights.last.$1 || grams < _weights.last.$2 - 1)) {
      reset();
    }
    while (_weights.isNotEmpty && ms - _weights.first.$1 > 1000) {
      _weights.removeAt(0);
    }
    if (_weights.isNotEmpty && ms - _weights.first.$1 >= 200) {
      value = math.max(
        0,
        (grams - _weights.first.$2) * 1000 / (ms - _weights.first.$1),
      );
    } else if (_weights.isEmpty) {
      value = 0;
    }
    if (_weights.isEmpty || ms > _weights.last.$1) _weights.add((ms, grams));
  }
}
