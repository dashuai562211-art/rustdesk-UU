import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/mobile/widgets/custom_shortcuts.dart';
import 'package:flutter_hbb/mobile/widgets/uu_cloud.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';

// rustdesk-UU: keys and quick commands in the empty space beside the remote
// screen: a band across the top in portrait, a column on the left in
// landscape. Shown while the phone's keyboard is in use, and all the time
// when pinned.

const Color _kPanelColor = Color(0xE61C1F24);
const Color _kKeyColor = Color(0xFF353A42);
const Color _kActiveColor = Color(0xFF2F7BF6);

const String kUuOptionSideKeys = 'uu-side-keys';
const String _sideKeysOption = 'uu-side-key-layout';

const _defaultKeys = [
  'VK_ESCAPE',
  'VK_TAB',
  'VK_CONTROL',
  'VK_SHIFT',
  'VK_MENU',
  'Meta',
  'VK_LEFT',
  'VK_UP',
  'VK_DOWN',
  'VK_RIGHT',
  'VK_RETURN',
  'VK_BACK',
  'VK_DELETE',
  'VK_HOME',
  'VK_END',
  'VK_PRIOR',
  'VK_NEXT',
];

const _keyIcons = {
  'VK_LEFT': Icons.keyboard_arrow_left,
  'VK_UP': Icons.keyboard_arrow_up,
  'VK_DOWN': Icons.keyboard_arrow_down,
  'VK_RIGHT': Icons.keyboard_arrow_right,
  'VK_RETURN': Icons.keyboard_return,
  'VK_BACK': Icons.backspace_outlined,
};

final _availableKeys = <String>{
  ..._defaultKeys,
  for (final key in kShortcutKeys)
    if (key.value.startsWith('VK_') || key.value == 'Apps') key.value,
};

final _sideKeys = ValueNotifier<List<String>>(_loadSideKeys());

List<String> _loadSideKeys() {
  final raw = bind.mainGetLocalOption(key: _sideKeysOption);
  if (raw.isEmpty) return _defaultKeys;
  try {
    final keys = jsonDecode(raw);
    if (keys is List) {
      return List.unmodifiable(
          keys.whereType<String>().where(_availableKeys.contains).toSet());
    }
  } on FormatException catch (error) {
    debugPrint('Failed to load side keys: $error');
  }
  return _defaultKeys;
}

Future<void> _saveSideKeys(List<String> keys) {
  _sideKeys.value = List.unmodifiable(keys);
  return bind.mainSetLocalOption(key: _sideKeysOption, value: jsonEncode(keys));
}

String _sideKeyLabel(String key, {required bool isMac}) {
  switch (key) {
    case 'VK_CONTROL':
      return 'Ctrl';
    case 'VK_SHIFT':
      return 'Shift';
    case 'VK_MENU':
      return isMac ? 'Opt' : 'Alt';
    case 'Meta':
      return isMac ? 'Cmd' : 'Win';
    default:
      return shortcutKeyLabel(key);
  }
}

/// Whether the side keys stay on screen when the phone's keyboard is closed.
/// On by default.
final ValueNotifier<bool> uuSideKeysPinned =
    ValueNotifier(bind.mainGetLocalOption(key: kUuOptionSideKeys) != 'N');

Future<void> setUuSideKeysPinned(bool on) {
  uuSideKeysPinned.value = on;
  return bind.mainSetLocalOption(key: kUuOptionSideKeys, value: on ? 'Y' : 'N');
}

/// Width of the column in landscape.
const double kUuSideKeysColumnWidth = 88;

class UuSideKeys extends StatefulWidget {
  final InputModel inputModel;
  final bool isMac;

  /// Landscape: a column on the left. Portrait: a band across the top.
  final bool vertical;

  /// Quick commands make no sense for Android peers.
  final bool showShortcuts;
  final VoidCallback onPcKeyboard;

  /// Hides the phone's keyboard; null when it is not open.
  final VoidCallback? onHideIme;

  final ValueChanged<bool> onEditKeys;

  const UuSideKeys({
    Key? key,
    required this.inputModel,
    required this.isMac,
    required this.vertical,
    required this.showShortcuts,
    required this.onPcKeyboard,
    required this.onEditKeys,
    this.onHideIme,
  }) : super(key: key);

  /// Height of the band in portrait.
  static double bandHeight({required bool showShortcuts}) =>
      showShortcuts ? 88 : 48;

  @override
  State<UuSideKeys> createState() => _UuSideKeysState();
}

class _UuSideKeysState extends State<UuSideKeys> {
  InputModel get _im => widget.inputModel;

  @override
  void initState() {
    super.initState();
    CustomShortcutStore.shortcuts.addListener(_changed);
    _sideKeys.addListener(_changed);
    uuSideKeysPinned.addListener(_changed);
  }

  @override
  void dispose() {
    CustomShortcutStore.shortcuts.removeListener(_changed);
    _sideKeys.removeListener(_changed);
    uuSideKeysPinned.removeListener(_changed);
    // A modifier left on here would stick to later clicks and keys.
    _im.ctrl = _im.alt = _im.shift = _im.command = false;
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Widget _btn(String label, VoidCallback onTap,
      {bool active = false,
      IconData? icon,
      double? width,
      VoidCallback? onLongPress,
      String? tooltip}) {
    Widget child = Material(
      color: active ? _kActiveColor : _kKeyColor,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        onLongPress: onLongPress,
        child: Container(
          height: 36,
          width: width,
          constraints: const BoxConstraints(minWidth: 36),
          padding: EdgeInsets.symmetric(horizontal: width == null ? 10 : 2),
          alignment: Alignment.center,
          child: icon != null
              ? Icon(icon, color: Colors.white, size: 18)
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label,
                      maxLines: 1,
                      style:
                          const TextStyle(color: Colors.white, fontSize: 13)),
                ),
        ),
      ),
    );
    if (tooltip != null) child = Tooltip(message: tooltip, child: child);
    return Padding(padding: const EdgeInsets.all(2), child: child);
  }

  List<Widget> _actions({double? width}) {
    final pinned = uuSideKeysPinned.value;
    return [
      _btn('', widget.onPcKeyboard,
          icon: Icons.keyboard, width: width, tooltip: translate('PC keyboard')),
      _btn('', () => setUuSideKeysPinned(!pinned),
          icon: pinned ? Icons.push_pin : Icons.push_pin_outlined,
          active: pinned,
          width: width,
          tooltip: translate('Show shortcut panel')),
      _btn('', _editKeys,
          icon: Icons.edit_outlined,
          width: width,
          tooltip: '${translate('Edit')} · ${translate('Keyboard shortcuts')}'),
      if (widget.onHideIme != null)
        _btn('', widget.onHideIme!,
            icon: Icons.keyboard_hide_outlined,
            width: width,
            tooltip: translate('Hide keyboard')),
    ];
  }

  void _editKeys({bool commands = false}) {
    setState(() => _im.ctrl = _im.alt = _im.shift = _im.command = false);
    widget.onEditKeys(commands);
  }

  List<Widget> _keys({double? width}) => [
        for (final key in _sideKeys.value) _keyButton(key, width: width),
      ];

  Widget _keyButton(String key, {double? width}) {
    final label = _sideKeyLabel(key, isMac: widget.isMac);
    Widget mod(bool on, void Function(bool) set) =>
        _btn(label, () => setState(() => set(!on)), active: on, width: width);
    switch (key) {
      case 'VK_CONTROL':
        return mod(_im.ctrl, (value) => _im.ctrl = value);
      case 'VK_SHIFT':
        return mod(_im.shift, (value) => _im.shift = value);
      case 'VK_MENU':
        return mod(_im.alt, (value) => _im.alt = value);
      case 'Meta':
        return mod(_im.command, (value) => _im.command = value);
    }
    return _btn(label, () => _im.inputKey(key),
        icon: _keyIcons[key], width: width);
  }

  List<Widget> _shortcuts({double? width}) => [
        for (final s in CustomShortcutStore.shortcuts.value)
          _btn(s.displayName(isMac: widget.isMac),
              () => sendCustomShortcut(_im, s),
              width: width, onLongPress: () => _editKeys(commands: true)),
      ];

  @override
  Widget build(BuildContext context) {
    if (widget.vertical) {
      // Two small keys per row; quick commands take the full width.
      const inner = kUuSideKeysColumnWidth - 6;
      const half = inner / 2 - 4;
      return Material(
        color: _kPanelColor,
        child: SizedBox(
          width: kUuSideKeysColumnWidth,
          child: ListView(
            padding: const EdgeInsets.all(3),
            children: [
              Wrap(children: _actions(width: half)),
              const Divider(color: Colors.white12, height: 8),
              Wrap(children: _keys(width: half)),
              if (widget.showShortcuts) ...[
                const Divider(color: Colors.white12, height: 8),
                ..._shortcuts(width: inner - 4),
              ],
            ],
          ),
        ),
      );
    }
    return Material(
      color: _kPanelColor,
      child: SizedBox(
        height: UuSideKeys.bandHeight(showShortcuts: widget.showShortcuts),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Column(
            children: [
              SizedBox(
                height: 40,
                child: Row(
                  children: [
                    ..._actions(),
                    const SizedBox(width: 4),
                    Expanded(
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: _keys(),
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.showShortcuts)
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: _shortcuts(),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showUuSideKeyEditor(
  BuildContext context, {
  required bool isMac,
  required bool showCommands,
  required bool startWithCommands,
}) {
  if (showCommands && UuCloudSync.instance.enabled) {
    UuCloudSync.instance.sync();
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: _kPanelColor,
    builder: (context) => _SideKeyEditor(
      isMac: isMac,
      showCommands: showCommands,
      startWithCommands: startWithCommands,
    ),
  );
}

class _SideKeyEditor extends StatelessWidget {
  final bool isMac;
  final bool showCommands;
  final bool startWithCommands;

  const _SideKeyEditor({
    required this.isMac,
    required this.showCommands,
    required this.startWithCommands,
  });

  Future<void> _addKey(BuildContext context) async {
    final choices = _availableKeys.difference(_sideKeys.value.toSet());
    if (choices.isEmpty) return;
    final selected = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(translate('Add')),
        children: [
          for (final key in choices)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(key),
              child: Text(_sideKeyLabel(key, isMac: isMac)),
            ),
        ],
      ),
    );
    if (selected != null && !_sideKeys.value.contains(selected)) {
      await _saveSideKeys([..._sideKeys.value, selected]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editors = [
      _editorList<String>(
        items: _sideKeys,
        label: (key) => _sideKeyLabel(key, isMac: isMac),
        add: () => _addKey(context),
        saveOrder: _saveSideKeys,
        remove: (key) => _saveSideKeys(
            _sideKeys.value.where((item) => item != key).toList()),
      ),
      if (showCommands)
        _editorList<CustomShortcut>(
          items: CustomShortcutStore.shortcuts,
          label: (command) => command.displayName(isMac: isMac),
          subtitle: (command) => command.comboLabel(isMac: isMac),
          add: () => editCustomShortcut(context, isMac: isMac),
          saveOrder: CustomShortcutStore.reorder,
          remove: (command) => CustomShortcutStore.removeAt(
              CustomShortcutStore.shortcuts.value.indexOf(command)),
          edit: (command) => editCustomShortcut(
            context,
            isMac: isMac,
            index: CustomShortcutStore.shortcuts.value.indexOf(command),
          ),
        ),
    ];
    return DefaultTabController(
      length: editors.length,
      initialIndex: showCommands && startWithCommands ? 1 : 0,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.75,
          child: Column(
            children: [
              ListTile(
                title: Text(translate('Keyboard shortcuts'),
                    style: const TextStyle(color: Colors.white)),
                trailing: showCommands
                    ? IconButton(
                        tooltip: translate('Cloud sync'),
                        icon: const Icon(Icons.cloud_outlined,
                            color: Colors.white),
                        onPressed: () => showUuCloudDialog(context),
                      )
                    : null,
              ),
              if (showCommands)
                TabBar(
                  labelColor: Colors.white,
                  unselectedLabelColor: Colors.white70,
                  tabs: [
                    Tab(text: translate('Keyboard')),
                    Tab(text: translate('Quick commands')),
                  ],
                ),
              Expanded(child: TabBarView(children: editors)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _editorList<T extends Object>({
    required ValueListenable<List<T>> items,
    required String Function(T) label,
    String Function(T)? subtitle,
    required VoidCallback add,
    required ValueChanged<List<T>> saveOrder,
    required ValueChanged<T> remove,
    ValueChanged<T>? edit,
  }) {
    return ValueListenableBuilder<List<T>>(
      valueListenable: items,
      builder: (context, list, _) => ReorderableListView.builder(
        buildDefaultDragHandles: false,
        proxyDecorator: (child, _, __) =>
            Material(color: _kKeyColor, child: child),
        header: Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: add,
            icon: const Icon(Icons.add),
            label: Text(translate('Add')),
            style: TextButton.styleFrom(foregroundColor: Colors.white),
          ),
        ),
        itemCount: list.length,
        onReorder: (oldIndex, newIndex) {
          if (!identical(list, items.value)) return;
          final index = newIndex > oldIndex ? newIndex - 1 : newIndex;
          if (index == oldIndex) return;
          final ordered = [...list];
          ordered.insert(index, ordered.removeAt(oldIndex));
          saveOrder(ordered);
        },
        itemBuilder: (context, index) {
          final item = list[index];
          return ListTile(
            key: ValueKey(item),
            textColor: Colors.white,
            iconColor: Colors.white70,
            leading: ReorderableDragStartListener(
              index: index,
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: Icon(Icons.drag_handle),
              ),
            ),
            title: Text(label(item)),
            subtitle: subtitle == null ? null : Text(subtitle(item)),
            onTap: edit == null ? null : () => edit(item),
            trailing: IconButton(
              tooltip: translate('Delete'),
              icon: const Icon(Icons.delete_outline),
              onPressed: () => remove(item),
            ),
          );
        },
      ),
    );
  }
}
