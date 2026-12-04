import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';

// rustdesk-UU: an on-screen PC keyboard. The same layout is used to type on
// the remote computer and to pick the keys of a quick command.

const Color _kKeyboardColor = Color(0xF21C1F24);
const Color _kKeyColor = Color(0xFF3A3F47);
const Color _kFuncKeyColor = Color(0xFF2C3036);
const Color _kKeyPressedColor = Color(0xFF59606B);
const Color _kActiveColor = Color(0xFF2F7BF6);
const Color _kLockedColor = Color(0xFF1B5ED0);
const Color _kSubtleText = Color(0xFF9AA0A8);

/// Which keyboard the toolbar's keyboard button opens: 'system' or 'pc'.
const String kUuOptionKeyboardMode = 'uu-keyboard-mode';

enum UuMod { ctrl, alt, shift, win }

class UuKey {
  final String label;
  final String? shiftLabel;

  /// A key name from `KEY_MAP` in src/client.rs, or '' for a key that has
  /// none and is typed as [text] instead.
  final String name;
  final String? text;
  final String? shiftText;
  final double flex;
  final UuMod? mod;
  final IconData? icon;
  final bool repeat;

  /// Keys such as Tab and Enter, drawn in the darker color.
  final bool func;

  const UuKey(
    this.label,
    this.name, {
    this.shiftLabel,
    this.text,
    this.shiftText,
    this.flex = 1,
    this.mod,
    this.icon,
    this.repeat = true,
    this.func = false,
  });

  bool get isTextOnly => name.isEmpty && mod == null;
}

// Letters are labeled in capitals, like on a real keyboard.
UuKey _chr(String c) => UuKey(c.toUpperCase(), 'VK_${c.toUpperCase()}');

UuKey _sym(String c, String name, String shifted) =>
    UuKey(c, name, shiftLabel: shifted);

// Each row adds up to 14.5 key widths so the columns line up. Esc sits at
// the top left as on compact laptop keyboards; ` moves to the top row.
final List<List<UuKey>> _kMainRows = [
  [
    const UuKey('Esc', 'VK_ESCAPE', repeat: false, func: true),
    for (final e in const [
      ['1', '!'],
      ['2', '@'],
      ['3', '#'],
      ['4', r'$'],
      ['5', '%'],
      ['6', '^'],
      ['7', '&'],
      ['8', '*'],
      ['9', '('],
      ['0', ')'],
    ])
      _sym(e[0], 'VK_${e[0]}', e[1]),
    _sym('-', 'VK_MINUS', '_'),
    _sym('=', 'VK_PLUS', '+'),
    const UuKey('Backspace', 'VK_BACK',
        flex: 1.5, icon: Icons.backspace_outlined, func: true),
  ],
  [
    const UuKey('Tab', 'VK_TAB', flex: 1.5, repeat: false, func: true),
    for (final c in 'qwertyuiop'.split('')) _chr(c),
    _sym('[', 'VK_LBRACKET', '{'),
    _sym(']', 'VK_RBRACKET', '}'),
    _sym('\\', 'VK_BACKSLASH', '|'),
  ],
  [
    const UuKey('Caps', 'VK_CAPITAL', flex: 1.75, repeat: false, func: true),
    for (final c in 'asdfghjkl'.split('')) _chr(c),
    _sym(';', 'VK_SEMICOLON', ':'),
    _sym("'", 'VK_QUOTE', '"'),
    const UuKey('Enter', 'VK_RETURN', flex: 1.75, repeat: false, func: true),
  ],
  [
    const UuKey('Shift', '', flex: 2.25, mod: UuMod.shift, func: true),
    for (final c in 'zxcvbnm'.split('')) _chr(c),
    _sym(',', 'VK_COMMA', '<'),
    const UuKey('.', '', text: '.', shiftLabel: '>', shiftText: '>'),
    _sym('/', 'VK_SLASH', '?'),
    const UuKey('Up', 'VK_UP', icon: Icons.keyboard_arrow_up, func: true),
    const UuKey('Shift', '', flex: 1.25, mod: UuMod.shift, func: true),
  ],
  [
    const UuKey('Ctrl', '', flex: 1.5, mod: UuMod.ctrl, func: true),
    const UuKey('Win', '', flex: 1.25, mod: UuMod.win, func: true),
    const UuKey('Alt', '', flex: 1.25, mod: UuMod.alt, func: true),
    const UuKey('Space', 'VK_SPACE', flex: 6.5),
    const UuKey('Alt', '', mod: UuMod.alt, func: true),
    const UuKey('Left', 'VK_LEFT', icon: Icons.keyboard_arrow_left, func: true),
    const UuKey('Down', 'VK_DOWN', icon: Icons.keyboard_arrow_down, func: true),
    const UuKey('Right', 'VK_RIGHT',
        icon: Icons.keyboard_arrow_right, func: true),
  ],
];

final List<UuKey> _kFunctionRow = [
  const UuKey('`', '', text: '`', shiftLabel: '~', shiftText: '~'),
  for (var i = 1; i <= 12; i++)
    UuKey('F$i', 'VK_F$i', repeat: false, func: true),
  const UuKey('PrtSc', 'VK_SNAPSHOT', repeat: false, func: true),
  const UuKey('Ins', 'VK_INSERT', repeat: false, func: true),
  const UuKey('Del', 'VK_DELETE', func: true),
  const UuKey('Home', 'VK_HOME', repeat: false, func: true),
  const UuKey('End', 'VK_END', repeat: false, func: true),
  const UuKey('PgUp', 'VK_PRIOR', func: true),
  const UuKey('PgDn', 'VK_NEXT', func: true),
];

/// Key height for the current screen: smaller in landscape, where the
/// keyboard competes with the remote screen for the short side.
double uuKeyHeight(BuildContext context) {
  final size = MediaQuery.of(context).size;
  final landscape = size.width > size.height;
  return (size.height * (landscape ? 0.078 : 0.058)).clamp(28.0, 46.0);
}

/// The keys, laid out like a laptop keyboard. Stateless: callers decide what
/// a press does and which keys look active.
class UuKeyboardLayout extends StatelessWidget {
  final bool isMac;
  final bool showFunctionRow;
  final bool allowRepeat;

  /// Press on a completed tap instead of on touch down, for keyboards inside
  /// something that scrolls, so starting a scroll on a key presses nothing.
  final bool tapOnly;
  final double keyHeight;
  final bool Function(UuKey key) isActive;
  final bool Function(UuKey key)? isLocked;
  final bool Function(UuKey key)? isEnabled;
  final ValueChanged<UuKey> onPress;

  /// Called when the finger lifts off a key pressed with [onPress]. Not used
  /// with [tapOnly].
  final ValueChanged<UuKey>? onRelease;

  const UuKeyboardLayout({
    Key? key,
    required this.isMac,
    required this.keyHeight,
    required this.isActive,
    required this.onPress,
    this.onRelease,
    this.showFunctionRow = true,
    this.allowRepeat = true,
    this.tapOnly = false,
    this.isLocked,
    this.isEnabled,
  }) : super(key: key);

  static const double _gap = 4;

  String _label(UuKey k) {
    if (k.mod == UuMod.win) return isMac ? 'Cmd' : 'Win';
    if (k.mod == UuMod.alt) return isMac ? 'Opt' : 'Alt';
    return k.label;
  }

  Widget _cap(UuKey k, {bool inScroller = false}) => _UuKeyCap(
        label: _label(k),
        // The shifted character, printed small above, like on a keycap.
        subLabel: k.shiftLabel,
        icon: k.icon,
        func: k.func,
        active: isActive(k),
        locked: isLocked?.call(k) ?? false,
        enabled: isEnabled?.call(k) ?? true,
        tapOnly: tapOnly || inScroller,
        repeat:
            allowRepeat && !tapOnly && !inScroller && k.repeat && k.mod == null,
        height: keyHeight,
        onPress: () => onPress(k),
        onRelease: onRelease == null ? null : () => onRelease!(k),
      );

  Widget _row(List<UuKey> keys) => Row(
        children: [
          for (final k in keys)
            Expanded(
              flex: (k.flex * 100).round(),
              child: Padding(
                padding: const EdgeInsets.all(_gap / 2),
                child: _cap(k),
              ),
            ),
        ],
      );

  Widget _functionRow(double width) {
    const minKeyWidth = 40.0;
    if (_kFunctionRow.length * minKeyWidth <= width) {
      return _row(_kFunctionRow);
    }
    // Too narrow for every key: scroll sideways.
    return SizedBox(
      height: keyHeight + _gap,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final k in _kFunctionRow)
            Padding(
              padding: const EdgeInsets.all(_gap / 2),
              child: SizedBox(width: 46, child: _cap(k, inScroller: true)),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showFunctionRow) _functionRow(constraints.maxWidth),
          for (final row in _kMainRows) _row(row),
        ],
      ),
    );
  }
}

class _UuKeyCap extends StatefulWidget {
  final String label;
  final String? subLabel;
  final IconData? icon;
  final bool func;
  final bool active;
  final bool locked;
  final bool enabled;
  final bool tapOnly;
  final bool repeat;
  final double height;
  final VoidCallback onPress;
  final VoidCallback? onRelease;

  const _UuKeyCap({
    required this.label,
    this.subLabel,
    this.onRelease,
    required this.icon,
    required this.func,
    required this.active,
    required this.locked,
    required this.enabled,
    required this.tapOnly,
    required this.repeat,
    required this.height,
    required this.onPress,
  });

  @override
  State<_UuKeyCap> createState() => _UuKeyCapState();
}

class _UuKeyCapState extends State<_UuKeyCap> {
  static const _repeatDelay = Duration(milliseconds: 400);
  static const _repeatInterval = Duration(milliseconds: 55);

  bool _down = false;
  Timer? _repeatTimer;

  @override
  void dispose() {
    _repeatTimer?.cancel();
    super.dispose();
  }

  void _onDown(PointerDownEvent _) {
    if (!widget.enabled) return;
    setState(() => _down = true);
    widget.onPress();
    if (widget.repeat) {
      _repeatTimer = Timer(_repeatDelay, () {
        _repeatTimer = Timer.periodic(_repeatInterval, (_) => widget.onPress());
      });
    }
  }

  void _onUp(PointerEvent _) {
    _repeatTimer?.cancel();
    _repeatTimer = null;
    if (_down) {
      setState(() => _down = false);
      widget.onRelease?.call();
    }
  }

  void _setDown(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final Color color;
    if (widget.locked) {
      color = _kLockedColor;
    } else if (widget.active) {
      color = _kActiveColor;
    } else if (_down) {
      color = _kKeyPressedColor;
    } else {
      color = widget.func ? _kFuncKeyColor : _kKeyColor;
    }
    final fg = widget.enabled ? Colors.white : Colors.white24;
    final single = widget.label.length == 1;
    final cap = Container(
        height: widget.height,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(6),
          border: widget.locked
              ? Border.all(color: Colors.white70, width: 1.2)
              : null,
        ),
        alignment: Alignment.center,
        child: widget.icon != null
            ? Icon(widget.icon, color: fg, size: 18)
            : widget.subLabel != null
                ? FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(widget.subLabel!,
                            style: TextStyle(
                                color: widget.enabled
                                    ? Colors.white54
                                    : Colors.white24,
                                fontSize: 10,
                                height: 1.1)),
                        Text(widget.label,
                            style: TextStyle(
                                color: fg,
                                fontSize: 15,
                                height: 1.1,
                                fontWeight: FontWeight.w500)),
                      ],
                    ),
                  )
                : FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    style: TextStyle(
                      color: fg,
                      fontSize: single ? 16 : 12,
                      fontWeight: single ? FontWeight.w500 : FontWeight.w400,
                    ),
                  ),
                ),
              ),
    );
    if (widget.tapOnly) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.enabled ? (_) => _setDown(true) : null,
        onTapCancel: () => _setDown(false),
        onTapUp: widget.enabled
            ? (_) {
                _setDown(false);
                widget.onPress();
              }
            : null,
        child: cap,
      );
    }
    return Listener(
      onPointerDown: _onDown,
      onPointerUp: _onUp,
      onPointerCancel: _onUp,
      child: cap,
    );
  }
}

// ---------------------------------------------------------------------------
// Typing on the remote computer
// ---------------------------------------------------------------------------

/// The PC keyboard shown at the bottom of the remote page.
///
/// Ctrl, Alt, Shift and Win work like real keys: hold one and press another
/// key (two fingers) for a combination; tap one on its own to send just that
/// key (Shift switches the remote input method, Win opens Start). Holding one
/// for half a second without another key keeps it on for the next key, for
/// one-handed combinations; tap it again to let go. While a modifier is on it
/// also applies to mouse clicks, e.g. Ctrl + click.
class UuPcKeyboard extends StatefulWidget {
  final InputModel inputModel;
  final bool isMac;
  final VoidCallback onClose;
  final VoidCallback onSwitchToSystem;
  final VoidCallback? onQuickCommands;

  const UuPcKeyboard({
    Key? key,
    required this.inputModel,
    required this.isMac,
    required this.onClose,
    required this.onSwitchToSystem,
    this.onQuickCommands,
  }) : super(key: key);

  @override
  State<UuPcKeyboard> createState() => _UuPcKeyboardState();
}

class _UuPcKeyboardState extends State<UuPcKeyboard> {
  static const _latchDelay = Duration(milliseconds: 450);
  static const Map<UuMod, String> _modKeyNames = {
    UuMod.ctrl: 'VK_CONTROL',
    UuMod.alt: 'VK_MENU',
    UuMod.shift: 'VK_SHIFT',
    UuMod.win: 'Meta',
  };

  bool? _showFunctionRow;

  /// Modifiers with a finger on them right now.
  final Set<UuMod> _held = {};

  /// Modifiers kept on for the next key by a long press.
  final Set<UuMod> _latched = {};

  /// Held modifiers another key was pressed with, so lifting them sends
  /// nothing on its own.
  final Set<UuMod> _used = {};

  /// Modifiers that were latched when the current press began: this press
  /// lets them go.
  final Set<UuMod> _releasing = {};
  final Map<UuMod, Timer> _latchTimers = {};

  InputModel get _im => widget.inputModel;

  @override
  void dispose() {
    for (final t in _latchTimers.values) {
      t.cancel();
    }
    _im.ctrl = _im.alt = _im.shift = _im.command = false;
    super.dispose();
  }

  bool _isOn(UuMod m) {
    switch (m) {
      case UuMod.ctrl:
        return _im.ctrl;
      case UuMod.alt:
        return _im.alt;
      case UuMod.shift:
        return _im.shift;
      case UuMod.win:
        return _im.command;
    }
  }

  void _set(UuMod m, bool v) {
    switch (m) {
      case UuMod.ctrl:
        _im.ctrl = v;
      case UuMod.alt:
        _im.alt = v;
      case UuMod.shift:
        _im.shift = v;
      case UuMod.win:
        _im.command = v;
    }
  }

  void _modDown(UuMod m) {
    HapticFeedback.selectionClick();
    setState(() {
      _held.add(m);
      _used.remove(m);
      if (_latched.remove(m)) _releasing.add(m);
      _set(m, true);
    });
    _latchTimers[m]?.cancel();
    _latchTimers[m] = Timer(_latchDelay, () {
      if (!mounted ||
          !_held.contains(m) ||
          _used.contains(m) ||
          _releasing.contains(m)) {
        return;
      }
      HapticFeedback.mediumImpact();
      setState(() => _latched.add(m));
    });
  }

  void _modUp(UuMod m) {
    _latchTimers.remove(m)?.cancel();
    final latchedNow = _latched.contains(m);
    final alone = !_used.contains(m) && !latchedNow && !_releasing.contains(m);
    setState(() {
      _held.remove(m);
      _releasing.remove(m);
      if (!latchedNow) _set(m, false);
    });
    if (alone) {
      // A quick tap on its own sends the key itself, with any other
      // modifier still on (e.g. Ctrl + Shift switches keyboard layouts).
      _im.inputKey(_modKeyNames[m]!);
    }
  }

  void _press(UuKey k) {
    final mod = k.mod;
    if (mod != null) {
      _modDown(mod);
      return;
    }
    HapticFeedback.lightImpact();
    if (k.isTextOnly) {
      // No key name for this character: type it as text (ignores modifiers).
      final text = _im.shift ? (k.shiftText ?? k.text) : k.text;
      if (text != null) {
        bind.sessionInputString(sessionId: _im.sessionId, value: text);
      }
    } else {
      _im.inputKey(k.name);
    }
    setState(() {
      _used.addAll(_held);
      // Latched modifiers last for one key. A held one that got latched
      // while this key was pressed just stays a held modifier.
      for (final m in _latched.toList()) {
        _latched.remove(m);
        if (!_held.contains(m)) _set(m, false);
      }
    });
  }

  void _release(UuKey k) {
    final mod = k.mod;
    if (mod != null) _modUp(mod);
  }

  Widget _barButton(String label, IconData icon, VoidCallback onTap,
      {bool active = false}) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Material(
        color: active ? _kActiveColor : _kFuncKeyColor,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: Colors.white),
                const SizedBox(width: 4),
                Text(label,
                    style: const TextStyle(color: Colors.white, fontSize: 12)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final showFn = _showFunctionRow ?? size.height > size.width;
    return Material(
      color: _kKeyboardColor,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 32,
                child: Row(
                  children: [
                    const SizedBox(width: 2),
                    _barButton(translate('Input method'), Icons.language,
                        widget.onSwitchToSystem),
                    _barButton('F1-F12', Icons.keyboard_command_key,
                        () => setState(() => _showFunctionRow = !showFn),
                        active: showFn),
                    if (widget.onQuickCommands != null)
                      _barButton(translate('Quick commands'), Icons.bolt,
                          widget.onQuickCommands!),
                    const Spacer(),
                    IconButton(
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      tooltip: translate('Hide keyboard'),
                      icon: const Icon(Icons.keyboard_hide_outlined,
                          color: Colors.white),
                      onPressed: widget.onClose,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              UuKeyboardLayout(
                isMac: widget.isMac,
                keyHeight: uuKeyHeight(context),
                showFunctionRow: showFn,
                isActive: (k) => k.mod != null && _isOn(k.mod!),
                isLocked: (k) => k.mod != null && _latched.contains(k.mod),
                onPress: _press,
                onRelease: _release,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Picking the keys of a quick command
// ---------------------------------------------------------------------------

/// The keyboard as a picker: modifiers toggle, any other key becomes the
/// main key (tap it again to clear it). Keys with no key name are disabled.
class UuKeyComboPicker extends StatelessWidget {
  final Set<UuMod> mods;
  final String mainKey;
  final bool isMac;
  final ValueChanged<UuMod> onToggleMod;
  final ValueChanged<String> onKey;

  const UuKeyComboPicker({
    Key? key,
    required this.mods,
    required this.mainKey,
    required this.isMac,
    required this.onToggleMod,
    required this.onKey,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return UuKeyboardLayout(
      isMac: isMac,
      keyHeight: uuKeyHeight(context),
      allowRepeat: false,
      tapOnly: true,
      isActive: (k) => k.mod != null
          ? mods.contains(k.mod)
          : k.name.isNotEmpty && k.name == mainKey,
      isEnabled: (k) => !k.isTextOnly,
      onPress: (k) {
        HapticFeedback.selectionClick();
        if (k.mod != null) {
          onToggleMod(k.mod!);
        } else {
          onKey(k.name);
        }
      },
    );
  }
}

/// Hint under the combo preview of the quick command editor.
Widget uuKeyComboHint(String text) => Text(text,
    textAlign: TextAlign.center,
    style: const TextStyle(color: _kSubtleText, fontSize: 12));
