import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

import 'helpers/import_graph.dart';

void main() {
  test('dependency checker distinguishes a diamond from a cycle', () {
    expect(
      importCycles({
        'a': {'b', 'c'},
        'b': {'d'},
        'c': {'d'},
        'd': {},
      }),
      isEmpty,
    );
    expect(
      importCycles({
        'a': {'b'},
        'b': {'a'},
      }),
      ['a -> b -> a'],
    );
    expect(
      importCycles({
        'a': {'a'},
      }),
      ['a -> a'],
    );
  });

  test('own test files stay within the same size limit', () {
    final oversized = <String>[];
    for (final root in ['test', 'patrol_test']) {
      for (final file in Directory(
        root,
      ).listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.dart') ||
            file.path.contains('generated_migrations') ||
            file.path.endsWith('test_bundle.dart')) {
          continue;
        }
        if (file.readAsLinesSync().length > 800) oversized.add(file.path);
      }
    }
    expect(oversized, isEmpty);
  });

  test('layer checks follow shared helpers and exports', () {
    final graph = {
      'domain/recipe': {'core/numbers'},
      'core/numbers': {'core/format'},
      'core/format': {'dart:io'},
      'core/log': {'package:flutter/foundation.dart'},
    };
    expect(reachableLibraries(graph, 'domain/'), {
      'domain/recipe',
      'core/numbers',
      'core/format',
      'dart:io',
    });
  });

  const package = 'package:holybeans/';
  final graph = <String, Set<String>>{};
  final violations = <String>[];
  setUpAll(() {
    final imports = RegExp(
      r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''',
      multiLine: true,
    );
    for (final file in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      if (path.extension(file.path) != '.dart' ||
          file.path.endsWith('.g.dart') ||
          path.split(file.path).contains('l10n')) {
        continue;
      }
      final source = file.readAsStringSync();
      final segments = path.split(file.path).skip(1);
      final library = '$package${path.posix.joinAll(segments)}';
      final dependencies = {
        for (final match in imports.allMatches(source)) match.group(1)!,
      };
      graph[library] = dependencies;
      if (segments.first == 'domain' && source.contains('DateTime.now(')) {
        violations.add('${file.path}: pass the current time into domain logic');
      }
      if (const LineSplitter().convert(source).length > 800) {
        violations.add('${file.path}: over 800 lines');
      }
      for (final uri in dependencies) {
        if (!uri.startsWith('dart:') && !uri.startsWith('package:')) {
          violations.add('${file.path}: use a package import for $uri');
        }
        if (segments.first == 'ui' && uri.startsWith('package:drift/')) {
          violations.add('${file.path}: SQL access belongs in data');
        }
      }
    }
  });

  test('new dependency cycles cannot enter the app', () {
    expect(importCycles(graph), isEmpty);
  });

  test('application files respect size, import and clock rules', () {
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('data and domain stay independent of presentation', () {
    for (final layer in ['data', 'domain']) {
      final reachable = reachableLibraries(graph, '$package$layer/');
      expect(
        reachable.where(
          (uri) =>
              uri.startsWith('${package}ui/') ||
              uri.startsWith('${package}l10n/') ||
              uri.startsWith('${package}app/') ||
              uri == '${package}main.dart',
        ),
        isEmpty,
        reason: 'Presentation dependencies reachable from $layer',
      );
    }
  });

  test('domain stays independent of Flutter, I/O and storage', () {
    final reachable = reachableLibraries(graph, '${package}domain/');
    expect(
      reachable.where(
        (uri) =>
            uri.startsWith('package:flutter/') ||
            uri == 'dart:ui' ||
            uri == 'dart:io' ||
            uri.startsWith('package:drift/') ||
            uri.startsWith('${package}data/'),
      ),
      isEmpty,
    );
  });
}
