import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/remote_input.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

class _Binding extends Fake implements RustdeskImpl {
  final pointerScales = <num>[];

  @override
  Future<void> sessionSendPointer(
      {required SessionID sessionId, required String msg, dynamic hint}) async {
    pointerScales.add(jsonDecode(msg)['v']['v'] as num);
  }
}

class _Peer extends Fake implements FfiModel {
  @override
  bool get touchMode => false;

  @override
  bool get isPeerAndroid => false;
}

class _Cursor extends Fake implements CursorModel {
  @override
  bool isInRemoteRect(Offset pos) => false;
}

class _Canvas extends Fake implements CanvasModel {
  double zoom = 1;

  @override
  bool get locked => false;

  @override
  void updateScale(double factor, Offset focalPoint) {
    zoom *= factor;
  }
}

class _Input extends Fake implements InputModel {
  final wheelSteps = <int>[];

  @override
  Future<void> scroll(int y) async => wheelSteps.add(y);

  @override
  Future<void> sendMouse(String type, MouseButtons button) async {}
}

class _Session extends Fake implements FFI {
  @override
  final sessionId = Uuid().v4obj();

  @override
  final ffiModel = _Peer();

  @override
  final cursorModel = _Cursor();

  @override
  final _Canvas canvasModel = _Canvas();

  @override
  final _Input inputModel = _Input();
}

void main() {
  Future<(_Session, _Binding)> showRemoteScreen(WidgetTester tester) async {
    final previousIsMobile = isMobile;
    isMobile = true;
    addTearDown(() => isMobile = previousIsMobile);
    final binding = _Binding();
    platformFFI.setBindingForTesting(binding);
    final session = _Session();
    await tester.pumpWidget(MaterialApp(
      home: RawTouchGestureDetectorRegion(
        ffi: session,
        child: const ColoredBox(color: Colors.black),
      ),
    ));
    return (session, binding);
  }

  testWidgets('staggered movements of close fingers scroll without zooming',
      (tester) async {
    final (session, binding) = await showRemoteScreen(tester);
    final first = await tester.startGesture(const Offset(240, 140));
    final second = await tester.startGesture(const Offset(240, 174));
    for (var i = 0; i < 19; i++) {
      await first.moveBy(const Offset(0, 2));
      await second.moveBy(const Offset(0, 2));
    }

    // One touch event arrives before its partner catches up.
    await second.moveBy(const Offset(0, 12));
    await first.moveBy(const Offset(0, 12));
    // The two fingers also drift apart while they keep scrolling.
    await first.moveBy(const Offset(-26, 12));
    await second.moveBy(const Offset(26, 12));

    expect(session.inputModel.wheelSteps, isNotEmpty);
    expect(session.inputModel.wheelSteps.every((steps) => steps > 0), isTrue);
    expect(session.canvasModel.zoom, 1);
    expect(binding.pointerScales.where((value) => value != 0), isEmpty);

    await first.up();
    await second.up();
    await tester.pump(const Duration(milliseconds: 350));
  });

  testWidgets('moving two fingers apart zooms without sending mouse wheel events',
      (tester) async {
    final (session, _) = await showRemoteScreen(tester);
    final first = await tester.startGesture(const Offset(240, 180));
    final second = await tester.startGesture(const Offset(335, 180));
    for (var i = 0; i < 6; i++) {
      await first.moveBy(const Offset(-9, 0));
      await second.moveBy(const Offset(9, 0));
    }

    expect(session.canvasModel.zoom, greaterThan(1));
    expect(session.inputModel.wheelSteps, isEmpty);

    await first.up();
    await second.up();
    await tester.pump(const Duration(milliseconds: 350));
  });
}
