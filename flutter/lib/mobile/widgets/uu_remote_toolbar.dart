import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/common/widgets/toolbar.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

// rustdesk-UU remote-control UI: a labeled toolbar (right rail in landscape,
// bottom bar in portrait) and an "operation" panel that groups the session
// controls with plain-language labels.

const Color _kBarColor = Color(0xE61C1F24);
const Color _kPanelColor = Color(0xF21C1F24);
const Color _kCardColor = Color(0xFF2A2E35);
const Color _kTileColor = Color(0xFF353A42);
const Color _kActiveColor = Color(0xFF2F7BF6);
const Color _kSubtleText = Color(0xFF9AA0A8);

// ---------------------------------------------------------------------------
// Privacy screen
// ---------------------------------------------------------------------------

const String kUuOptionAutoPrivacyMode = 'uu-auto-privacy-mode';

/// Whether privacy mode is turned on automatically after connecting. On by default.
bool get uuAutoPrivacyMode =>
    bind.mainGetLocalOption(key: kUuOptionAutoPrivacyMode) != 'N';

Future<void> setUuAutoPrivacyMode(bool on) => bind.mainSetLocalOption(
    key: kUuOptionAutoPrivacyMode, value: on ? 'Y' : 'N');

List<dynamic>? _privacyModeImpls(PeerInfo pi) =>
    pi.platformAdditions[kPlatformAdditionsSupportedPrivacyModeImpl]
        as List<dynamic>?;

/// Whether this session can turn privacy mode on.
bool uuPrivacyModeAvailable(FFI ffi) {
  final m = ffi.ffiModel;
  if (!m.pi.features.privacyMode || !m.keyboard || m.viewOnly) return false;
  if (m.permissions['privacy_mode'] == false) return false;
  final impls = _privacyModeImpls(m.pi);
  return impls == null || impls.isNotEmpty;
}

/// Turns privacy mode on or off for [peerId]. Uses the peer's first
/// implementation, which on Windows is the overlay one (no display changes).
/// Returns false, with a toast unless [quiet], when it cannot be turned on.
bool uuSetPrivacyMode(FFI ffi, String peerId, bool on, {bool quiet = false}) {
  final state = PrivacyModeState.find(peerId);
  final pi = ffi.ffiModel.pi;
  final sid = ffi.sessionId;
  final impls = _privacyModeImpls(pi);
  if (!on) {
    if (state.isEmpty) return true;
    if (impls == null) {
      bind.sessionToggleOption(sessionId: sid, value: 'privacy-mode');
    } else {
      bind.sessionTogglePrivacyMode(
          sessionId: sid, implKey: state.value, on: false);
    }
    togglePrivacyModeTime = DateTime.now();
    return true;
  }
  if (state.isNotEmpty) return true;
  if (!uuPrivacyModeAvailable(ffi)) {
    if (!quiet) {
      showToast(translate('Privacy mode is not supported by the remote device'));
    }
    return false;
  }
  final implKey = impls == null
      ? kPrivacyModeImplMag
      : (impls[0] as List<dynamic>)[0] as String;
  // Same rule as the toolbar menu: some implementations need display 1.
  final displayOk = allowDisplaySwitchInPrivacyMode(pi, implKey) ||
      (pi.currentDisplay == 0 &&
          !bind.sessionIsMultiUiSession(sessionId: sid));
  if (!displayOk) {
    if (!quiet) showToast(translate('Please switch to Display 1 first'));
    return false;
  }
  if (impls == null) {
    bind.sessionToggleOption(sessionId: sid, value: 'privacy-mode');
  } else {
    bind.sessionTogglePrivacyMode(sessionId: sid, implKey: implKey, on: true);
  }
  togglePrivacyModeTime = DateTime.now();
  return true;
}

/// Turns privacy mode on after connecting when the user wants it and the
/// session did not already restore it from the previous connection.
void uuAutoEnablePrivacyMode(FFI ffi, String peerId) {
  if (!uuAutoPrivacyMode) return;
  if (bind.sessionGetToggleOptionSync(
      sessionId: ffi.sessionId, arg: 'privacy-mode')) {
    return;
  }
  uuSetPrivacyMode(ffi, peerId, true, quiet: true);
}

/// Switches between touch mode (true) and mouse mode (false), like the
/// toggle in the gesture help.
void uuSetTouchMode(FFI ffi, bool touch) {
  final m = ffi.ffiModel;
  if (m.touchMode == touch) return;
  m.toggleTouchMode();
  bind.mainSetLocalOption(key: kOptionTouchMode, value: m.touchMode ? 'Y' : 'N');
  if (m.touchMode) ffi.inputModel.setRelativeMouseMode(false);
}

// ---------------------------------------------------------------------------
// Toolbar
// ---------------------------------------------------------------------------

class UuToolbarItem {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  const UuToolbarItem(this.icon, this.label, this.onTap, {this.active = false});
}

/// Labeled toolbar: a rail on the right edge when [vertical], else a bottom bar.
class UuToolbar extends StatelessWidget {
  final List<UuToolbarItem> items;
  final bool vertical;

  const UuToolbar({Key? key, required this.items, required this.vertical})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    final buttons = [for (final it in items) _UuToolbarButton(it, vertical)];
    // Material (not a colored Container) so the buttons' ink splashes show.
    if (vertical) {
      return Material(
        color: _kBarColor,
        child: SizedBox(
        width: 76,
        child: SafeArea(
          left: false,
          child: LayoutBuilder(
            builder: (context, c) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: c.maxHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: buttons,
                ),
              ),
            ),
          ),
        ),
        ),
      );
    }
    return Material(
      color: _kBarColor,
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, c) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: c.maxWidth),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: buttons,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _UuToolbarButton extends StatelessWidget {
  final UuToolbarItem item;
  final bool vertical;

  const _UuToolbarButton(this.item, this.vertical);

  @override
  Widget build(BuildContext context) {
    final color = item.active ? _kActiveColor : Colors.white;
    return InkWell(
      onTap: item.onTap,
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        // 6 buttons x 60 fit a 360dp-wide phone in portrait.
        width: vertical ? 72 : 60,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(item.icon, color: color, size: 24),
              const SizedBox(height: 4),
              Text(
                item.label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color, fontSize: 11, height: 1.2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Operation panel
// ---------------------------------------------------------------------------

class UuOperationActions {
  final FFI ffi;
  final String peerId;
  final VoidCallback onExit;
  final VoidCallback onRotate;
  final VoidCallback onGestureHelp;
  final VoidCallback onMoreActions;
  final VoidCallback? onDisplaySettings;
  final VoidCallback? onChat;

  /// Whether to offer the touch/mouse mode and virtual mouse controls.
  final bool showModeControls;

  /// Called after the touch/mouse mode changed, so the page can rebuild.
  final VoidCallback onModeChanged;

  const UuOperationActions({
    required this.ffi,
    required this.peerId,
    required this.onExit,
    required this.onRotate,
    required this.onGestureHelp,
    required this.onMoreActions,
    required this.onModeChanged,
    this.onDisplaySettings,
    this.onChat,
    this.showModeControls = true,
  });
}

/// Opens the operation panel: from the right in landscape, from the bottom in portrait.
Future<void> showUuOperationPanel(
    BuildContext context, UuOperationActions actions) {
  final size = MediaQuery.of(context).size;
  final landscape =
      MediaQuery.of(context).orientation == Orientation.landscape;
  if (landscape) {
    return showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black26,
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (context, _, __) => Align(
        alignment: Alignment.centerRight,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: SizedBox(
              width: min(400.0, size.width * 0.55),
              child: Material(
                color: _kPanelColor,
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: _UuOperationPanel(actions),
              ),
            ),
          ),
        ),
      ),
      transitionBuilder: (context, animation, _, child) => SlideTransition(
        position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(
            CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
        child: child,
      ),
    );
  }
  return showModalBottomSheet(
    context: context,
    backgroundColor: _kPanelColor,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    builder: (context) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: size.height * 0.8),
        child: _UuOperationPanel(actions),
      ),
    ),
  );
}

class _UuOperationPanel extends StatefulWidget {
  final UuOperationActions actions;

  const _UuOperationPanel(this.actions);

  @override
  State<_UuOperationPanel> createState() => _UuOperationPanelState();
}

class _UuOperationPanelState extends State<_UuOperationPanel> {
  UuOperationActions get a => widget.actions;
  FFI get ffi => a.ffi;

  /// Closes the panel, then runs [action].
  VoidCallback _closeThen(VoidCallback action) => () {
        Navigator.of(context).pop();
        action();
      };

  @override
  Widget build(BuildContext context) {
    final m = ffi.ffiModel;
    final privacyState = PrivacyModeState.find(a.peerId);
    final privacyAvailable = uuPrivacyModeAvailable(ffi);
    final audioAllowed = m.permissions['audio'] != false;
    final muted = bind.sessionGetToggleOptionSync(
        sessionId: ffi.sessionId, arg: 'disable-audio');
    final showMode = a.showModeControls && !m.isPeerAndroid;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _tile(Icons.logout, translate('Exit remote control'),
                  onTap: _closeThen(a.onExit)),
              const SizedBox(width: 10),
              _tile(Icons.screen_rotation, translate('Rotate screen'),
                  onTap: _closeThen(a.onRotate)),
              const SizedBox(width: 10),
              Expanded(
                child: Obx(() => _tileBody(
                      Icons.visibility_off_outlined,
                      translate('Privacy screen'),
                      active: privacyState.isNotEmpty,
                      onTap: privacyAvailable || privacyState.isNotEmpty
                          ? () => uuSetPrivacyMode(
                              ffi, a.peerId, privacyState.isEmpty)
                          : null,
                    )),
              ),
              const SizedBox(width: 10),
              _tile(muted ? Icons.volume_off : Icons.volume_up,
                  translate('Sound'),
                  active: audioAllowed && !muted,
                  onTap: audioAllowed
                      ? () async {
                          await bind.sessionToggleOption(
                              sessionId: ffi.sessionId, value: 'disable-audio');
                          if (mounted) setState(() {});
                        }
                      : null),
            ],
          ),
          const SizedBox(height: 20),
          _sectionTitle(translate('Controls')),
          if (showMode) ...[
            _card([
              Padding(
                padding: const EdgeInsets.all(8),
                child: _modeSwitch(m.touchMode),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(
                  translate(m.touchMode
                      ? 'Tap where you want to click, like a touch screen'
                      : 'Slide to move the pointer and tap to click, like a touchpad'),
                  style: const TextStyle(color: _kSubtleText, fontSize: 12),
                ),
              ),
            ]),
            const SizedBox(height: 10),
          ],
          _card([
            if (showMode)
              _switchRow(
                translate('Show virtual mouse'),
                m.virtualMouseMode.showVirtualMouse,
                (v) async {
                  await m.virtualMouseMode.toggleVirtualMouse();
                  if (!m.virtualMouseMode.showVirtualMouse) {
                    ffi.inputModel.setRelativeMouseMode(false);
                  }
                  if (mounted) setState(() {});
                },
              ),
            _switchRow(
              translate('Turn on privacy screen after connecting'),
              uuAutoPrivacyMode,
              (v) async {
                await setUuAutoPrivacyMode(v);
                if (mounted) setState(() {});
              },
              subtitle: translate(
                  'The remote screen goes black so people nearby cannot see it'),
            ),
          ]),
          const SizedBox(height: 20),
          _sectionTitle(translate('More')),
          _card([
            _navRow(Icons.gesture, translate('Gesture guide'),
                _closeThen(a.onGestureHelp)),
            if (a.onDisplaySettings != null)
              _navRow(Icons.tv, translate('Display Settings'),
                  _closeThen(a.onDisplaySettings!)),
            if (a.onChat != null)
              _navRow(Icons.chat_bubble_outline, translate('Chat'),
                  _closeThen(a.onChat!)),
            _navRow(Icons.more_horiz, translate('More actions'),
                _closeThen(a.onMoreActions)),
          ]),
        ],
      ),
    );
  }

  Widget _tile(IconData icon, String label,
      {VoidCallback? onTap, bool active = false}) {
    return Expanded(
        child: _tileBody(icon, label, onTap: onTap, active: active));
  }

  Widget _tileBody(IconData icon, String label,
      {VoidCallback? onTap, bool active = false}) {
    return Opacity(
      opacity: onTap == null ? 0.4 : 1,
      child: Material(
        color: active ? _kActiveColor : _kTileColor,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: Colors.white, size: 26),
                const SizedBox(height: 6),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 8),
        child: Text(text,
            style: const TextStyle(
                color: _kSubtleText,
                fontSize: 14,
                fontWeight: FontWeight.w600)),
      );

  Widget _card(List<Widget> children) => Container(
        decoration: BoxDecoration(
          color: _kCardColor,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );

  Widget _modeSwitch(bool touchMode) {
    Widget option(String label, bool selected, bool touch) => Expanded(
          child: Material(
            color: selected ? _kActiveColor : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: selected
                  ? null
                  : () {
                      uuSetTouchMode(ffi, touch);
                      a.onModeChanged();
                      setState(() {});
                    },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: selected ? Colors.white : _kSubtleText,
                      fontSize: 15),
                ),
              ),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: _kTileColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: [
        option(translate('Screen touch'), touchMode, true),
        option(translate('Mouse pointer'), !touchMode, false),
      ]),
    );
  }

  Widget _switchRow(String title, bool value, ValueChanged<bool> onChanged,
      {String? subtitle}) {
    return SwitchListTile(
      value: value,
      onChanged: onChanged,
      activeColor: Colors.white,
      activeTrackColor: _kActiveColor,
      title: Text(title,
          style: const TextStyle(color: Colors.white, fontSize: 15)),
      subtitle: subtitle == null
          ? null
          : Text(subtitle,
              style: const TextStyle(color: _kSubtleText, fontSize: 12)),
    );
  }

  Widget _navRow(IconData icon, String title, VoidCallback onTap) {
    return ListTile(
      leading: Icon(icon, color: Colors.white70),
      title: Text(title,
          style: const TextStyle(color: Colors.white, fontSize: 15)),
      trailing: const Icon(Icons.chevron_right, color: _kSubtleText),
      onTap: onTap,
    );
  }
}
