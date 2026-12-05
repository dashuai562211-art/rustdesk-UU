import 'dart:math';

import 'package:flutter/gestures.dart';

enum TwoFingerMode { undecided, scroll, zoom }

class TwoFingerGesture {
  static const _scrollDistance = 10.0;
  static const _commonScrollDistance = 4.0;
  static const _pinchDistance = 12.0;
  static const _pinchFraction = 0.15;

  final _fingers = <int, _Finger>{};
  TwoFingerMode _mode = TwoFingerMode.undecided;
  double? _lastZoomSpan;

  void track(PointerEvent event) {
    if (event is PointerMoveEvent) {
      _fingers[event.pointer]?.position = event.localPosition;
      return;
    }
    if (event is PointerDownEvent) {
      _fingers[event.pointer] = _Finger(event.localPosition);
    } else {
      _fingers.remove(event.pointer);
    }
    // When the pair changes, any finger that stays gets a fresh origin.
    _mode = TwoFingerMode.undecided;
    _lastZoomSpan = null;
    for (final finger in _fingers.values) {
      finger.origin = finger.position;
    }
  }

  TwoFingerMode decide() {
    if (_fingers.length != 2) return TwoFingerMode.undecided;
    if (_mode != TwoFingerMode.undecided) return _mode;

    final first = _fingers.values.first;
    final second = _fingers.values.last;
    final firstTravel = first.position - first.origin;
    final secondTravel = second.position - second.origin;
    final centerTravel = (firstTravel + secondTravel) / 2;
    final startSpan = (first.origin - second.origin).distance;
    final spanChange =
        ((first.position - second.position).distance - startSpan).abs();

    // A single moving finger can briefly change the span during a scroll.
    // Require separation to dominate translation before treating it as a pinch.
    final pinchDominates = spanChange > 2.2 * centerTravel.distance;
    final bothScrollVertically = firstTravel.dy * secondTravel.dy > 0 &&
        min(firstTravel.dy.abs(), secondTravel.dy.abs()) >=
            _commonScrollDistance &&
        centerTravel.dy.abs() >= _scrollDistance;
    if (bothScrollVertically && !pinchDominates) {
      _mode = TwoFingerMode.scroll;
    } else if (spanChange >= max(_pinchDistance, startSpan * _pinchFraction)) {
      // A horizontal pinch can start with one finger anchored. The same
      // motion vertically is also the start of a staggered scroll.
      final horizontalPinch =
          centerTravel.dx.abs() > 2 * centerTravel.dy.abs() &&
              spanChange >= 1.75 * centerTravel.distance;
      if (pinchDominates || horizontalPinch) _mode = TwoFingerMode.zoom;
    }
    return _mode;
  }

  double? takeZoomFactor() {
    if (_mode != TwoFingerMode.zoom) return null;
    final span = (_fingers.values.first.position - _fingers.values.last.position)
        .distance;
    if (span < 1) return null;

    final previous = _lastZoomSpan;
    _lastZoomSpan = span;
    // Start scaling from the frame that confirmed the pinch.
    return previous == null || previous == span ? null : span / previous;
  }
}

class _Finger {
  _Finger(this.position) : origin = position;

  Offset position;
  Offset origin;
}
