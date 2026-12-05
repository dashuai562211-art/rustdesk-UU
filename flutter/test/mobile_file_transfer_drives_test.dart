import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/mobile/pages/file_manager_page.dart';
import 'package:flutter_hbb/models/file_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:uuid/uuid.dart';

class _FileBinding extends Fake implements RustdeskImpl {
  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;
}

class _RemoteFfi extends Fake implements FFI {}

void main() {
  testWidgets('This PC opens another Windows drive while selecting downloads',
      (tester) async {
    platformFFI.setBindingForTesting(_FileBinding());
    final session = UuidValue('00000000-0000-0000-0000-000000000000');
    final ffi = _RemoteFfi();
    final requests = <String>[];
    late final FileFetcher fetcher;
    fetcher = FileFetcher(() => session, readRemoteDirectory: (_, folder, __) {
      requests.add(folder);
      final entries = folder == '/'
          ? [
              for (final drive in ['C:', 'D:'])
                {'name': drive, 'entry_type': 3, 'modified_time': 0, 'size': 0},
            ]
          : [
              {
                'name': 'Transfer from D.txt',
                'entry_type': 4,
                'modified_time': 0,
                'size': 20,
              },
            ];
      fetcher.tryCompleteTask(
        jsonEncode({'id': 0, 'path': folder, 'entries': entries}),
        'false',
      );
      return Future<void>.value();
    });
    final controller = FileController(
      isLocal: false,
      getSessionID: () => session,
      rootState: WeakReference(ffi),
      jobController: JobController(() => session, () => null),
      fileFetcher: fetcher,
      getOtherSideDirectoryData: () =>
          DirectoryData(FileDirectory(), DirectoryOptions()),
    );
    controller.options.value
      ..isWindows = true
      ..home = r'C:\Users\Owner';
    controller.directory.value = FileDirectory()..path = r'C:\Users\Owner';

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FileManagerView(
          controller: controller,
          selectMode: SelectMode.remote.obs,
        ),
      ),
    ));

    final thisPc = find.text('This PC');
    expect(thisPc, findsOneWidget);
    await tester.tap(thisPc);
    await tester.pumpAndSettle();
    expect(find.text('C:'), findsOneWidget);
    expect(find.text('D:'), findsOneWidget);

    await tester.tap(find.text('D:'));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();

    expect(requests, ['/', r'D:\']);
    expect(find.text('Transfer from D.txt'), findsOneWidget);
  });
}
