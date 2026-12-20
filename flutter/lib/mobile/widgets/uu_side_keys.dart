import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/mobile/widgets/custom_shortcuts.dart';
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

const _leftPanelKeys = [
  'VK_ESCAPE',
  'VK_CONTROL',
  'VK_SHIFT',
  'VK_MENU',
  'Meta',
  'VK_RETURN',
  'VK_BACK',
  'VK_DELETE',
];

const _leftPanelCommands = {
  '微信截图': CustomShortcut(name: '微信截图', ctrl: true, alt: true, key: 'VK_A'),
  'Copy': CustomShortcut(name: 'Copy', ctrl: true, key: 'VK_C'),
  'Paste': CustomShortcut(name: 'Paste', ctrl: true, key: 'VK_V'),
  'Undo': CustomShortcut(name: 'Undo', ctrl: true, key: 'VK_Z'),
  'Select All': CustomShortcut(name: 'Select All', ctrl: true, key: 'VK_A'),
  'Switch window': CustomShortcut(name: 'Switch window', alt: true, key: 'VK_TAB'),
  'Task Manager': CustomShortcut(
      name: 'Task Manager', ctrl: true, shift: true, key: 'VK_ESCAPE'),
};

// Combinations added on the left panel live in its layout as this prefix
// followed by the combination's JSON.
const _leftPanelComboPrefix = 'combo:';

String _leftPanelComboItem(CustomShortcut combo) =>
    _leftPanelComboPrefix + jsonEncode(combo.toJson());

CustomShortcut? _leftPanelCommand(String item) {
  final preset = _leftPanelCommands[item];
  if (preset != null || !item.startsWith(_leftPanelComboPrefix)) return preset;
  try {
    return CustomShortcut.fromJson(
        jsonDecode(item.substring(_leftPanelComboPrefix.length)));
  } on FormatException {
    return null;
  }
}

bool _isLeftPanelKey(String item) => _availableKeys.contains(item);

const _leftPanelLayoutOption = 'uu-left-panel-layout';
final _leftPanelDefaults = [..._leftPanelKeys, ..._leftPanelCommands.keys];
final _leftPanelLayout = ValueNotifier<List<String>>(_loadLeftPanelLayout());
final _sideKeys = ValueNotifier<List<String>>(_loadSideKeys());

List<String> _loadLeftPanelLayout() {
  final raw = bind.mainGetLocalOption(key: _leftPanelLayoutOption);
  if (raw.isNotEmpty) {
    try {
      final items = jsonDecode(raw);
      if (items is List) {
        return List.unmodifiable(items
            .whereType<String>()
            .where((item) =>
                _isLeftPanelKey(item) || _leftPanelCommand(item) != null)
            .toSet());
      }
    } on FormatException catch (error) {
      debugPrint('Failed to load left panel layout: $error');
    }
  }
  return _leftPanelDefaults;
}

Future<void> _saveLeftPanelLayout(List<String> items) {
  _leftPanelLayout.value = List.unmodifiable(items);
  return bind.mainSetLocalOption(
      key: _leftPanelLayoutOption, value: jsonEncode(items));
}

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

  final VoidCallback onAddCommand;
  final VoidCallback onCollapse;

  /// Asks for a new key combination for the left panel; null offers none.
  final Future<CustomShortcut?> Function()? onPickCombo;

  const UuSideKeys({
    Key? key,
    required this.inputModel,
    required this.isMac,
    required this.vertical,
    required this.showShortcuts,
    required this.onPcKeyboard,
    required this.onAddCommand,
    required this.onCollapse,
    this.onHideIme,
    this.onPickCombo,
  }) : super(key: key);

  /// Height of the band in portrait.
  static double bandHeight({required bool showShortcuts}) =>
      showShortcuts ? 88 : 48;

  @override
  State<UuSideKeys> createState() => _UuSideKeysState();
}

class _UuSideKeysState extends State<UuSideKeys> {
  InputModel get _im => widget.inputModel;
  bool _editing = false;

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

  Widget _btn(String label, VoidCallback? onTap,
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
        onTap: onTap == null
            ? null
            : () {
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
      _btn('', _toggleEditing,
          icon: _editing ? Icons.check : Icons.edit_outlined,
          active: _editing,
          width: width,
          tooltip: _editing ? translate('OK') : translate('Edit')),
      if (widget.vertical || widget.onHideIme != null)
        _btn('', widget.onHideIme,
            icon: Icons.keyboard_hide_outlined,
            width: width,
            tooltip: translate('Hide keyboard')),
    ];
  }

  void _toggleEditing() {
    setState(() {
      _editing = !_editing;
      if (_editing) {
        _im.ctrl = _im.alt = _im.shift = _im.command = false;
      }
    });
  }

  Future<void> _addKey() async {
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
              child: Text(_sideKeyLabel(key, isMac: widget.isMac)),
            ),
        ],
      ),
    );
    if (selected != null && !_sideKeys.value.contains(selected)) {
      await _saveSideKeys([..._sideKeys.value, selected]);
    }
  }

  List<Widget> _keys({double? width}) => [
        if (_editing && _sideKeys.value.length < _availableKeys.length)
          _btn('', _addKey,
              icon: Icons.add, width: width, tooltip: translate('Add')),
        for (final key in _sideKeys.value)
          if (_editing)
            _editableKey(
              key,
              _keyButton(key, width: width),
              onDelete: () => _saveSideKeys(
                  _sideKeys.value.where((item) => item != key).toList()),
              onMove: (source) =>
                  _moveItem(source, key, _sideKeys.value, _saveSideKeys),
            )
          else
            _keyButton(key, width: width),
      ];

  Widget _keyButton(String key, {double? width}) {
    final label = _sideKeyLabel(key, isMac: widget.isMac);
    if (_editing) {
      return _btn(label, null, icon: _keyIcons[key], width: width);
    }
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
        if (_editing)
          _btn('', widget.onAddCommand,
              icon: Icons.add,
              width: width,
              tooltip: translate('Add quick command')),
        for (final command in CustomShortcutStore.shortcuts.value)
          _shortcutButton(command, width),
      ];

  Widget _shortcutButton(CustomShortcut command, double? width) {
    final label = command.displayName(isMac: widget.isMac);
    if (!_editing) {
      return _btn(label, () => sendCustomShortcut(_im, command),
          width: width, onLongPress: _toggleEditing);
    }
    return _editableKey(
      command,
      _btn(label, null, width: width),
      onDelete: () => CustomShortcutStore.removeAt(
          CustomShortcutStore.shortcuts.value.indexOf(command)),
      onMove: (source) => _moveItem(
          source, command, CustomShortcutStore.shortcuts.value,
          CustomShortcutStore.reorder),
    );
  }

  List<Widget> _leftPanelButtons(List<String> layout, double width,
      {required bool commands}) {
    final missing = (commands ? _leftPanelCommands.keys : _availableKeys)
        .where((item) => !layout.contains(item))
        .toList();
    final combo = commands && widget.onPickCombo != null;
    return [
      if (_editing && (combo || missing.isNotEmpty))
        _btn('', () => _addLeftPanelItem(missing, combo: combo),
            icon: Icons.add, width: width, tooltip: translate('Add')),
      for (final item in layout)
        if (_isLeftPanelKey(item) != commands) _leftPanelButton(item, width),
    ];
  }

  Future<void> _addLeftPanelItem(List<String> choices,
      {bool combo = false}) async {
    var selected = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(translate('Add')),
        children: [
          if (combo)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(_leftPanelComboPrefix),
              child: Text(translate('Custom key combination')),
            ),
          for (final item in choices)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(item),
              child: Text(_leftPanelCommands[item]
                      ?.displayName(isMac: widget.isMac) ??
                  _sideKeyLabel(item, isMac: widget.isMac)),
            ),
        ],
      ),
    );
    if (selected == _leftPanelComboPrefix) {
      final picked = await widget.onPickCombo?.call();
      selected = picked == null ? null : _leftPanelComboItem(picked);
    }
    final layout = _leftPanelLayout.value;
    if (selected != null && !layout.contains(selected)) {
      await _saveLeftPanelLayout([...layout, selected]);
    }
  }

  Widget _leftPanelButton(String item, double width) {
    final command = _leftPanelCommand(item);
    final button = command == null
        ? _keyButton(item, width: width)
        : _btn(
            command.displayName(isMac: widget.isMac),
            _editing ? null : () => sendCustomShortcut(_im, command),
            width: width,
            onLongPress: _editing ? null : _toggleEditing,
          );
    if (!_editing) return button;
    return _editableKey(
      item,
      button,
      onDelete: () => _saveLeftPanelLayout(
          _leftPanelLayout.value.where((entry) => entry != item).toList()),
      onMove: (source) {
        if (_isLeftPanelKey(source) == (command == null)) {
          _moveItem(source, item, _leftPanelLayout.value, _saveLeftPanelLayout);
        }
      },
    );
  }

  void _moveItem<T>(
      T source, T target, List<T> items, ValueChanged<List<T>> save) {
    final from = items.indexOf(source);
    final to = items.indexOf(target);
    if (from < 0 || to < 0 || from == to) return;
    final ordered = [...items];
    ordered.insert(to, ordered.removeAt(from));
    save(ordered);
  }

  Widget _editableKey<T extends Object>(T item, Widget button,
      {required VoidCallback onDelete, required ValueChanged<T> onMove}) {
    return UuEditableKeyTile<T>(
      key: ValueKey(item),
      item: item,
      deleteLabel: translate('Delete'),
      onDelete: onDelete,
      onMove: onMove,
      child: button,
    );
  }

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
          child: Column(
            children: [
              Expanded(
                child: ValueListenableBuilder<List<String>>(
                  valueListenable: _leftPanelLayout,
                  builder: (context, layout, _) => ListView(
                    padding: const EdgeInsets.all(3),
                    children: [
                      Wrap(children: _actions(width: half)),
                      const Divider(color: Colors.white12, height: 8),
                      Wrap(
                          children: _leftPanelButtons(layout, half,
                              commands: false)),
                      if (widget.showShortcuts) ...[
                        const Divider(color: Colors.white12, height: 8),
                        ..._leftPanelButtons(layout, inner - 4,
                            commands: true),
                      ],
                    ],
                  ),
                ),
              ),
              _btn(translate('Hide toolbar'), widget.onCollapse,
                  width: inner - 4),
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

class UuSideKeysExpandButton extends StatelessWidget {
  const UuSideKeysExpandButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Material(
        color: _kPanelColor,
        borderRadius: const BorderRadius.only(topRight: Radius.circular(8)),
        child: IconButton(
          tooltip: translate('Show Toolbar'),
          onPressed: onPressed,
          icon: const Icon(Icons.chevron_right, color: Colors.white),
        ),
      );
}

class UuEditableKeyTile<T extends Object> extends StatefulWidget {
  const UuEditableKeyTile({
    super.key,
    required this.item,
    required this.deleteLabel,
    required this.onDelete,
    required this.onMove,
    required this.child,
  });

  final T item;
  final String deleteLabel;
  final VoidCallback onDelete;
  final ValueChanged<T> onMove;
  final Widget child;

  @override
  State<UuEditableKeyTile<T>> createState() => _UuEditableKeyTileState<T>();
}

class _UuEditableKeyTileState<T extends Object>
    extends State<UuEditableKeyTile<T>> {
  EdgeDraggingAutoScroller? _autoScroller;

  void _stopAutoScroll() {
    _autoScroller?.stopAutoScroll();
    _autoScroller = null;
  }

  @override
  void dispose() {
    _stopAutoScroll();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DragTarget<T>(
      onWillAcceptWithDetails: (details) => details.data != widget.item,
      onAcceptWithDetails: (details) => widget.onMove(details.data),
      builder: (context, hovering, _) => LongPressDraggable<T>(
        data: widget.item,
        maxSimultaneousDrags: 1,
        onDragUpdate: (details) {
          final scrollable = Scrollable.maybeOf(context);
          if (scrollable == null) return;
          _autoScroller ??=
              EdgeDraggingAutoScroller(scrollable, velocityScalar: 20);
          _autoScroller!.startAutoScrollIfNecessary(Rect.fromCenter(
              center: details.globalPosition, width: 32, height: 32));
        },
        onDragCompleted: _stopAutoScroll,
        onDraggableCanceled: (_, __) => _stopAutoScroll(),
        feedback: Material(
          color: Colors.transparent,
          child: widget.child,
        ),
        childWhenDragging: Opacity(opacity: 0.35, child: widget.child),
        child: Stack(
          children: [
            if (hovering.isEmpty)
              widget.child
            else
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: _kActiveColor),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: widget.child,
              ),
            Positioned(
              top: 0,
              right: 0,
              child: Tooltip(
                message: widget.deleteLabel,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onDelete,
                  child: const SizedBox(
                    width: 22,
                    height: 20,
                    child: Align(
                      alignment: Alignment.topRight,
                      child: CircleAvatar(
                        radius: 8,
                        backgroundColor: Color(0xFFB42318),
                        child: Icon(Icons.close, color: Colors.white, size: 12),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
