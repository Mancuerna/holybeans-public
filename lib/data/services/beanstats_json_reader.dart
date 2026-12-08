import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const _quote = 0x22;
const _comma = 0x2c;
const _colon = 0x3a;
const _openArray = 0x5b;
const _escape = 0x5c;
const _closeArray = 0x5d;
const _openObject = 0x7b;
const _closeObject = 0x7d;

/// Decodes the root properties and array elements individually. Only the
/// current value and one read buffer are needed, even for minified exports.
void readBeanstatsJson(
  File file, {
  required void Function(String key, Object? value) property,
  required void Function(String key) beginArray,
  required void Function(String key, Object? value) element,
}) {
  final input = file.openSync();
  try {
    final reader = _Reader(input);
    if (reader.take(0xef)) {
      reader.expect(0xbb);
      reader.expect(0xbf);
    }
    reader.expect(_openObject);
    if (!reader.take(_closeObject)) {
      do {
        if (reader.peek != _quote) throw const FormatException('Expected key');
        final key = reader.value() as String;
        reader.expect(_colon);
        if (reader.take(_openArray)) {
          beginArray(key);
          if (!reader.take(_closeArray)) {
            do {
              element(key, reader.value());
            } while (reader.take(_comma));
            reader.expect(_closeArray);
          }
        } else {
          property(key, reader.value());
        }
      } while (reader.take(_comma));
      reader.expect(_closeObject);
    }
    if (reader.peek != -1) throw const FormatException('Trailing JSON');
  } finally {
    input.closeSync();
  }
}

class _Reader {
  _Reader(this.input);
  final RandomAccessFile input;
  Uint8List chunk = Uint8List(0);
  int pos = 0;

  bool refill() {
    chunk = input.readSync(64 * 1024);
    pos = 0;
    return chunk.isNotEmpty;
  }

  static bool whitespace(int c) => c == 32 || c == 10 || c == 13 || c == 9;

  int get peek {
    while (pos < chunk.length || refill()) {
      if (!whitespace(chunk[pos])) return chunk[pos];
      pos++;
    }
    return -1;
  }

  bool take(int ascii) {
    if (peek != ascii) return false;
    pos++;
    return true;
  }

  void expect(int ascii) {
    if (!take(ascii)) {
      throw FormatException('Expected ${String.fromCharCode(ascii)}');
    }
  }

  Object? value() {
    final first = peek;
    final primitive =
        first != _quote && first != _openObject && first != _openArray;
    final bytes = BytesBuilder(copy: false);
    var depth = 0;
    var quoted = false;
    var escaped = false;
    var start = pos;
    while (true) {
      if (pos == chunk.length) {
        bytes.add(Uint8List.sublistView(chunk, start));
        if (!refill()) break;
        start = 0;
      }
      final c = chunk[pos];
      if (primitive &&
          (whitespace(c) ||
              c == _comma ||
              c == _closeArray ||
              c == _closeObject)) {
        bytes.add(Uint8List.sublistView(chunk, start, pos));
        break;
      }
      pos++;
      if (quoted) {
        if (escaped) {
          escaped = false;
        } else if (c == _escape) {
          escaped = true;
        } else if (c == _quote) {
          quoted = false;
        }
      } else if (c == _quote) {
        quoted = true;
      } else if (c == _openObject || c == _openArray) {
        depth++;
      } else if (c == _closeObject || c == _closeArray) {
        depth--;
      }
      if (!primitive && !quoted && depth <= 0) {
        bytes.add(Uint8List.sublistView(chunk, start, pos));
        break;
      }
    }
    return jsonDecode(utf8.decode(bytes.takeBytes()));
  }
}
