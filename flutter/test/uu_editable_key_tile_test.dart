import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/widgets/uu_side_keys.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget tile(String label,
      {VoidCallback? onDelete, ValueChanged<String>? onMove}) {
    return UuEditableKeyTile<String>(
      item: label,
      deleteLabel: 'Delete',
      onDelete: onDelete ?? () {},
      onMove: onMove ?? (_) {},
      child: SizedBox(
        width: 72,
        height: 44,
        child: ColoredBox(
          color: Colors.blueGrey,
          child: Center(child: Text(label)),
        ),
      ),
    );
  }

  testWidgets('delete badge removes a shortcut in place', (tester) async {
    var showFirst = true;
    await tester.pumpWidget(MaterialApp(
      home: StatefulBuilder(
        builder: (context, setState) => Row(
          children: [
            if (showFirst)
              tile('Esc', onDelete: () => setState(() => showFirst = false)),
            tile('Tab'),
          ],
        ),
      ),
    ));

    await tester.tap(find.byTooltip('Delete').first);
    await tester.pump();

    expect(find.text('Esc'), findsNothing);
    expect(find.text('Tab'), findsOneWidget);
  });

  testWidgets('a long press can drag one shortcut onto another',
      (tester) async {
    String? moved;
    await tester.pumpWidget(MaterialApp(
      home: Row(
        children: [
          tile('Esc'),
          tile('Tab', onMove: (source) => moved = source),
        ],
      ),
    ));

    final target = tester.getCenter(find.text('Tab'));
    final gesture = await tester.startGesture(tester.getCenter(find.text('Esc')));
    await tester.pump(kLongPressTimeout);
    await gesture.moveTo(target);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(moved, 'Esc');
  });
}
