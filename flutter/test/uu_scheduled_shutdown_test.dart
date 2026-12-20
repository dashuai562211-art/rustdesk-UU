import 'package:flutter/material.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/mobile/widgets/uu_scheduled_shutdown.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

final _sent = <String>[];

class _Binding extends Fake implements RustdeskImpl {
  @override
  String translate({required String name, required String locale, dynamic hint}) =>
      name;

  @override
  Future<void> sessionInputString(
      {required UuidValue sessionId, required String value, dynamic hint}) async {
    _sent.add(value);
  }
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

  @override
  UuidValue get sessionId =>
      UuidValue('00000000-0000-0000-0000-000000000000');

  @override
  void inputKey(String name, {bool? down, bool? press}) {
    _sent.add('${ctrl ? 'Ctrl+' : ''}${command ? 'Win+' : ''}$name');
  }
}

void main() {
  setUp(() {
    _sent.clear();
    platformFFI.setBindingForTesting(_Binding());
  });

  Future<void> openDialog(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showUuScheduledShutdownDialog(context, _Input()),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('types a shutdown in 3 hours into the Run box', (tester) async {
    await openDialog(tester);
    await tester.tap(find.text('3 h'));
    await tester.pump();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));

    expect(_sent, [
      'Win+VK_R',
      'cmd /c shutdown -a & shutdown -s -t 10800',
      'VK_RETURN',
    ]);
  });

  testWidgets('cancel scheduled shutdown types shutdown -a', (tester) async {
    await openDialog(tester);
    await tester.tap(find.text('Cancel scheduled shutdown'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));

    expect(_sent, ['Win+VK_R', 'shutdown -a', 'VK_RETURN']);
  });
}
