import 'package:flutter/material.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/mobile/widgets/uu_side_keys.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Binding extends Fake implements RustdeskImpl {
  @override
  String mainGetLocalOption({required String key, dynamic hint}) {
    if (key == 'uu-side-key-layout') return '["VK_TAB"]';
    if (key == 'uu-custom-shortcuts') {
      return '[{"name":"Other command","key":"VK_F1"}]';
    }
    return '';
  }

  @override
  String translate({required String name, required String locale, dynamic hint}) =>
      name;
}

class _Input extends Fake implements InputModel {
  @override
  bool ctrl = false;
  @override
  bool alt = false;
  @override
  bool shift = false;
  @override
  bool command = false;

  final keys = <(String, bool, bool, bool, bool)>[];

  @override
  void inputKey(String name, {bool? down, bool? press}) {
    keys.add((name, ctrl, alt, shift, command));
  }
}

void main() {
  setUp(() => platformFFI.setBindingForTesting(_Binding()));

  Future<void> showRail(WidgetTester tester, _Input input, double height) {
    var collapsed = false;
    return tester.pumpWidget(MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          height: height,
          child: StatefulBuilder(builder: (context, setState) {
            void toggle() => setState(() => collapsed = !collapsed);
            if (collapsed) {
              return Align(
                alignment: Alignment.bottomLeft,
                child: UuSideKeysExpandButton(onPressed: toggle),
              );
            }
            return UuSideKeys(
              inputModel: input,
              isMac: false,
              vertical: true,
              showShortcuts: true,
              onPcKeyboard: () {},
              onAddCommand: () {},
              onCollapse: toggle,
            );
          }),
        ),
      ),
    ));
  }

  testWidgets('collapse stays at the bottom while the left panel scrolls',
      (tester) async {
    await showRail(tester, _Input(), 240);
    final collapse = find.text('Hide toolbar');
    final footer = tester.getBottomLeft(collapse);
    await tester.scrollUntilVisible(find.text('Task Manager'), 120);

    expect(tester.getBottomLeft(collapse), footer);
    await tester.tap(collapse);
    await tester.pump();
    expect(find.byType(ListView), findsNothing);

    await tester.tap(find.byTooltip('Show Toolbar'));
    await tester.pump();
    expect(find.text('Esc'), findsOneWidget);
    expect(tester.getBottomLeft(collapse), footer);
  });

  testWidgets('left panel shows the presets and sends Ctrl Alt A for WeChat',
      (tester) async {
    final input = _Input();
    await showRail(tester, input, 600);
    for (final label in [
      'Esc',
      'Ctrl',
      'Shift',
      'Alt',
      'Win',
      'Del',
      '微信截图',
      'Copy',
      'Paste',
      'Undo',
      'Select All',
      'Switch window',
      'Task Manager',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.byIcon(Icons.keyboard_return), findsOneWidget);
    expect(find.byIcon(Icons.backspace_outlined), findsOneWidget);
    expect(find.text('Tab'), findsNothing);
    expect(find.text('Other command'), findsNothing);

    await tester.tap(find.text('微信截图'));
    expect(input.keys, [('VK_A', true, true, false, false)]);
  });
}
