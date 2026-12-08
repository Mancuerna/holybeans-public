import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:holybeans/domain/https_link.dart';
import 'package:holybeans/domain/roaster_product.dart';
import 'package:http/http.dart' as http;

Future<({Uri url, Uint8List bytes, String type})> _download(
  Uri url, {
  required bool photo,
}) async {
  final client = http.Client();
  final limit = (photo ? 8 : 3) * 1024 * 1024;
  try {
    return await (() async {
      for (var hop = 0; hop <= 5 && httpsLink(url.toString()) != null; hop++) {
        final request = http.Request('GET', url)..followRedirects = false;
        request.headers['Accept'] = photo
            ? 'image/*'
            : 'text/html, application/xhtml+xml';
        final response = await client.send(request);
        if (response.isRedirect && response.headers['location'] != null) {
          url = url.resolve(response.headers['location']!);
          await response.stream.listen(null).cancel();
          continue;
        }
        final type = response.headers['content-type']?.toLowerCase() ?? '';
        if (response.statusCode != 200 ||
            (response.contentLength ?? 0) > limit ||
            (photo
                ? !type.startsWith('image/')
                : !type.contains('text/html') &&
                      !type.contains('application/xhtml+xml'))) {
          throw const FormatException('Unexpected response');
        }
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in response.stream) {
          if (bytes.length + chunk.length > limit) {
            throw const FormatException('Response too large');
          }
          bytes.add(chunk);
        }
        return (url: url, bytes: bytes.takeBytes(), type: type);
      }
      throw const FormatException('Invalid redirect');
    })().timeout(const Duration(seconds: 20));
  } finally {
    client.close();
  }
}

Future<RoasterProduct> readRoasterPage(Uri url, {required bool spanish}) async {
  final page = await _download(url, photo: false);
  return Isolate.run(() {
    final source = page.type.contains('iso-8859-1')
        ? latin1.decode(page.bytes)
        : utf8.decode(page.bytes, allowMalformed: true);
    return parseRoasterProduct(source, page.url, spanish: spanish);
  });
}

Future<Uint8List> readRoasterPhoto(String url) async =>
    (await _download(Uri.parse(url), photo: true)).bytes;
