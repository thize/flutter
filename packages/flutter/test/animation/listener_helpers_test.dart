// Copyright 2014 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AnimationLocalStatusListenersMixin with AnimationLazyListenerMixin - removing unregistered listener is no-op', () {
    final uut = _TestAnimationLocalStatusListeners();
    void fakeListener(AnimationStatus status) {}
    uut.removeStatusListener(fakeListener);
    expect(uut.callsToStart, 0);
    expect(uut.callsToStop, 0);
  });

  test('AnimationLocalListenersMixin with AnimationLazyListenerMixin - removing unregistered listener is no-op', () {
    final uut = _TestAnimationLocalListeners();
    void fakeListener() {}
    uut.removeListener(fakeListener);
    expect(uut.callsToStart, 0);
    expect(uut.callsToStop, 0);
  });

  test('AnimationLocalListenersMixin ref-counts duplicate listeners', () {
    final uut = _TestAnimationLocalListeners();
    var count = 0;
    void listener() {
      count += 1;
    }

    uut.addListener(listener);
    uut.addListener(listener);
    expect(uut.callsToStart, 1);
    expect(uut.callsToStop, 0);

    uut.notify();
    expect(count, 1);

    uut.removeListener(listener);
    expect(uut.callsToStop, 0);

    uut.notify();
    expect(count, 2);

    uut.removeListener(listener);
    expect(uut.callsToStop, 1);

    // Extra removal is a no-op.
    uut.removeListener(listener);
    expect(uut.callsToStop, 1);

    uut.notify();
    expect(count, 2);
  });

  test('AnimationLocalListenersMixin ref-counts duplicates after hash promotion', () {
    final uut = _TestAnimationLocalListeners();
    final counts = List<int>.filled(12, 0);
    final listeners = List<VoidCallback>.generate(
      12,
      (int i) =>
          () => counts[i] += 1,
    );

    listeners.forEach(uut.addListener);
    uut.addListener(listeners[3]);
    uut.addListener(listeners[3]);
    expect(uut.callsToStart, 1);
    expect(uut.callsToStop, 0);

    uut.notify();
    expect(counts, everyElement(1));

    uut.removeListener(listeners[3]);
    uut.removeListener(listeners[3]);
    uut.notify();
    expect(counts, everyElement(2));

    uut.removeListener(listeners[3]);
    uut.notify();
    expect(counts[3], 2);
    expect(counts[0], 3);
    expect(counts[11], 3);

    for (var i = 0; i < listeners.length; i += 1) {
      if (i != 3) {
        uut.removeListener(listeners[i]);
      }
    }
    expect(uut.callsToStop, 1);
  });

  for (final size in <int>[4, 20, 100]) {
    test(
      'AnimationLocalListenersMixin preserves order under re-entrant remove/add churn (size=$size)',
      () {
        final uut = _TestAnimationLocalListeners();
        final log = <int>[];
        final listeners = List<VoidCallback>.filled(size, () {});
        for (var i = 0; i < size; i += 1) {
          late final VoidCallback cb;
          cb = () {
            log.add(i);
            uut.removeListener(cb);
            uut.addListener(cb);
          };
          listeners[i] = cb;
          uut.addListener(cb);
        }

        final expectedOrder = List<int>.generate(size, (int i) => i);
        for (var tick = 0; tick < 5; tick += 1) {
          log.clear();
          uut.notify();
          expect(log, expectedOrder);
        }
        expect(uut.callsToStart, 1);
        expect(uut.callsToStop, 0);
      },
    );
  }

  test('AnimationLocalListenersMixin handles nested notifyListeners with mutations', () {
    final uut = _TestAnimationLocalListeners();
    final log = <String>[];
    var recursed = false;

    void lateListener() {
      log.add('late');
    }

    late final VoidCallback listener1;
    void listener2() {
      log.add('l2');
    }

    void listener3() {
      log.add('l3');
    }

    listener1 = () {
      log.add('l1');
      if (!recursed) {
        recursed = true;
        uut.removeListener(listener2);
        uut.addListener(lateListener);
        uut.notify();
      }
    };

    uut.addListener(listener1);
    uut.addListener(listener2);
    uut.addListener(listener3);

    uut.notify();
    // Outer pass sees listener1 -> inner pass runs listener1, listener3, late ->
    // outer pass skips removed listener2 and invokes listener3 (not late).
    expect(log, <String>['l1', 'l1', 'l3', 'late', 'l3']);

    log.clear();
    uut.notify();
    expect(log, <String>['l1', 'l3', 'late']);
  });

  test(
    'AnimationLocalListenersMixin clearListeners inside notifyListeners skips remaining listeners',
    () {
      final uut = _TestAnimationLocalListeners();
      final log = <String>[];

      void afterClear() {
        log.add('afterClear');
      }

      void clearingListener() {
        log.add('clear');
        uut.clear();
        // Registering a new listener during the same pass must not fire immediately.
        uut.addListener(afterClear);
      }

      void skippedListener() {
        log.add('skipped');
      }

      uut.addListener(clearingListener);
      uut.addListener(skippedListener);

      uut.notify();
      expect(log, <String>['clear']);

      log.clear();
      uut.notify();
      expect(log, <String>['afterClear']);
    },
  );

  test('AnimationLocalListenersMixin reports throwing listener and continues notifying', () {
    final uut = _TestAnimationLocalListeners();
    final reported = <FlutterErrorDetails>[];
    final FlutterExceptionHandler? oldOnError = FlutterError.onError;
    FlutterError.onError = reported.add;
    addTearDown(() => FlutterError.onError = oldOnError);

    final log = <String>[];
    uut.addListener(() => log.add('before'));
    uut.addListener(() {
      log.add('throw');
      throw StateError('boom');
    });
    uut.addListener(() => log.add('after'));

    uut.notify();
    expect(log, <String>['before', 'throw', 'after']);
    expect(reported, hasLength(1));
    expect(reported.single.exception, isA<StateError>());
    expect(reported.single.library, 'animation library');
    expect(reported.single.informationCollector, isNotNull);
    final List<DiagnosticsNode> info = reported.single.informationCollector!().toList();
    expect(info, hasLength(1));
    expect(info.single.name, contains('_TestAnimationLocalListeners'));
  });
}

class _TestAnimationLocalStatusListeners
    with AnimationLocalStatusListenersMixin, AnimationLazyListenerMixin {
  int callsToStart = 0;
  int callsToStop = 0;

  @override
  void didStartListening() {
    callsToStart += 1;
  }

  @override
  void didStopListening() {
    callsToStop += 1;
  }
}

class _TestAnimationLocalListeners with AnimationLocalListenersMixin, AnimationLazyListenerMixin {
  int callsToStart = 0;
  int callsToStop = 0;

  void notify() => notifyListeners();

  void clear() => clearListeners();

  @override
  void didStartListening() {
    callsToStart += 1;
  }

  @override
  void didStopListening() {
    callsToStop += 1;
  }
}
