import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

const beanFileMaxBytes = 1024 * 1024;

/// Accepts bounded JPEGs before their bytes reach the preview or photo store.
Uint8List? readCardPhoto(Object? encoded) {
  if (encoded is! String || encoded.length > beanFileMaxBytes) return null;
  try {
    final bytes = base64Decode(encoded);
    if (!_boundedFrame(bytes)) return null;
    return img.decodeJpg(bytes) == null ? null : bytes;
  } on Object {
    return null;
  }
}

/// Read the SOF dimensions before the JPEG decoder allocates its block arrays.
bool _boundedFrame(Uint8List bytes) {
  if (bytes.length < 4 || bytes[0] != 0xff || bytes[1] != 0xd8) return false;
  final header = ByteData.sublistView(bytes);
  var offset = 2;
  while (offset + 4 < bytes.length && bytes[offset++] == 0xff) {
    while (offset < bytes.length && bytes[offset] == 0xff) {
      offset++;
    }
    if (offset + 3 >= bytes.length) return false;
    final marker = bytes[offset++];
    final length = header.getUint16(offset);
    if (length < 2 || offset + length > bytes.length) return false;
    if (marker >= 0xc0 && marker <= 0xc2) {
      if (length < 8) return false;
      final height = header.getUint16(offset + 3);
      final width = header.getUint16(offset + 5);
      final components = bytes[offset + 7];
      return width > 0 &&
          width <= 1024 &&
          height > 0 &&
          height <= 1024 &&
          components >= 1 &&
          components <= 4 &&
          length == 8 + 3 * components;
    }
    if (marker == 0xda || marker == 0xd9) return false;
    offset += length;
  }
  return false;
}
