import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/widgets/uu_remote_toolbar.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final handle = find.descendant(
    of: find.byType(UuCanvasDragHandle),
    matching: find.byType(GestureDetector),
  );

  Future<void> showHandle(
    WidgetTester tester,
    Rect imageBounds, {
    EdgeInsets covered = EdgeInsets.zero,
    VoidCallback? onReset,
  }) {
    return tester.pumpWidget(MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 360,
          height: 300,
          child: UuCanvasDragHandle(
            imageBounds: imageBounds,
            covered: covered,
            onDrag: (_) {},
            onReset: onReset ?? () {},
          ),
        ),
      ),
    ));
  }

  testWidgets('drag handle follows the top edge of the remote image',
      (tester) async {
    await showHandle(tester, const Rect.fromLTWH(40, 100, 200, 100));
    expect(tester.getCenter(handle), const Offset(140, 100));

    await showHandle(tester, const Rect.fromLTWH(80, 160, 220, 110));
    expect(tester.getCenter(handle), const Offset(190, 160));
  });

  testWidgets('drag handle can reset an image panned under the shortcut panel',
      (tester) async {
    var resetCount = 0;
    await showHandle(
      tester,
      const Rect.fromLTWH(-300, -200, 220, 110),
      covered: const EdgeInsets.only(left: 88, top: 48),
      onReset: () => resetCount++,
    );
    expect(tester.getTopLeft(handle), const Offset(88, 48));

    await tester.tap(handle);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(handle);
    await tester.pump(const Duration(milliseconds: 60));
    expect(resetCount, 1);
  });
}
