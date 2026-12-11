import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/ui/shell/incoming_navigation.dart';

void main() {
  late ValueNotifier<bool> ready;
  late StreamController<String> arrivals;
  late Completer<String?> launch;
  late List<String> opened;
  late Completer<void> first;
  late IncomingNavigation navigation;

  setUp(() {
    ready = ValueNotifier(false);
    arrivals = StreamController.broadcast(sync: true);
    launch = Completer();
    first = Completer();
    opened = [];
    navigation = IncomingNavigation(
      arrivals: arrivals.stream,
      takeLaunch: () => launch.future,
      journal: ready,
      ready: () => ready.value,
      open: (text) async {
        opened.add(text);
        if (text == 'bad') throw const FormatException('bad link');
        if (opened.length == 1) await first.future;
      },
    );
    addTearDown(arrivals.close);
    addTearDown(ready.dispose);
  });

  test(
    'two arrivals during startup wait for the journal and the launch route',
    () async {
      addTearDown(navigation.dispose);
      arrivals.add('one');
      arrivals.add('two');
      launch.complete('launch');
      await pumpEventQueue();
      expect(opened, isEmpty);
      ready.value = true;
      expect(opened, ['launch']);
      arrivals.add('three');
      ready.value = false;
      first.complete();
      await pumpEventQueue();
      expect(opened, ['launch']);
      ready.value = true;
      await pumpEventQueue();
      expect(opened, ['launch', 'one', 'two', 'three']);
    },
  );

  test('disposal before launch ignores pending and late links', () async {
    ready.value = true;
    arrivals.add('one');
    navigation.dispose();
    launch.complete('late');
    arrivals.add('two');
    await pumpEventQueue();
    expect(opened, isEmpty);
    expect(arrivals.hasListener, isFalse);
  });

  test('closing the shell during navigation drops the next arrival', () async {
    launch.complete(null);
    ready.value = true;
    arrivals.add('one');
    arrivals.add('two');
    await pumpEventQueue();
    expect(opened, ['one']);
    navigation.dispose();
    first.complete();
    await pumpEventQueue();
    expect(opened, ['one']);
  });

  test('a failed launch or route cannot strand subsequent links', () async {
    addTearDown(navigation.dispose);
    ready.value = true;
    arrivals.add('bad');
    arrivals.add('  ');
    arrivals.add('good');
    launch.completeError(StateError('unavailable'));
    await pumpEventQueue();
    expect(opened, ['bad', 'good']);
  });
}
