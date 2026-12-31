import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:holybeans/domain/machine_address.dart';

enum MeticulousFailure { connection, timeout, tooLarge, invalidData, http }

class MeticulousException implements Exception {
  const MeticulousException(
    this.message, {
    this.kind = MeticulousFailure.connection,
    this.status,
  });

  final MeticulousFailure kind;
  final int? status;

  bool get canSplit => switch (kind) {
    MeticulousFailure.connection => false,
    MeticulousFailure.http => const {404, 413, 422, 500}.contains(status),
    _ => true,
  };

  final String message;

  @override
  String toString() => 'MeticulousException: $message';
}

enum PairingFailure implements Exception {
  required,
  denied,
  expired,
  busy,
  storage,
  failed,
}

/// The UI asks for consent before starting the request and can cancel while
/// waiting for the Dial. No code or token crosses this boundary.
typedef PairMeticulous = Future<bool> Function(
  Uri machine,
  Future<void> Function() requestAccess,
);

/// One history session. Old firmware and machines with authorization off
/// receive only the original GETs. A 401 challenges the current read, which
/// we can safely replay without restarting a multi-page piston sync.
class MeticulousHttp {
  MeticulousHttp(
    String address, {
    HttpClient? client,
    this.onPair,
    this.timeout = const Duration(seconds: 15),
  }) : base = meticulousAddress(address),
       _client = client ?? HttpClient();

  final Uri base;
  HttpClient _client;
  final PairMeticulous? onPair;
  final Duration timeout;
  static const _storage = FlutterSecureStorage();
  static const _auth = '/api/v1/auth';
  static const _machine = '/api/v1/machine';
  String? _serial;
  String? _token;
  bool _closed = false;

  void close() {
    if (_closed) return;
    _closed = true;
    _client.close(force: true);
  }

  Future<String> serial() async {
    if (_serial case final serial?) return serial;
    final body = await get(_machine, const {});
    final serial = body is Map ? body['serial'] : null;
    if (serial is! String || serial.trim().isEmpty || serial.length > 200) {
      throw const FormatException('Machine has no identity');
    }
    return _serial = serial.trim();
  }

  Future<Object?> get(
    String path,
    Map<String, dynamic> query, {
    bool missingIsNull = false,
    bool allowBatchRetry = false,
  }) async {
    final uri = base.replace(
      path: path,
      queryParameters: query.isEmpty ? null : query,
    );
    Future<Object?> read() => _send(
      uri,
      token: path == _machine ? null : _token,
      missingIsNull: missingIsNull,
    ).timeout(timeout);
    try {
      try {
        return await read();
      } on _Unauthorized {
        if (path == _machine) {
          throw const MeticulousException(
            'HTTP 401',
            kind: MeticulousFailure.http,
            status: 401,
          );
        }
      }
      // Bind credentials to both the configured origin and machine identity.
      // An address can be reassigned to a different machine by DHCP.
      final id = await serial();
      final key =
          'meticulous_${sha256.convert(utf8.encode('${base.origin}\n$id'))}';
      if (_token == null) {
        _token = await _secure(() => _storage.read(key: key));
        if (_token != null) {
          try {
            return await read();
          } on _Unauthorized {
            // The machine may have signed out all devices.
          }
        }
      }
      if (_token != null) {
        _token = null;
        await _secure(() => _storage.delete(key: key));
      }
      final prompt = onPair;
      if (_closed ||
          prompt == null ||
          !await prompt(base, () => _pair(key)) ||
          _token == null) {
        throw PairingFailure.required;
      }
      try {
        return await read();
      } on _Unauthorized {
        await _secure(() => _storage.delete(key: key));
        throw PairingFailure.failed;
      }
    } on PairingFailure {
      close();
      rethrow;
    } on MeticulousException catch (error) {
      if (!allowBatchRetry || !error.canSplit) close();
      rethrow;
    } on TimeoutException {
      // Abort the outstanding request before retrying a smaller batch.
      if (allowBatchRetry && !_closed) {
        _client.close(force: true);
        _client = HttpClient();
      } else {
        close();
      }
      throw const MeticulousException(
        'History request timed out',
        kind: MeticulousFailure.timeout,
      );
    } on FormatException {
      if (!allowBatchRetry) close();
      // Never include the raw JSON in a diagnostic.
      throw const MeticulousException(
        'Invalid history response',
        kind: MeticulousFailure.invalidData,
      );
    } on Object {
      close();
      throw const MeticulousException('History request failed');
    }
  }

  Future<T> _secure<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on Object {
      throw PairingFailure.storage;
    }
  }

  Future<void> _pair(String key) async {
    try {
      const device = {'name': 'HolyBeans'};
      final request = await _authRequest(
        'request',
        body: device,
        expected: 202,
      );
      final id = request['id'];
      final seconds = request['expires_in'];
      if (id is! String ||
          !RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(id) ||
          seconds is! int ||
          seconds <= 0) {
        throw PairingFailure.failed;
      }
      final lifetime = Duration(seconds: seconds.clamp(1, 60));
      final clock = Stopwatch()..start();
      while (clock.elapsed < lifetime) {
        final response = await _authRequest('request/$id').timeout(
          lifetime - clock.elapsed,
          onTimeout: () => throw PairingFailure.expired,
        );
        switch (response['status']) {
          case 'pending':
            await Future<void>.delayed(const Duration(seconds: 1));
          case 'denied':
            throw PairingFailure.denied;
          case 'expired':
            throw PairingFailure.expired;
          case 'approved':
            final code = response['code'];
            if (code is! String || code.trim().isEmpty) {
              throw PairingFailure.failed;
            }
            final result = await _authRequest(
              'token',
              body: {...device, 'code': code},
            );
            final token = result['token'];
            if (_closed ||
                token is! String ||
                !RegExp(r'^[A-Za-z0-9._~+/-]+=*$').hasMatch(token)) {
              throw PairingFailure.failed;
            }
            await _secure(() => _storage.write(key: key, value: token));
            _token = token;
            return;
          default:
            throw PairingFailure.failed;
        }
      }
      throw PairingFailure.expired;
    } on PairingFailure {
      rethrow;
    } on Object {
      // Never forward auth URLs, request IDs, response bodies or tokens.
      throw PairingFailure.failed;
    }
  }

  Future<Map<String, dynamic>> _authRequest(
    String path, {
    Map<String, String>? body,
    int expected = 200,
  }) async {
    final result = await _send(
      base.replace(path: '$_auth/$path'),
      body: body,
      expected: expected,
      auth: true,
    ).timeout(timeout);
    if (result is! Map<String, dynamic>) throw PairingFailure.failed;
    return result;
  }

  Future<Object?> _send(
    Uri uri, {
    String? token,
    Map<String, String>? body,
    int expected = 200,
    bool auth = false,
    bool missingIsNull = false,
  }) async {
    if (_closed) throw const MeticulousException('Closed history client');
    final request = body == null
        ? await _client.getUrl(uri)
        : await _client.postUrl(uri);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (token != null) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    if (body != null) {
      request.headers.contentType = ContentType.json;
      final payload = utf8.encode(jsonEncode(body));
      request.contentLength = payload.length;
      request.add(payload);
    }
    final response = await request.close();
    final status = response.statusCode;
    if (status != expected) {
      await response.listen(null).cancel();
      if (status == 404 && missingIsNull) return null;
      if (auth && (status == 409 || status == 429)) throw PairingFailure.busy;
      if (status == 401) throw const _Unauthorized();
      throw MeticulousException(
        'HTTP $status',
        kind: MeticulousFailure.http,
        status: status,
      );
    }
    final limit = auth ? 64 * 1024 : 16 * 1024 * 1024;
    if (response.contentLength > limit) {
      await response.listen(null).cancel();
      throw const MeticulousException(
        'Response too large',
        kind: MeticulousFailure.tooLarge,
      );
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (bytes.length + chunk.length > limit) {
        throw const MeticulousException(
          'Response too large',
          kind: MeticulousFailure.tooLarge,
        );
      }
      bytes.add(chunk);
    }
    return _decodeResponse(bytes.takeBytes());
  }
}

class _Unauthorized implements Exception {
  const _Unauthorized();
}

Future<Object?> _decodeResponse(Uint8List bytes) =>
    Isolate.run(() => jsonDecode(utf8.decode(bytes)));
