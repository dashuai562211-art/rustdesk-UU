import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/mobile/widgets/uu_cloud.dart';
import 'package:flutter_hbb/mobile/widgets/uu_virtual_keyboard.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';

// Special key names from `KEY_MAP` in src/client.rs. They are sent on their
// own, so modifiers are ignored for them.
const String _kKeyCtrlAltDel = 'CTRL_ALT_DEL';
const String _kKeyLockScreen = 'LOCK_SCREEN';

const Color _kPanelColor = Color(0xFF1F2329);
const Color _kTileColor = Color(0xFF2B3138);

/// Main keys offered in the editor: label -> key name in `KEY_MAP`.
final List<MapEntry<String, String>> kShortcutKeys = [
  for (var c = 'A'.codeUnitAt(0); c <= 'Z'.codeUnitAt(0); c++)
    MapEntry(String.fromCharCode(c), 'VK_${String.fromCharCode(c)}'),
  for (var i = 0; i <= 9; i++) MapEntry('$i', 'VK_$i'),
  for (var i = 1; i <= 12; i++) MapEntry('F$i', 'VK_F$i'),
  const MapEntry('Esc', 'VK_ESCAPE'),
  const MapEntry('Tab', 'VK_TAB'),
  const MapEntry('Enter', 'VK_RETURN'),
  const MapEntry('Space', 'VK_SPACE'),
  const MapEntry('Backspace', 'VK_BACK'),
  const MapEntry('Del', 'VK_DELETE'),
  const MapEntry('Ins', 'VK_INSERT'),
  const MapEntry('Home', 'VK_HOME'),
  const MapEntry('End', 'VK_END'),
  const MapEntry('PgUp', 'VK_PRIOR'),
  const MapEntry('PgDn', 'VK_NEXT'),
  const MapEntry('←', 'VK_LEFT'),
  const MapEntry('↑', 'VK_UP'),
  const MapEntry('→', 'VK_RIGHT'),
  const MapEntry('↓', 'VK_DOWN'),
  const MapEntry('PrtScr', 'VK_SNAPSHOT'),
  const MapEntry('CapsLock', 'VK_CAPITAL'),
  const MapEntry('Menu', 'Apps'),
  const MapEntry(',', 'VK_COMMA'),
  const MapEntry('-', 'VK_MINUS'),
  const MapEntry('=', 'VK_PLUS'),
  const MapEntry('[', 'VK_LBRACKET'),
  const MapEntry(']', 'VK_RBRACKET'),
  const MapEntry(';', 'VK_SEMICOLON'),
  const MapEntry("'", 'VK_QUOTE'),
  const MapEntry('/', 'VK_SLASH'),
  const MapEntry('\\', 'VK_BACKSLASH'),
  const MapEntry('Ctrl+Alt+Del', _kKeyCtrlAltDel),
  const MapEntry('Lock screen', _kKeyLockScreen),
];

bool _isStandaloneKey(String key) =>
    key == _kKeyCtrlAltDel || key == _kKeyLockScreen;

String shortcutKeyLabel(String key) {
  for (final e in kShortcutKeys) {
    if (e.value == key) return translate(e.key);
  }
  return key;
}

/// A user-defined key combination ("quick command"), e.g. Win+D.
class CustomShortcut {
  final String name;
  final bool ctrl;
  final bool alt;
  final bool shift;
  final bool win;

  /// A key name from `KEY_MAP` in src/client.rs, or '' for a modifier-only combo.
  final String key;

  const CustomShortcut({
    required this.name,
    this.ctrl = false,
    this.alt = false,
    this.shift = false,
    this.win = false,
    this.key = '',
  });

  bool get isValid => key.isNotEmpty || ctrl || alt || shift || win;

  String comboLabel({bool isMac = false}) {
    if (_isStandaloneKey(key)) return shortcutKeyLabel(key);
    return [
      if (ctrl) 'Ctrl',
      if (alt) isMac ? 'Option' : 'Alt',
      if (shift) 'Shift',
      if (win) isMac ? 'Cmd' : 'Win',
      if (key.isNotEmpty) shortcutKeyLabel(key),
    ].join(' + ');
  }

  String displayName({bool isMac = false}) =>
      name.trim().isEmpty ? comboLabel(isMac: isMac) : translate(name.trim());

  Map<String, dynamic> toJson() => {
        'name': name,
        'ctrl': ctrl,
        'alt': alt,
        'shift': shift,
        'win': win,
        'key': key,
      };

  static CustomShortcut? fromJson(dynamic json) {
    if (json is! Map) return null;
    final name = json['name'];
    final key = json['key'];
    final s = CustomShortcut(
      name: name is String ? name : '',
      ctrl: json['ctrl'] == true,
      alt: json['alt'] == true,
      shift: json['shift'] == true,
      win: json['win'] == true,
      key: key is String ? key : '',
    );
    return s.isValid ? s : null;
  }
}

/// Sends [s] to the remote side as one key press with its modifiers held.
void sendCustomShortcut(InputModel inputModel, CustomShortcut s) {
  var ctrl = s.ctrl, alt = s.alt, shift = s.shift, win = s.win;
  var key = s.key;
  if (_isStandaloneKey(key)) {
    ctrl = alt = shift = win = false;
  } else if (key.isEmpty) {
    // Modifier-only combo: press the last modifier while holding the others.
    if (win) {
      key = 'Meta';
      win = false;
    } else if (shift) {
      key = 'VK_SHIFT';
      shift = false;
    } else if (alt) {
      key = 'VK_MENU';
      alt = false;
    } else if (ctrl) {
      key = 'VK_CONTROL';
      ctrl = false;
    } else {
      return;
    }
  }
  final oldCtrl = inputModel.ctrl;
  final oldAlt = inputModel.alt;
  final oldShift = inputModel.shift;
  final oldCommand = inputModel.command;
  inputModel.ctrl = ctrl;
  inputModel.alt = alt;
  inputModel.shift = shift;
  inputModel.command = win;
  try {
    inputModel.inputKey(key);
  } finally {
    inputModel.ctrl = oldCtrl;
    inputModel.alt = oldAlt;
    inputModel.shift = oldShift;
    inputModel.command = oldCommand;
  }
}

/// Saved quick commands, kept in the local config so they survive restarts.
class CustomShortcutStore {
  static const String _kOptionKey = 'uu-custom-shortcuts';

  static const List<CustomShortcut> _defaults = [
    CustomShortcut(name: 'Show desktop', win: true, key: 'VK_D'),
    CustomShortcut(name: 'Switch window', alt: true, key: 'VK_TAB'),
    CustomShortcut(
        name: 'Task Manager', ctrl: true, shift: true, key: 'VK_ESCAPE'),
    CustomShortcut(name: 'Close window', alt: true, key: 'VK_F4'),
    CustomShortcut(name: 'File Explorer', win: true, key: 'VK_E'),
    CustomShortcut(name: 'Screenshot', win: true, shift: true, key: 'VK_S'),
    CustomShortcut(name: 'Copy', ctrl: true, key: 'VK_C'),
    CustomShortcut(name: 'Paste', ctrl: true, key: 'VK_V'),
    CustomShortcut(name: 'Undo', ctrl: true, key: 'VK_Z'),
    CustomShortcut(name: 'Select All', ctrl: true, key: 'VK_A'),
    CustomShortcut(name: 'Ctrl+Alt+Del', key: _kKeyCtrlAltDel),
  ];

  static final ValueNotifier<List<CustomShortcut>> shortcuts =
      ValueNotifier(_load());

  static List<CustomShortcut> _load() {
    final raw = bind.mainGetLocalOption(key: _kOptionKey);
    // Empty means never saved: start with the defaults. "[]" stays empty.
    if (raw.isEmpty) return List.unmodifiable(_defaults);
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        return List.unmodifiable(list
            .map(CustomShortcut.fromJson)
            .whereType<CustomShortcut>()
            .toList());
      }
    } catch (e) {
      debugPrint('Failed to load custom shortcuts: $e');
    }
    return List.unmodifiable(_defaults);
  }

  /// Whether this device has ever saved its own list (not just the defaults).
  static bool get hasSavedList =>
      bind.mainGetLocalOption(key: _kOptionKey).isNotEmpty;

  static Future<void> _save(List<CustomShortcut> list,
      {bool fromCloud = false}) async {
    shortcuts.value = List.unmodifiable(list);
    await bind.mainSetLocalOption(
        key: _kOptionKey,
        value: jsonEncode(list.map((e) => e.toJson()).toList()));
    if (!fromCloud) UuCloudSync.instance.onLocalChange();
  }

  /// Replaces the list with one from uu-cloud without marking it as a local edit.
  static Future<void> replaceFromCloud(List<CustomShortcut> list) =>
      _save(list, fromCloud: true);

  static Future<void> add(CustomShortcut s) =>
      _save([...shortcuts.value, s]);

  static Future<void> reorder(List<CustomShortcut> list) => _save(list);

  static Future<void> replaceAt(int index, CustomShortcut s) {
    final list = [...shortcuts.value];
    if (index < 0 || index >= list.length) return Future.value();
    list[index] = s;
    return _save(list);
  }

  static Future<void> removeAt(int index) {
    final list = [...shortcuts.value];
    if (index < 0 || index >= list.length) return Future.value();
    list.removeAt(index);
    return _save(list);
  }
}

/// Bottom panel listing the saved quick commands. Tap sends, long press edits.
Future<void> showCustomShortcutsSheet(
    BuildContext context, InputModel inputModel,
    {bool isMac = false}) {
  if (UuCloudSync.instance.enabled) UuCloudSync.instance.sync();
  return showModalBottomSheet(
    context: context,
    backgroundColor: _kPanelColor,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    builder: (context) =>
        _CustomShortcutsSheet(inputModel: inputModel, isMac: isMac),
  );
}

/// Opens the editor and saves the result. [index] edits an existing entry.
Future<void> editCustomShortcut(BuildContext context,
    {int? index, bool isMac = false}) async {
  final list = CustomShortcutStore.shortcuts.value;
  if (index != null && (index < 0 || index >= list.length)) return;
  final initial = index == null ? null : list[index];
  final result = await showModalBottomSheet<CustomShortcut>(
    context: context,
    backgroundColor: _kPanelColor,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    builder: (context) =>
        _ShortcutEditorSheet(initial: initial, isMac: isMac),
  );
  if (result == null) return;
  if (initial != null) {
    await CustomShortcutStore.replaceAt(
        CustomShortcutStore.shortcuts.value.indexOf(initial), result);
  } else {
    await CustomShortcutStore.add(result);
  }
}

/// Opens the editor for a new combination and returns it without saving it.
Future<CustomShortcut?> pickCustomShortcut(BuildContext context,
        {bool isMac = false}) =>
    showModalBottomSheet<CustomShortcut>(
      context: context,
      backgroundColor: _kPanelColor,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (context) => _ShortcutEditorSheet(isMac: isMac),
    );

class _CustomShortcutsSheet extends StatelessWidget {
  final InputModel inputModel;
  final bool isMac;

  const _CustomShortcutsSheet({required this.inputModel, required this.isMac});

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.6;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _SheetHandle(),
              Row(
                children: [
                  const Icon(Icons.bolt, color: Colors.white),
                  const SizedBox(width: 6),
                  Text(translate('Quick commands'),
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600)),
                  const Spacer(),
                  ValueListenableBuilder<String>(
                    valueListenable: UuCloudSync.instance.status,
                    builder: (context, _, __) => IconButton(
                      icon: Icon(
                          UuCloudSync.instance.enabled
                              ? Icons.cloud_done
                              : Icons.cloud_outlined,
                          color: Colors.white),
                      tooltip: translate('Cloud sync'),
                      onPressed: () => showUuCloudDialog(context),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.add, color: Colors.white),
                    tooltip: translate('Add quick command'),
                    onPressed: () => editCustomShortcut(context, isMac: isMac),
                  ),
                ],
              ),
              Text(translate('Tap to send, long press to edit or delete'),
                  style: const TextStyle(color: Colors.white54, fontSize: 12)),
              const SizedBox(height: 12),
              Flexible(
                child: ValueListenableBuilder<List<CustomShortcut>>(
                  valueListenable: CustomShortcutStore.shortcuts,
                  builder: (context, list, _) {
                    if (list.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(
                          translate('No quick commands yet. Tap + to add one.'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white54),
                        ),
                      );
                    }
                    return LayoutBuilder(builder: (context, constraints) {
                      const spacing = 10.0;
                      final columns = constraints.maxWidth > 480 ? 4 : 3;
                      final tileWidth =
                          (constraints.maxWidth - spacing * (columns - 1)) /
                              columns;
                      return SingleChildScrollView(
                        child: Wrap(
                          spacing: spacing,
                          runSpacing: spacing,
                          children: [
                            for (var i = 0; i < list.length; i++)
                              SizedBox(
                                width: tileWidth,
                                child: _ShortcutTile(
                                  shortcut: list[i],
                                  isMac: isMac,
                                  onTap: () {
                                    sendCustomShortcut(inputModel, list[i]);
                                    HapticFeedback.lightImpact();
                                    Navigator.of(context).pop();
                                  },
                                  onLongPress: () =>
                                      _showShortcutActions(context, i),
                                ),
                              ),
                          ],
                        ),
                      );
                    });
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showShortcutActions(BuildContext context, int index) async {
    final list = CustomShortcutStore.shortcuts.value;
    if (index >= list.length) return;
    final s = list[index];
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.displayName(isMac: isMac)),
        content: Text(s.comboLabel(isMac: isMac)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop('delete'),
            child: Text(translate('Delete'),
                style: const TextStyle(color: Colors.red)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(translate('Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop('edit'),
            child: Text(translate('Edit')),
          ),
        ],
      ),
    );
    if (!context.mounted) return;
    if (action == 'delete') {
      await CustomShortcutStore.removeAt(index);
    } else if (action == 'edit') {
      await editCustomShortcut(context, index: index, isMac: isMac);
    }
  }
}

class _ShortcutTile extends StatelessWidget {
  final CustomShortcut shortcut;
  final bool isMac;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _ShortcutTile({
    required this.shortcut,
    required this.isMac,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: _kTileColor,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: Column(
            children: [
              Text(
                shortcut.displayName(isMac: isMac),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
              const SizedBox(height: 4),
              Text(
                shortcut.comboLabel(isMac: isMac),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white54, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle();

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          width: 36,
          height: 4,
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: Colors.white24,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      );
}

/// Quick command editor: a whole PC keyboard to tap the combination on.
class _ShortcutEditorSheet extends StatefulWidget {
  final CustomShortcut? initial;
  final bool isMac;

  const _ShortcutEditorSheet({this.initial, required this.isMac});

  @override
  State<_ShortcutEditorSheet> createState() => _ShortcutEditorSheetState();
}

class _ShortcutEditorSheetState extends State<_ShortcutEditorSheet> {
  late final TextEditingController _name;
  final Set<UuMod> _mods = {};
  late String _key;

  @override
  void initState() {
    super.initState();
    final s = widget.initial;
    _name = TextEditingController(text: s?.name ?? '');
    if (s != null) {
      if (s.ctrl) _mods.add(UuMod.ctrl);
      if (s.alt) _mods.add(UuMod.alt);
      if (s.shift) _mods.add(UuMod.shift);
      if (s.win) _mods.add(UuMod.win);
    }
    _key = s?.key ?? '';
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  CustomShortcut get _current {
    final standalone = _isStandaloneKey(_key);
    return CustomShortcut(
      name: _name.text.trim(),
      ctrl: !standalone && _mods.contains(UuMod.ctrl),
      alt: !standalone && _mods.contains(UuMod.alt),
      shift: !standalone && _mods.contains(UuMod.shift),
      win: !standalone && _mods.contains(UuMod.win),
      key: _key,
    );
  }

  void _toggleMod(UuMod m) => setState(() {
        // Ctrl+Alt+Del and Lock screen are sent on their own.
        if (_isStandaloneKey(_key)) _key = '';
        if (!_mods.remove(m)) _mods.add(m);
      });

  void _pickKey(String key) => setState(() => _key = _key == key ? '' : key);

  void _pickStandalone(String key) => setState(() {
        _mods.clear();
        _key = _key == key ? '' : key;
      });

  Widget _chip(String label, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: selected ? const Color(0xFF2F7BF6) : _kTileColor,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Text(label,
                style: const TextStyle(color: Colors.white, fontSize: 13)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = _current;
    final isMac = widget.isMac;
    final mq = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: mq.size.height * 0.92),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _SheetHandle(),
                Row(
                  children: [
                    const SizedBox(width: 8),
                    Text(
                      translate(widget.initial == null
                          ? 'Add quick command'
                          : 'Edit quick command'),
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(translate('Cancel'),
                          style: const TextStyle(color: Colors.white70)),
                    ),
                    const SizedBox(width: 4),
                    FilledButton(
                      onPressed: current.isValid
                          ? () => Navigator.of(context).pop(current)
                          : null,
                      child: Text(translate('Save')),
                    ),
                    const SizedBox(width: 8),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  margin: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: _kTileColor,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      Text(
                        current.isValid ? current.comboLabel(isMac: isMac) : '-',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      uuKeyComboHint(translate(
                          'Tap the keys below to build the combination')),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: TextField(
                    controller: _name,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: _kTileColor,
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide.none),
                      labelText: translate('Name (optional)'),
                      labelStyle: const TextStyle(color: Colors.white54),
                      hintText: current.isValid
                          ? current.comboLabel(isMac: isMac)
                          : null,
                      hintStyle: const TextStyle(color: Colors.white30),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      _chip(shortcutKeyLabel(_kKeyCtrlAltDel),
                          _key == _kKeyCtrlAltDel,
                          () => _pickStandalone(_kKeyCtrlAltDel)),
                      _chip(shortcutKeyLabel(_kKeyLockScreen),
                          _key == _kKeyLockScreen,
                          () => _pickStandalone(_kKeyLockScreen)),
                      _chip(translate('Clear'), false, () {
                        setState(() {
                          _mods.clear();
                          _key = '';
                        });
                      }),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                UuKeyComboPicker(
                  mods: _isStandaloneKey(_key) ? const {} : _mods,
                  mainKey: _key,
                  isMac: isMac,
                  onToggleMod: _toggleMod,
                  onKey: _pickKey,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
