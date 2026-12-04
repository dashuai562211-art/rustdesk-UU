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

  /// Opens the quick commands sheet, to edit or delete them.
  final VoidCallback onManageShortcuts;

  const UuSideKeys({
    Key? key,
    required this.inputModel,
    required this.isMac,
    required this.vertical,
    required this.showShortcuts,
    required this.onPcKeyboard,
    required this.onManageShortcuts,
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
    uuSideKeysPinned.addListener(_changed);
  }

  @override
  void dispose() {
    CustomShortcutStore.shortcuts.removeListener(_changed);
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
      if (widget.onHideIme != null)
        _btn('', widget.onHideIme!,
            icon: Icons.keyboard_hide_outlined,
            width: width,
            tooltip: translate('Hide keyboard')),
    ];
  }

  List<Widget> _keys({double? width}) {
    Widget send(String label, String name, {IconData? icon}) =>
        _btn(label, () => _im.inputKey(name), icon: icon, width: width);
    // Modifiers stay on until tapped again, and apply to the next keys,
    // quick commands and mouse clicks.
    Widget mod(String label, bool on, void Function(bool) set) =>
        _btn(label, () => setState(() => set(!on)), active: on, width: width);
    final isMac = widget.isMac;
    return [
      send('Esc', 'VK_ESCAPE'),
      send('Tab', 'VK_TAB'),
      mod('Ctrl', _im.ctrl, (v) => _im.ctrl = v),
      mod('Shift', _im.shift, (v) => _im.shift = v),
      mod(isMac ? 'Opt' : 'Alt', _im.alt, (v) => _im.alt = v),
      mod(isMac ? 'Cmd' : 'Win', _im.command, (v) => _im.command = v),
      send('', 'VK_LEFT', icon: Icons.keyboard_arrow_left),
      send('', 'VK_UP', icon: Icons.keyboard_arrow_up),
      send('', 'VK_DOWN', icon: Icons.keyboard_arrow_down),
      send('', 'VK_RIGHT', icon: Icons.keyboard_arrow_right),
      send('', 'VK_RETURN', icon: Icons.keyboard_return),
      send('', 'VK_BACK', icon: Icons.backspace_outlined),
      send('Del', 'VK_DELETE'),
      send('Home', 'VK_HOME'),
      send('End', 'VK_END'),
      send('PgUp', 'VK_PRIOR'),
      send('PgDn', 'VK_NEXT'),
    ];
  }

  List<Widget> _shortcuts({double? width}) => [
        for (final s in CustomShortcutStore.shortcuts.value)
          _btn(s.displayName(isMac: widget.isMac),
              () => sendCustomShortcut(_im, s),
              width: width, onLongPress: widget.onManageShortcuts),
        _btn('', () => editCustomShortcut(context, isMac: widget.isMac),
            icon: Icons.add,
            width: width,
            tooltip: translate('Add quick command')),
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
