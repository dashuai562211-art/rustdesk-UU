import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../common.dart';
import '../../consts.dart';
import '../../models/file_model.dart';
import '../../models/model.dart';
import '../../utils/android_documents.dart';
import '../../utils/download_paths.dart';

class PhoneFileSelection {
  PhoneFileSelection._(this._directory, this.items);

  final Directory _directory;
  final SelectedItems items;

  Future<void> dispose() async {
    try {
      await _directory.delete(recursive: true);
    } on FileSystemException {
      if (await _directory.exists()) rethrow;
    }
  }
}

Future<PhoneFileSelection?> pickPhoneFiles(FFI ffi) async {
  final picked = await ffi.invokeMethodWithResult<List<dynamic>>(
      AndroidChannel.kPickImportFiles);
  if (picked == null || picked.isEmpty) return null;

  final files = <({String uri, String name})>[];
  final names = <String>{};
  final isWindows = ffi.ffiModel.isPeerWindows;
  for (final file in picked) {
    if (file is! Map) throw FormatException(translate('Failed'));
    final uri = file['uri'];
    final name = file['name'];
    if (uri is! String || Uri.tryParse(uri)?.isScheme('content') != true) {
      throw FormatException(translate('Failed'));
    }
    if (name is! String || !_validPhoneFileName(name, isWindows)) {
      throw FormatException(translate('Invalid file name'));
    }
    if (!names.add(name.toLowerCase())) {
      throw FormatException('${translate('Already exists')}: $name');
    }
    files.add((uri: uri, name: name));
  }

  final workspace = Directory(await AndroidDocuments.workspace());
  final staged = await workspace.createTemp('.rustdesk-send-');
  final selection = PhoneFileSelection._(staged, SelectedItems(isLocal: true));
  try {
    for (final file in files) {
      final destination = PathUtil.join(staged.path, file.name, false);
      final imported = await ffi.invokeMethod(AndroidChannel.kImportFile, {
        'uri': file.uri,
        'path': destination,
        'overwrite': false,
      });
      if (!imported) throw StateError(translate('Failed'));
      final stat = await File(destination).stat();
      if (stat.type != FileSystemEntityType.file) {
        throw StateError(translate('Failed'));
      }
      selection.items.add(Entry()
        ..name = file.name
        ..path = destination
        ..size = stat.size
        ..modifiedTime = stat.modified.millisecondsSinceEpoch ~/ 1000);
    }
  } catch (_) {
    try {
      await selection.dispose();
    } catch (error) {
      debugPrint('Failed to clean up staged phone files: $error');
    }
    rethrow;
  }
  return selection;
}

final _windowsDeviceName = RegExp(
  r'^(con|prn|aux|nul|com[1-9¹²³]|lpt[1-9¹²³]|conin\$|conout\$)$',
  caseSensitive: false,
);
final _windowsControlCharacter = RegExp(r'[\x00-\x1f]');

bool _validPhoneFileName(String name, bool isWindows) {
  if (!DownloadPaths.validName(name, windows: isWindows)) return false;
  return !isWindows ||
      (!_windowsControlCharacter.hasMatch(name) &&
          !_windowsDeviceName.hasMatch(name.split('.').first.trimRight()));
}
