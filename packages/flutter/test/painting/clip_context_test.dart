// Copyright 2014 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'dart:ui' show ClipOp;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingCanvas implements Canvas {
  final List<String> calls = <String>[];

  @override
  void save() => calls.add('save');

  @override
  void saveLayer(Rect? bounds, Paint paint) => calls.add('saveLayer:$bounds');

  @override
  void restore() => calls.add('restore');

  @override
  void clipPath(Path path, {bool doAntiAlias = true}) => calls.add('clipPath:$doAntiAlias');

  @override
  void clipRRect(RRect rrect, {bool doAntiAlias = true}) => calls.add('clipRRect:$doAntiAlias');

  @override
  void clipRSuperellipse(RSuperellipse rsuperellipse, {bool doAntiAlias = true}) =>
      calls.add('clipRSuperellipse:$doAntiAlias');

  @override
  void clipRect(Rect rect, {ClipOp clipOp = ClipOp.intersect, bool doAntiAlias = true}) =>
      calls.add('clipRect:$doAntiAlias');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestClipContext extends ClipContext {
  _TestClipContext(this.canvas);

  @override
  final _RecordingCanvas canvas;
}

void main() {
  const bounds = Rect.fromLTWH(0, 0, 100, 100);
  final path = Path()..addRect(bounds);
  final rrect = RRect.fromRectAndRadius(bounds, const Radius.circular(8));
  final rse = RSuperellipse.fromRectAndRadius(bounds, const Radius.circular(8));

  for (final Clip clip in Clip.values) {
    final List<String> expectedSuffix = switch (clip) {
      Clip.antiAliasWithSaveLayer => <String>['saveLayer:$bounds', 'paint', 'restore', 'restore'],
      _ => <String>['paint', 'restore'],
    };
    List<String> expectedFor(String op) {
      return switch (clip) {
        Clip.none => <String>['save', ...expectedSuffix],
        Clip.hardEdge => <String>['save', '$op:false', ...expectedSuffix],
        Clip.antiAlias ||
        Clip.antiAliasWithSaveLayer => <String>['save', '$op:true', ...expectedSuffix],
      };
    }

    test('ClipContext clip methods match expected calls for $clip', () {
      final canvas = _RecordingCanvas();
      final context = _TestClipContext(canvas);

      context.clipPathAndPaint(path, clip, bounds, () => canvas.calls.add('paint'));
      expect(canvas.calls, expectedFor('clipPath'));
      canvas.calls.clear();

      context.clipRRectAndPaint(rrect, clip, bounds, () => canvas.calls.add('paint'));
      expect(canvas.calls, expectedFor('clipRRect'));
      canvas.calls.clear();

      context.clipRSuperellipseAndPaint(rse, clip, bounds, () => canvas.calls.add('paint'));
      expect(canvas.calls, expectedFor('clipRSuperellipse'));
      canvas.calls.clear();

      context.clipRectAndPaint(bounds, clip, bounds, () => canvas.calls.add('paint'));
      expect(canvas.calls, expectedFor('clipRect'));
    });
  }
}
