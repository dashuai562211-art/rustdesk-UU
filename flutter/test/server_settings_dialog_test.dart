import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/widgets/dialog.dart';

void main() {
  testWidgets('server settings text fields preserve literal input',
      (tester) async {
    final controller = TextEditingController(text: 'AbCdR1c1E=');
    addTearDown(controller.dispose);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: serverSettingsTextFormField(
          label: 'Key',
          controller: controller,
          errorMsg: '',
          autofocus: true,
        ),
      ),
    ));

    final textField = tester.widget<TextField>(find.byType(TextField));

    expect(textField.controller, controller);
    expect(textField.autofocus, isTrue);
    expect(textField.keyboardType, TextInputType.visiblePassword);
    expect(textField.textCapitalization, TextCapitalization.none);
    expect(textField.autocorrect, isFalse);
    expect(textField.enableSuggestions, isFalse);
    expect(textField.smartDashesType, SmartDashesType.disabled);
    expect(textField.smartQuotesType, SmartQuotesType.disabled);
    expect(textField.enableIMEPersonalizedLearning, isFalse);
    expect(
      textField.spellCheckConfiguration,
      const SpellCheckConfiguration.disabled(),
    );
  });

  testWidgets('pasting a relay address replaces only that server field',
      (tester) async {
    const address = '[2001:db8::1]:21117';
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': ' $address\n'};
      return null;
    });
    addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    final id = TextEditingController(text: 'id.example.test');
    final relay = TextEditingController(text: 'old.example.test');
    addTearDown(id.dispose);
    addTearDown(relay.dispose);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            serverSettingsTextFormField(
              label: 'ID Server',
              controller: id,
              errorMsg: '',
              showPasteButton: true,
            ),
            serverSettingsTextFormField(
              label: 'Relay Server',
              controller: relay,
              errorMsg: '',
              showPasteButton: true,
            ),
          ],
        ),
      ),
    ));

    await tester.tap(find.descendant(
      of: find.byType(TextFormField).last,
      matching: find.byTooltip('Paste'),
    ));
    await tester.pump();

    expect(id.text, 'id.example.test');
    expect(relay.text, address);
  });
}
