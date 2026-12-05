import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_breadcrumb/flutter_breadcrumb.dart';
import 'package:flutter_hbb/mobile/widgets/phone_file_picker.dart';
import 'package:flutter_hbb/models/file_model.dart';
import 'package:get/get.dart';
import 'package:uuid/uuid.dart';

import '../../common.dart';
import '../../common/widgets/dialog.dart';
import '../../consts.dart';
import '../../models/model.dart';
import '../../utils/android_documents.dart';

class FileManagerPage extends StatefulWidget {
  FileManagerPage(
      {Key? key,
      required this.id,
      this.loginMethod = '',
      this.password,
      this.isSharedPassword,
      this.forceRelay,
      this.connToken,
      this.fromRemoteSession = false})
      : super(key: key);
  final String id;
  final String loginMethod;
  final String? password;
  final bool? isSharedPassword;
  final bool? forceRelay;
  final String? connToken;
  final bool fromRemoteSession;

  @override
  State<StatefulWidget> createState() => _FileManagerPageState();
}

enum SelectMode { local, remote, none }

extension SelectModeEq on SelectMode {
  bool eq(bool? currentIsLocal) {
    if (currentIsLocal == null) {
      return false;
    }
    if (currentIsLocal) {
      return this == SelectMode.local;
    } else {
      return this == SelectMode.remote;
    }
  }
}

extension SelectModeExt on Rx<SelectMode> {
  void toggle(bool currentIsLocal) {
    switch (value) {
      case SelectMode.local:
        value = SelectMode.none;
        break;
      case SelectMode.remote:
        value = SelectMode.none;
        break;
      case SelectMode.none:
        if (currentIsLocal) {
          value = SelectMode.local;
        } else {
          value = SelectMode.remote;
        }
        break;
    }
  }
}

class _PhoneTransferBatch {
  _PhoneTransferBatch(this.destination, {this.upload});

  final String destination;
  final PhoneFileSelection? upload;
  final files = <int, Entry>{};
  bool dispatching = true;
  bool canceled = false;
  bool dispatchFailed = false;

  bool get isDownload => upload == null;
}

class _FileManagerPageState extends State<FileManagerPage> {
  late final FFI _ffi;
  final _overlayKeyState = OverlayKeyState();

  FileModel get model => _ffi.fileModel;
  final selectMode = SelectMode.none.obs;

  var showLocal = true;

  FileController get currentFileController =>
      showLocal ? model.localController : model.remoteController;
  FileDirectory get currentDir => currentFileController.directory.value;
  DirectoryOptions get currentOptions => currentFileController.options.value;
  final _uniqueKey = UniqueKey();
  final _stagedUploads = <PhoneFileSelection>{};
  PhoneFileSelection? _phoneFiles;
  _PhoneTransferBatch? _phoneBatch;
  bool _phonePickerActive = false;

  Future<T> _runAndroidDocumentPicker<T>(Future<T> Function() action) async {
    _ffi.ffiModel.beginAndroidDocumentPicker();
    try {
      return await action();
    } finally {
      _ffi.ffiModel.endAndroidDocumentPicker();
    }
  }

  Future<void> _importFiles() async {
    var imported = 0;
    var failed = false;
    final importController = currentFileController;
    final importDirectory = currentDir.path;
    final importIsWindows = currentOptions.isWindows;
    try {
      final selectedFiles = await _runAndroidDocumentPicker(() =>
          _ffi.invokeMethodWithResult<List<dynamic>>(
              AndroidChannel.kPickImportFiles));
      if (selectedFiles == null || selectedFiles.isEmpty) return;

      for (final selected in selectedFiles) {
        final uri = (selected as Map<dynamic, dynamic>)['uri'] as String?;
        final selectedName = selected['name'] as String?;
        final name = selectedName?.replaceAll('\\', '/').split('/').last;
        if (uri == null ||
            name == null ||
            !PathUtil.validName(name, importIsWindows)) {
          failed = true;
          continue;
        }
        final destination =
          PathUtil.join(importDirectory, name, importIsWindows);
        var overwrite = false;
        if (await File(destination).exists()) {
          final overwriteResult = await model.showFileConfirmDialog(
              translate('Overwrite'), destination, false, false);
          if (overwriteResult == false) break;
          if (overwriteResult != true) continue;
          overwrite = true;
        }
        try {
          final success = await _ffi.invokeMethod(
              AndroidChannel.kImportFile,
              {'uri': uri, 'path': destination, 'overwrite': overwrite});
          if (success == true) {
            imported++;
          } else {
            failed = true;
          }
        } catch (e) {
          failed = true;
          debugPrint('Failed to import $name: $e');
        }
      }
    } catch (e) {
      failed = true;
      debugPrint('Failed to select files for import: $e');
    }
    await importController.refresh();
    if (failed) {
      showToast(translate('Failed'));
    } else if (imported > 0) {
      showToast(translate('Successful'));
    }
  }

  Future<void> _changeLocalStorage({required bool workspace}) async {
    try {
      final path = workspace
          ? await AndroidDocuments.workspace()
          : (await AndroidDocuments.selectFolder())?['path'] as String?;
      if (path == null || !mounted) return;
      final previousHome = model.localController.homePath;
      model.localController.homePath = path;
      try {
        if (await model.localController.openDirectory(path, isBack: true)) {
          model.localController.history.clear();
        } else {
          model.localController.homePath = previousHome;
        }
      } catch (_) {
        model.localController.homePath = previousHome;
        rethrow;
      }
    } catch (error) {
      showToast(error.toString());
    }
  }

  Future<void> _exportFile(Entry entry) async {
    try {
      final exported = await _runAndroidDocumentPicker(() => _ffi
          .invokeMethod(AndroidChannel.kExportFile, {'path': entry.path}));
      if (exported == true) {
        showToast(translate('Successful'));
      }
    } catch (e) {
      debugPrint('Failed to export ${entry.name}: $e');
      showToast(translate('Failed'));
    }
  }

  Future<void> _importFolder() async {
    final importController = currentFileController;
    final importDirectory = currentDir.path;
    final importIsWindows = currentOptions.isWindows;
    try {
      final picked = await _runAndroidDocumentPicker(() =>
          _ffi.invokeMethodWithResult<Map<dynamic, dynamic>>(
              AndroidChannel.kPickImportDirectory));
      if (picked == null || picked.isEmpty) return;
      final uri = picked['uri'] as String?;
      final name =
          (picked['name'] as String?)?.replaceAll('\\', '/').split('/').last;
      if (uri == null ||
          name == null ||
          name == '.' ||
          name == '..' ||
          !PathUtil.validName(name, importIsWindows)) {
        showToast(translate('Failed'));
        return;
      }
      final destination = PathUtil.join(importDirectory, name, importIsWindows);
      final destinationType = await FileSystemEntity.type(destination);
      var overwrite = false;
      if (destinationType == FileSystemEntityType.directory) {
        final overwriteResult = await model.showFileConfirmDialog(
            translate('Overwrite'), destination, false, false);
        if (overwriteResult != true) return;
        overwrite = true;
      } else if (destinationType != FileSystemEntityType.notFound) {
        showToast(translate('Failed'));
        return;
      }
      final success = await _ffi.invokeMethod(AndroidChannel.kImportDirectory,
          {'uri': uri, 'path': destination, 'overwrite': overwrite});
      if (success == true) {
        showToast(translate('Successful'));
      } else {
        showToast(translate('Failed'));
      }
    } catch (e) {
      debugPrint('Failed to import folder: $e');
      showToast(translate('Failed'));
    }
    await importController.refresh();
  }

  Future<void> _exportItems(SelectedItems items) async {
    await _exportPaths(items.items.map((e) => e.path));
  }

  Future<void> _exportLogs() async {
    final String home;
    try {
      home = await AndroidDocuments.workspace();
    } catch (error) {
      showToast(error.toString());
      return;
    }
    final appDir = PathUtil.join(home, appName, false);
    final paths = [
      PathUtil.join(appDir, 'Logs', false),
      PathUtil.join(appDir, 'ScreenRecord', false),
    ].where((p) => File(p).existsSync() || Directory(p).existsSync()).toList();
    await _exportPaths(paths, includeDocumentLogs: true);
  }

  Future<void> _exportPaths(Iterable<String> paths,
      {bool includeDocumentLogs = false}) async {
    try {
      final result = await _runAndroidDocumentPicker(() => _ffi
              .invokeMethodWithResult<Map<dynamic, dynamic>>(
                  AndroidChannel.kExportFiles, {
            'paths': paths.toList(),
            if (includeDocumentLogs) 'documentLogs': true,
          }));
      if (result == null) return;
      final exported = result['exported'] as int? ?? 0;
      final failed = result['failed'] as int? ?? 0;
      if (includeDocumentLogs && exported > 0 && failed > 0) {
        showToast('${translate('Successful')}: $exported, '
            '${translate('Failed')}: $failed');
      } else if (failed > 0 || (includeDocumentLogs && exported == 0)) {
        showToast(translate('Failed'));
      } else if (exported > 0) {
        showToast(translate('Successful'));
      }
    } catch (e) {
      debugPrint('Failed to export paths: $e');
      showToast(translate('Failed'));
    }
  }

  void _startTransfer() {
    _ffi.start(widget.id,
        isFileTransfer: true,
        loginMethod: widget.loginMethod,
        password: widget.password,
        isSharedPassword: widget.isSharedPassword,
        connToken: widget.connToken,
        forceRelay: widget.forceRelay);
  }

  @override
  void initState() {
    super.initState();
    _ffi = widget.fromRemoteSession ? FFI(Uuid().v4obj()) : gFFI;
    if (widget.fromRemoteSession) {
      _ffi.dialogManager
        ..setOverlayState(_overlayKeyState)
        ..onCloseConnection = _returnToRemote;
    } else {
      _startTransfer();
      _ffi.ffiModel.updateEventListener(_ffi.sessionId, widget.id);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _ffi.dialogManager.showLoading(translate('Connecting...'),
          onCancel: _ffi.dialogManager.closeConnectionRoute);
      if (widget.fromRemoteSession) _startTransfer();
    });
    WakelockManager.enable(_uniqueKey);
  }

  void _returnToRemote() {
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _closePage() async {
    if (!widget.fromRemoteSession) {
      clientClose(_ffi.sessionId, _ffi);
      return;
    }
    if (model.jobController.jobTable.any((job) =>
        job.state == JobState.inProgress || job.state == JobState.paused)) {
      final close = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(translate('Transfer file')),
          content: Text(translate('Are you sure to close the connection?')),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(translate('Cancel')),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(translate('Close')),
            ),
          ],
        ),
      );
      if (close != true) return;
    }
    _returnToRemote();
  }

  @override
  void dispose() {
    if (widget.fromRemoteSession) {
      _ffi.closed = true;
      _ffi.dialogManager.dismissAll();
    }
    final ready = _ffi.ffiModel.pi.version.isNotEmpty;
    final cleanup = widget.fromRemoteSession && !ready
        ? Future<void>.value()
        : model.close();
    if (_phoneFiles != null) _stagedUploads.add(_phoneFiles!);
    cleanup.whenComplete(() async {
      try {
        await _ffi.close();
        for (final selection in _stagedUploads) {
          await _disposePhoneFiles(selection);
        }
      } finally {
        _ffi.dialogManager.dismissAll();
        WakelockManager.disable(_uniqueKey);
      }
    });
    model.jobController.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final page = WillPopScope(
      onWillPop: () async {
        if (_phoneFiles != null) {
          _cancelPhoneUpload();
        } else if (selectMode.value != SelectMode.none) {
          if (!selectMode.value.eq(showLocal)) {
            setState(() => showLocal = selectMode.value == SelectMode.local);
          } else {
            _clearSelection();
          }
        } else if (widget.fromRemoteSession &&
            currentFileController.history.isEmpty) {
          await _closePage();
        } else {
          currentFileController.goBack();
        }
        return false;
      },
      child: Scaffold(
        // backgroundColor: MyTheme.grayBg,
        appBar: AppBar(
          leading: Row(children: [
            IconButton(
                tooltip: translate(widget.fromRemoteSession ? 'Back' : 'Close'),
                icon: Icon(
                    widget.fromRemoteSession ? Icons.arrow_back : Icons.close),
                onPressed: _closePage),
          ]),
          centerTitle: true,
          title: SegmentedButton<bool>(
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: [
              ButtonSegment(
                value: true,
                icon: const Icon(Icons.phone_android_sharp),
                label: Text(translate('Local')),
              ),
              ButtonSegment(
                value: false,
                icon: const Icon(Icons.screen_share),
                label: Text(translate('Remote')),
              ),
            ],
            selected: {showLocal},
            onSelectionChanged: _phoneFiles == null
                ? (selection) => setState(() => showLocal = selection.single)
                : null,
          ),
          actions: [
            PopupMenuButton<String>(
                tooltip: "",
                icon: Icon(Icons.more_vert),
                itemBuilder: (context) {
                  return [
                    if (isAndroid && showLocal) ...[
                      PopupMenuItem(
                        value: 'workspace',
                        child: Row(
                          children: [
                            Icon(Icons.storage_outlined,
                                color: Theme.of(context).iconTheme.color),
                            SizedBox(width: 5),
                            Text(translate('RustDesk storage')),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'choose_folder',
                        child: Row(
                          children: [
                            Icon(Icons.folder_open_outlined,
                                color: Theme.of(context).iconTheme.color),
                            SizedBox(width: 5),
                            Text('${translate('Other folders')}…'),
                          ],
                        ),
                      ),
                      const PopupMenuDivider(),
                    ],
                    PopupMenuItem(
                      child: Row(
                        children: [
                          Icon(Icons.refresh,
                              color: Theme.of(context).iconTheme.color),
                          SizedBox(width: 5),
                          Text(translate("Refresh File"))
                        ],
                      ),
                      value: "refresh",
                    ),
                    if (isAndroid && !AndroidDocuments.isPath(currentDir.path))
                      PopupMenuItem(
                        enabled: showLocal && currentDir.path.isNotEmpty,
                        value: "import",
                        child: Row(
                          children: [
                            Icon(Icons.add_to_drive,
                                color: Theme.of(context).iconTheme.color),
                            SizedBox(width: 5),
                            Text(translate("Add"))
                          ],
                        ),
                      ),
                    if (isAndroid && !AndroidDocuments.isPath(currentDir.path))
                      PopupMenuItem(
                        enabled: showLocal && currentDir.path.isNotEmpty,
                        value: "import_folder",
                        child: Row(
                          children: [
                            Icon(Icons.create_new_folder_outlined,
                                color: Theme.of(context).iconTheme.color),
                            SizedBox(width: 5),
                            Text(translate("Import Folder"))
                          ],
                        ),
                      ),
                    if (isAndroid)
                      PopupMenuItem(
                        enabled: showLocal && currentDir.path.isNotEmpty,
                        value: "export_logs",
                        child: Row(
                          children: [
                            Icon(Icons.article_outlined,
                                color: Theme.of(context).iconTheme.color),
                            SizedBox(width: 5),
                            Text(translate("Export Logs"))
                          ],
                        ),
                      ),
                    PopupMenuItem(
                      enabled: currentDir.path != "/",
                      child: Row(
                        children: [
                          Icon(Icons.check,
                              color: Theme.of(context).iconTheme.color),
                          SizedBox(width: 5),
                          Text(translate("Multi Select"))
                        ],
                      ),
                      value: "select",
                    ),
                    PopupMenuItem(
                      enabled: currentDir.path != "/",
                      child: Row(
                        children: [
                          Icon(Icons.folder_outlined,
                              color: Theme.of(context).iconTheme.color),
                          SizedBox(width: 5),
                          Text(translate("Create Folder"))
                        ],
                      ),
                      value: "folder",
                    ),
                    PopupMenuItem(
                      enabled: currentDir.path != "/",
                      child: Row(
                        children: [
                          Icon(
                              currentOptions.showHidden
                                  ? Icons.check_box_outlined
                                  : Icons.check_box_outline_blank,
                              color: Theme.of(context).iconTheme.color),
                          SizedBox(width: 5),
                          Text(translate("Show Hidden Files"))
                        ],
                      ),
                      value: "hidden",
                    )
                  ];
                },
                onSelected: (v) {
                  if (v == 'workspace' || v == 'choose_folder') {
                    _changeLocalStorage(workspace: v == 'workspace');
                  } else if (v == "refresh") {
                    currentFileController.refresh();
                  } else if (v == "import") {
                    _importFiles();
                  } else if (v == "import_folder") {
                    _importFolder();
                  } else if (v == "export_logs") {
                    _exportLogs();
                  } else if (v == "select") {
                    model.localController.selectedItems.clear();
                    model.remoteController.selectedItems.clear();
                    selectMode.toggle(showLocal);
                    setState(() {});
                  } else if (v == "folder") {
                    final name = TextEditingController();
                    String? errorText;
                    _ffi.dialogManager.show((setState, close, context) {
                      name.addListener(() {
                        if (errorText != null) {
                          setState(() {
                            errorText = null;
                          });
                        }
                      });
                      return CustomAlertDialog(
                          title: Text(translate("Create Folder")),
                          content: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextFormField(
                                decoration: InputDecoration(
                                  labelText:
                                      translate("Please enter the folder name"),
                                  errorText: errorText,
                                ),
                                controller: name,
                              ).workaroundFreezeLinuxMint(),
                            ],
                          ),
                          actions: [
                            dialogButton("Cancel",
                                onPressed: () => close(false), isOutline: true),
                            dialogButton("OK", onPressed: () {
                              if (name.value.text.isNotEmpty) {
                                if (!PathUtil.validName(
                                    name.value.text,
                                    currentFileController
                                        .options.value.isWindows)) {
                                  setState(() {
                                    errorText =
                                        translate("Invalid folder name");
                                  });
                                  return;
                                }
                                currentFileController.createDir(PathUtil.join(
                                    currentDir.path,
                                    name.value.text,
                                    currentOptions.isWindows));
                                close();
                              }
                            })
                          ]);
                    });
                  } else if (v == "hidden") {
                    currentFileController.toggleShowHidden();
                  }
                }),
          ],
        ),
        body: Column(
          children: [
            if (isAndroid) _phoneTransferActions(),
            if (_phonePickerActive && _phoneBatch == null)
              const LinearProgressIndicator(),
            Expanded(
              child: IndexedStack(
                index: showLocal ? 0 : 1,
                children: [
                  FileManagerView(
                    controller: model.localController,
                    selectMode: selectMode,
                  ),
                  FileManagerView(
                    controller: model.remoteController,
                    selectMode: selectMode,
                    chooseFolder: _phoneFiles != null,
                    browseWhileSelecting: isAndroid,
                  ),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: _transferBar(),
      ),
    );
    if (!widget.fromRemoteSession) return page;

    return Stack(
      fit: StackFit.expand,
      children: [page, Overlay(key: _overlayKeyState.key)],
    );
  }

  Widget _phoneTransferActions() {
    final enabled =
        !_phonePickerActive && _phoneFiles == null && _phoneBatch == null;
    final remote = _ffi.ffiModel.isPeerAndroid ? 'Remote' : 'Remote Computer';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Row(
        children: [
          Expanded(
            child: _phoneTransferAction(
              Icons.upload_outlined,
              'Send',
              'Local',
              remote,
              enabled ? _pickFilesToSend : null,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _phoneTransferAction(
              Icons.download_outlined,
              'Download',
              remote,
              'Local',
              enabled ? _chooseRemoteFiles : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _phoneTransferAction(IconData icon, String label, String from,
      String to, VoidCallback? onPressed) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon),
      label: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(translate(label)),
            Text(
              '${translate(from)} → ${translate(to)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickFilesToSend() async {
    if (_phonePickerActive) return;
    setState(() => _phonePickerActive = true);
    try {
      final selection =
          await _runAndroidDocumentPicker(() => pickPhoneFiles(_ffi));
      if (selection == null) return;
      if (!mounted) {
        await _disposePhoneFiles(selection);
        return;
      }
      _clearSelection();
      setState(() {
        _phoneFiles = selection;
        showLocal = false;
      });
    } on FormatException catch (error) {
      if (mounted) showToast(error.message);
    } catch (error) {
      debugPrint('Could not prepare phone files: $error');
      if (mounted) showToast(translate('Failed'));
    } finally {
      if (mounted) setState(() => _phonePickerActive = false);
    }
  }

  void _chooseRemoteFiles() {
    _clearSelection();
    setState(() {
      showLocal = false;
      selectMode.value = SelectMode.remote;
    });
    final remote = model.remoteController;
    if (remote.options.value.isWindows && remote.directory.value.path != '/') {
      remote.openDirectory('/');
    }
  }

  Future<void> _disposePhoneFiles(PhoneFileSelection selection) async {
    try {
      await selection.dispose();
    } catch (error) {
      debugPrint('Could not remove staged phone files: $error');
    }
  }

  void _cancelPhoneUpload() {
    final selection = _phoneFiles;
    if (selection == null) return;
    setState(() => _phoneFiles = null);
    unawaited(_disposePhoneFiles(selection));
  }

  Widget _phoneUploadBar(PhoneFileSelection selection) {
    final remote = model.remoteController;
    final destination = remote.directoryData();
    final path = destination.directory.path;
    final hasFolder =
        path.isNotEmpty && !(destination.options.isWindows && path == '/');
    final count = selection.items.items.length;
    return BottomSheetBody(
      leading: const Icon(Icons.folder_open),
      title: '${translate('Choose folder')} · ${translate('Remote')}',
      text: hasFolder
          ? '$path · $count ${translate('files')}'
          : '$count ${translate('files')}',
      onCanceled: _cancelPhoneUpload,
      actions: [
        FilledButton(
          onPressed: hasFolder
              ? () => _startPhoneTransfer(
                  model.localController, selection.items, destination,
                  upload: selection)
              : null,
          child: Text(translate('Send')),
        ),
      ],
    );
  }

  Future<void> _chooseDownloadFolder(SelectedItems selection) async {
    if (_phonePickerActive || _phoneBatch != null || selection.items.isEmpty) {
      return;
    }
    final files = SelectedItems(isLocal: false);
    files.items.addAll(selection.items);
    setState(() => _phonePickerActive = true);
    try {
      final folder = widget.fromRemoteSession
          ? await _runAndroidDocumentPicker(AndroidDocuments.selectFolder)
          : await AndroidDocuments.selectFolder();
      final path = folder?['path'] as String?;
      if (!mounted || path == null) return;
      await _startPhoneTransfer(
        model.remoteController,
        files,
        DirectoryData(
          FileDirectory()..path = path,
          model.localController.options.value,
        ),
      );
    } catch (error) {
      debugPrint('Could not choose a download folder: $error');
      if (mounted) showToast(translate('Failed'));
    } finally {
      if (mounted) setState(() => _phonePickerActive = false);
    }
  }

  Future<void> _startPhoneTransfer(
    FileController source,
    SelectedItems files,
    DirectoryData destination, {
    PhoneFileSelection? upload,
  }) async {
    if (_phoneBatch != null || files.items.isEmpty) return;
    final batch = _PhoneTransferBatch(destination.directory.path, upload: upload);
    if (upload != null) _stagedUploads.add(upload);
    _clearSelection();
    setState(() {
      _phoneFiles = null;
      _phoneBatch = batch;
    });
    try {
      await source.sendFiles(
        files,
        destination,
        onJobCreated: (id, entry) => batch.files[id] = entry,
      );
    } catch (error) {
      debugPrint('Could not start the file transfer: $error');
      batch.dispatchFailed = true;
    } finally {
      if (mounted) setState(() => batch.dispatching = false);
    }
  }

  Widget _phoneTransferProgress(_PhoneTransferBatch batch) {
    final jobs = model.jobController.jobTable
        .where((job) => batch.files.containsKey(job.id))
        .toList();
    final running = jobs.firstWhereOrNull((job) =>
        job.state == JobState.inProgress || job.state == JobState.paused);
    final direction = translate(batch.isDownload ? 'Download' : 'Send');
    if (running != null || batch.dispatching) {
      final file = running == null ? null : batch.files[running.id];
      final progress = running == null || running.totalSize <= 0
          ? ''
          : '${running.percentText} · ';
      return BottomSheetBody(
        leading: const SizedBox.square(
          dimension: 24,
          child: CircularProgressIndicator(strokeWidth: 3),
        ),
        title: direction,
        text: running == null
            ? translate('Waiting')
            : '${file?.name ?? ''} · $progress${readableFileSize(running.speed)}/s',
        onCanceled: running == null || batch.canceled
            ? null
            : () => _cancelPhoneTransfer(batch, running.id),
      );
    }

    final completed = jobs
        .where((job) => job.state == JobState.done && job.err.isEmpty)
        .map((job) => batch.files[job.id]!)
        .toList();
    final allSucceeded =
        completed.isNotEmpty && completed.length == batch.files.length;
    final destination = AndroidDocuments.displayPath(batch.destination);
    final failure = jobs.firstWhereOrNull((job) => job.state == JobState.error);
    final detail = completed.isEmpty && failure?.err.isNotEmpty == true
        ? translate(failure!.err)
        : destination;
    final result = batch.canceled
        ? translate('Cancel')
        : translate(
            allSucceeded && !batch.dispatchFailed ? 'Successful' : 'Failed');
    return BottomSheetBody(
      leading: Icon(
          allSucceeded ? Icons.check_circle_outline : Icons.info_outline),
      title: '$direction · $result',
      text: '${completed.length}/${batch.files.length} ${translate('files')}'
          ' · $detail',
      onCanceled: () => _dismissPhoneTransfer(batch),
      cancelLabel: translate('Close'),
      actions: [
        if (batch.isDownload && completed.isNotEmpty)
          TextButton(
            onPressed: () => _openDownloadedFiles(batch, completed),
            child: Text(translate('Open')),
          ),
      ],
    );
  }

  Future<void> _cancelPhoneTransfer(_PhoneTransferBatch batch, int id) async {
    setState(() => batch.canceled = true);
    await model.jobController.cancelTransferConflictBatch(id);
  }

  void _dismissPhoneTransfer(_PhoneTransferBatch batch) {
    if (!identical(_phoneBatch, batch)) return;
    model.jobController.jobTable.removeWhere(
      (job) => batch.files.containsKey(job.id),
    );
    setState(() => _phoneBatch = null);
    final upload = batch.upload;
    if (upload != null && !batch.canceled) {
      _stagedUploads.remove(upload);
      unawaited(_disposePhoneFiles(upload));
    }
  }

  Future<void> _openDownloadedFiles(
      _PhoneTransferBatch batch, List<Entry> completed) async {
    if (completed.length == 1 && completed.single.isFile) {
      final path = PathUtil.join(batch.destination, completed.single.name, false);
      try {
        final opened = await _ffi
            .invokeMethodWithResult<bool>('document_view', {'path': path});
        if (opened == true) {
          if (mounted) _dismissPhoneTransfer(batch);
          return;
        }
      } catch (error) {
        debugPrint('Could not open the downloaded file: $error');
      }
    }
    if (!mounted || !identical(_phoneBatch, batch)) return;
    final local = model.localController;
    final previousHome = local.homePath;
    local.homePath = batch.destination;
    final opened = await local.openDirectory(batch.destination, isBack: true);
    if (opened && mounted && identical(_phoneBatch, batch)) {
      local.history.clear();
      setState(() => showLocal = true);
      _dismissPhoneTransfer(batch);
    } else {
      local.homePath = previousHome;
    }
  }

  void _clearSelection() {
    model.localController.selectedItems.clear();
    model.remoteController.selectedItems.clear();
    selectMode.value = SelectMode.none;
  }

  Widget _transferBar() {
    return Obx(() {
      final phoneFiles = _phoneFiles;
      if (phoneFiles != null) return _phoneUploadBar(phoneFiles);
      final phoneBatch = _phoneBatch;
      if (phoneBatch != null) return _phoneTransferProgress(phoneBatch);
      if (selectMode.value != SelectMode.none) {
        final source = selectMode.value == SelectMode.local
            ? model.localController
            : model.remoteController;
        return _selectionBar(source);
      }

      final jobTable = model.jobController.jobTable;
      if (jobTable.isEmpty) return const SizedBox.shrink();
      final job =
          jobTable.firstWhereOrNull((job) => job.state == JobState.inProgress) ??
              jobTable.last;
      switch (job.state) {
        case JobState.inProgress:
          final progress = job.totalSize > 0 ? '${job.percentText} · ' : '';
          return BottomSheetBody(
            leading: const SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            title: job.jobName.isEmpty ? translate('Transfer file') : job.jobName,
            text: '$progress${readableFileSize(job.speed)}/s',
            onCanceled: () async {
              try {
                await model.jobController.cancelJob(job.id);
                jobTable.remove(job);
              } catch (error) {
                debugPrint('Failed to cancel job ${job.id}: $error');
                showToast(translate('Failed'));
              }
            },
          );
        case JobState.done:
          return BottomSheetBody(
            leading: const Icon(Icons.check),
            title: job.display(),
            text: job.jobName,
            onCanceled: () => jobTable.clear(),
          );
        case JobState.error:
          return BottomSheetBody(
            leading: const Icon(Icons.error_outline),
            title: job.jobName.isEmpty ? translate('Error') : job.jobName,
            text: job.err.isEmpty ? translate('Error') : translate(job.err),
            onCanceled: () => jobTable.clear(),
          );
        case JobState.none:
        case JobState.paused:
          return const SizedBox.shrink();
      }
    });
  }

  Widget _selectionBar(FileController source) {
    final items = source.selectedItems;
    final count = items.items.length;
    final atDestination = source.isLocal != showLocal;
    final destination = currentFileController.directoryData();
    final path = destination.directory.path;
    final hasFolder = path.isNotEmpty &&
        !(destination.options.isWindows && path == '/');
    final describeSelection = '$count ${translate('items')}';
    if (isAndroid && !source.isLocal) {
      return BottomSheetBody(
        leading: const Icon(Icons.download_outlined),
        title: '${translate('Download')} · ${translate('Remote')} → ${translate('Local')}',
        text: count == 0 ? translate('Select') : describeSelection,
        onCanceled: _clearSelection,
        actions: [
          if (!atDestination) _selectionActions(source, count),
          FilledButton(
            onPressed: count == 0 || _phonePickerActive
                ? null
                : () => _chooseDownloadFolder(items),
            child: Text(translate('Download')),
          ),
        ],
      );
    }

    return BottomSheetBody(
      leading: Icon(atDestination ? Icons.folder_open : Icons.check),
      title: atDestination
          ? translate(showLocal ? 'Local' : 'Remote')
          : translate('Selected'),
      text: atDestination && hasFolder
          ? AndroidDocuments.displayPath(path)
          : describeSelection,
      onCanceled: _clearSelection,
      actions: [
        if (!atDestination) _selectionActions(source, count),
        if (atDestination)
          IconButton(
            tooltip: translate('Back'),
            icon: const Icon(Icons.swap_horiz),
            onPressed: () => setState(() => showLocal = source.isLocal),
          ),
        FilledButton(
          onPressed: count == 0 || (atDestination && !hasFolder)
              ? null
              : atDestination
                  ? () => _sendSelection(source, destination)
                  : () => setState(() => showLocal = !source.isLocal),
          child: Text(translate(atDestination
              ? (source.isLocal ? 'Send' : 'Download')
              : 'Choose folder')),
        ),
      ],
    );
  }

  Widget _selectionActions(FileController source, int count) {
    final items = source.selectedItems;
    final entries = source.directory.value.entries;
    final canExport = count > 0 &&
        isAndroid &&
        source.isLocal &&
        !AndroidDocuments.isPath(source.directory.value.path);
    final exportLabel =
        count == 1 && items.items.single.isFile ? 'Save as' : 'Export';

    return PopupMenuButton<String>(
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'select_all',
          enabled: entries.any((entry) => !entry.isDrive),
          child: Text(translate('Select All')),
        ),
        if (canExport)
          PopupMenuItem(
            value: 'export',
            child: Text(translate(exportLabel)),
          ),
        PopupMenuItem(
          value: 'delete',
          enabled: count > 0,
          child: Text(translate('Delete')),
        ),
      ],
      onSelected: (action) async {
        switch (action) {
          case 'select_all':
            items.selectAll(entries.where((entry) => !entry.isDrive).toList());
            break;
          case 'export':
            if (items.items.length == 1 && items.items.single.isFile) {
              await _exportFile(items.items.single);
            } else {
              await _exportItems(items);
            }
            break;
          case 'delete':
            if (items.items.isEmpty) return;
            await source.removeAction(items);
            if (mounted) _clearSelection();
            break;
        }
      },
    );
  }

  Future<void> _sendSelection(
      FileController source, DirectoryData destination) async {
    final snapshot = SelectedItems(isLocal: source.isLocal);
    snapshot.items.addAll(source.selectedItems.items);
    if (snapshot.items.isEmpty) return;
    _clearSelection();
    try {
      await source.sendFiles(snapshot, destination);
    } catch (error) {
      debugPrint('Failed to transfer files: $error');
      if (mounted) showToast(translate('Failed'));
    }
  }
}

class FileManagerView extends StatefulWidget {
  final FileController controller;
  final Rx<SelectMode> selectMode;
  final bool chooseFolder;
  final bool browseWhileSelecting;

  FileManagerView({
    required this.controller,
    required this.selectMode,
    this.chooseFolder = false,
    this.browseWhileSelecting = false,
  });

  @override
  State<StatefulWidget> createState() => _FileManagerViewState();
}

class _FileManagerViewState extends State<FileManagerView> {
  final _listScrollController = ScrollController();
  final _breadCrumbScroller = ScrollController();
  late final ascending = Rx<bool>(controller.sortAscending);
  late final StreamSubscription<FileDirectory> _directorySubscription;

  bool get isLocal => widget.controller.isLocal;
  FileController get controller => widget.controller;
  SelectedItems get _selectedItems => widget.controller.selectedItems;

  @override
  void initState() {
    super.initState();
    _directorySubscription =
        controller.directory.listen((_) => breadCrumbScrollToEnd());
  }

  @override
  void dispose() {
    _directorySubscription.cancel();
    _listScrollController.dispose();
    _breadCrumbScroller.dispose();
    super.dispose();
  }

  void _selectEntry(Entry entry) {
    if (widget.selectMode.value == SelectMode.none) {
      widget.selectMode.value = isLocal ? SelectMode.local : SelectMode.remote;
    }
    if (widget.selectMode.value.eq(isLocal)) _selectedItems.add(entry);
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      headTools(),
      Expanded(child: Obx(() {
        final directoryEntries = controller.directory.value.entries;
        final entries = widget.chooseFolder
            ? directoryEntries.where((entry) => !entry.isFile).toList()
            : directoryEntries;
        final mode = widget.selectMode.value;
        final showCheckBox = mode.eq(isLocal);
        final selectedEntries = _selectedItems.items.toSet();
        return ListView.builder(
          controller: _listScrollController,
          itemCount: entries.length + 1,
          itemBuilder: (context, index) {
            if (index >= entries.length) {
              return listTail();
            }
            final entry = entries[index];
            final selected = showCheckBox && selectedEntries.contains(entry);
            final sizeStr =
                entry.isFile ? readableFileSize(entry.size.toDouble()) : '';
            return Card(
              child: ListTile(
                leading: entries[index].isDrive
                    ? Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Image(
                            image: iconHardDrive,
                            fit: BoxFit.scaleDown,
                            color: Theme.of(context)
                                .iconTheme
                                .color
                                ?.withOpacity(0.7)))
                    : Icon(
                        entries[index].isFile
                            ? Icons.feed_outlined
                            : Icons.folder,
                        size: 40),
                title: Text(entries[index].name),
                selected: selected,
                subtitle: entries[index].isDrive
                    ? null
                    : Text(
                        "${entries[index].lastModified().toString().replaceAll(".000", "")}   $sizeStr",
                        style: TextStyle(fontSize: 12, color: MyTheme.darkGray),
                      ),
                trailing: entry.isDrive || widget.chooseFolder
                    ? null
                    : showCheckBox
                        ? Checkbox(
                            value: selected,
                            onChanged: (v) {
                              if (v == null) return;
                              if (v && !selected) {
                                _selectedItems.add(entries[index]);
                              } else if (!v && selected) {
                                _selectedItems.remove(entries[index]);
                              }
                            })
                        : PopupMenuButton<String>(
                            tooltip: "",
                            icon: Icon(Icons.more_vert),
                            itemBuilder: (context) {
                              return [
                                PopupMenuItem(
                                  child: Text(translate("Delete")),
                                  value: "delete",
                                ),
                                PopupMenuItem(
                                  child: Text(translate("Multi Select")),
                                  enabled: mode == SelectMode.none,
                                  value: "multi_select",
                                ),
                                PopupMenuItem(
                                  child: Text(translate("Properties")),
                                  value: "properties",
                                  enabled: false,
                                ),
                                if (!entries[index].isDrive &&
                                    versionCmp(
                                            controller.rootState.target
                                                    ?.ffiModel.pi.version ??
                                                '',
                                            "1.3.0") >=
                                        0)
                                  PopupMenuItem(
                                    child: Text(translate("Rename")),
                                    value: "rename",
                                  )
                              ];
                            },
                            onSelected: (v) {
                              if (v == "delete") {
                                final items = SelectedItems(isLocal: isLocal);
                                items.add(entries[index]);
                                controller.removeAction(items);
                              } else if (v == "multi_select") {
                                _selectEntry(entry);
                              } else if (v == "rename") {
                                controller.renameAction(
                                    entries[index], isLocal);
                              }
                            }),
                onTap: () {
                  if (entry.isDrive) {
                    controller.openDirectory('${entry.name}\\');
                  } else if (entry.isDirectory &&
                      (widget.chooseFolder ||
                          widget.browseWhileSelecting ||
                          !showCheckBox)) {
                    controller.openDirectory(entry.path);
                  } else if (showCheckBox) {
                    if (selected) {
                      _selectedItems.remove(entries[index]);
                    } else {
                      _selectedItems.add(entry);
                    }
                  } else if (mode == SelectMode.none && !widget.chooseFolder) {
                    _selectEntry(entry);
                  }
                },
                onLongPress: entry.isDrive ||
                        widget.chooseFolder ||
                        (mode != SelectMode.none && !showCheckBox)
                    ? null
                    : () => _selectEntry(entry),
              ),
            );
          },
        );
      }))
    ]);
  }

  void breadCrumbScrollToEnd() {
    Future.delayed(Duration(milliseconds: 200), () {
      if (mounted && _breadCrumbScroller.hasClients) {
        _breadCrumbScroller.animateTo(
            _breadCrumbScroller.position.maxScrollExtent,
            duration: Duration(milliseconds: 200),
            curve: Curves.fastLinearToSlowEaseIn);
      }
    });
  }

  Widget headTools() => Container(
          child: Row(
        children: [
          if (!isLocal)
            Obx(() {
              final path = controller.directory.value.path;
              if (path.isEmpty || !controller.options.value.isWindows) {
                return const SizedBox.shrink();
              }
              return TextButton(
                onPressed:
                    path == '/' ? null : () => controller.openDirectory('/'),
                child: Text(translate('This PC')),
              );
            }),
          Expanded(child: Obx(() {
            final home = controller.options.value.home;
            final isWindows = controller.options.value.isWindows;
            return BreadCrumb(
              items: getPathBreadCrumbItems(controller.shortPath, isWindows,
                  () => controller.goToHomeDirectory(), (list) {
                var path = "";
                final pathContext =
                    isWindows ? PathUtil.windowsContext : PathUtil.posixContext;
                if (pathContext.isAbsolute(list.first)) {
                  for (var item in list) {
                    path = PathUtil.join(path, item, isWindows);
                  }
                } else {
                  path += home;
                  for (var item in list) {
                    path = PathUtil.join(path, item, isWindows);
                  }
                }
                controller.openDirectory(path);
              }),
              divider: Icon(Icons.chevron_right),
              overflow: ScrollableOverflow(controller: _breadCrumbScroller),
            );
          })),
          Row(
            children: [
              IconButton(
                icon: Icon(Icons.arrow_back),
                onPressed: controller.goBack,
              ),
              IconButton(
                icon: Icon(Icons.arrow_upward),
                onPressed: controller.goToParentDirectory,
              ),
              PopupMenuButton<SortBy>(
                  tooltip: "",
                  icon: Icon(Icons.sort),
                  itemBuilder: (context) {
                    return SortBy.values
                        .map((e) => PopupMenuItem(
                              child: Text(translate(e.toString())),
                              value: e,
                            ))
                        .toList();
                  },
                  onSelected: (sortBy) {
                    // If selecting the same sort option, flip the order
                    // If selecting a different sort option, use ascending order
                    if (controller.sortBy.value == sortBy) {
                      ascending.value = !controller.sortAscending;
                    } else {
                      ascending.value = true;
                    }
                    controller.changeSortStyle(sortBy,
                        ascending: ascending.value);
                  }),
            ],
          )
        ],
      ));

  Widget listTail() => Obx(() => Container(
        height: 100,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(30, 5, 30, 0),
              child: Text(
                AndroidDocuments.displayPath(controller.directory.value.path),
                style: TextStyle(color: MyTheme.darkGray),
              ),
            ),
            Padding(
              padding: EdgeInsets.all(2),
              child: Text(
                "${translate("Total")}: ${controller.directory.value.entries.length} ${translate("items")}",
                style: TextStyle(color: MyTheme.darkGray),
              ),
            )
          ],
        ),
      ));

  List<BreadCrumbItem> getPathBreadCrumbItems(String shortPath, bool isWindows,
      void Function() onHome, void Function(List<String>) onPressed) {
    final list = PathUtil.split(shortPath, isWindows);
    final breadCrumbList = [
      BreadCrumbItem(
          content: IconButton(
        icon: Icon(Icons.home_filled),
        onPressed: onHome,
      ))
    ];
    breadCrumbList.addAll(list.asMap().entries.map((e) => BreadCrumbItem(
        content: TextButton(
            child: Text(e.value),
            style:
                ButtonStyle(minimumSize: MaterialStateProperty.all(Size(0, 0))),
            onPressed: () => onPressed(list.sublist(0, e.key + 1))))));
    return breadCrumbList;
  }
}

class BottomSheetBody extends StatelessWidget {
  const BottomSheetBody({
    required this.leading,
    required this.title,
    required this.text,
    required this.onCanceled,
    this.cancelLabel,
    this.actions = const [],
  });

  final Widget leading;
  final String title;
  final String text;
  final VoidCallback? onCanceled;
  final String? cancelLabel;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Row(
            children: [
              leading,
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    if (text.isNotEmpty)
                      Text(
                        text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              ...actions,
              if (cancelLabel != null)
                TextButton(
                  onPressed: onCanceled,
                  child: Text(cancelLabel!),
                )
              else
                IconButton(
                  tooltip: translate('Cancel'),
                  icon: const Icon(Icons.close),
                  onPressed: onCanceled,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
