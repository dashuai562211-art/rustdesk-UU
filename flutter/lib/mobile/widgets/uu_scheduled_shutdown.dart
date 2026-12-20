import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/mobile/widgets/custom_shortcuts.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';

// rustdesk-UU: shuts a Windows peer down after a number of hours. RustDesk
// has no shutdown message, so the command is typed into the peer's Run box.

const double _kHourStep = 0.5;
const double _kMaxHours = 24;
const List<double> _kPresetHours = [1, 2, 3, 4, 6, 8];

/// Returned by the dialog to cancel the shutdown already scheduled.
const double _kCancelShutdown = 0;

bool uuScheduledShutdownAvailable(FFI ffi) {
  final m = ffi.ffiModel;
  return m.isPeerWindows && m.keyboard && !m.viewOnly;
}

/// The Run box command that shuts Windows down in [hours], replacing any
/// shutdown already scheduled; [_kCancelShutdown] cancels it instead.
String uuShutdownCommand(double hours) => hours == _kCancelShutdown
    ? 'shutdown -a'
    : 'cmd /c shutdown -a & shutdown -s -t ${(hours * 3600).round()}';

String _hoursLabel(double hours) => translate('{} h').replaceFirst(
    '{}',
    hours == hours.roundToDouble()
        ? hours.toInt().toString()
        : hours.toString());

/// Asks how many hours from now the peer should shut down, then types the
/// command on it. [onSend] runs once the user confirmed, before the typing.
Future<void> showUuScheduledShutdownDialog(
    BuildContext context, InputModel inputModel,
    {VoidCallback? onSend}) async {
  final hours = await showDialog<double>(
    context: context,
    builder: (context) => const _ScheduledShutdownDialog(),
  );
  if (hours == null) return;
  onSend?.call();
  await _runInRunBox(inputModel, uuShutdownCommand(hours));
  showToast(hours == _kCancelShutdown
      ? translate('Cancel shutdown sent')
      : translate('Shutdown in {} sent')
          .replaceFirst('{}', _hoursLabel(hours)));
}

Future<void> _runInRunBox(InputModel inputModel, String command) async {
  sendCustomShortcut(
      inputModel, const CustomShortcut(name: '', win: true, key: 'VK_R'));
  // The Run box opens with its last command selected, so typing replaces it.
  await Future.delayed(const Duration(milliseconds: 1500));
  await bind.sessionInputString(
      sessionId: inputModel.sessionId, value: command);
  await Future.delayed(const Duration(milliseconds: 500));
  sendCustomShortcut(
      inputModel, const CustomShortcut(name: '', key: 'VK_RETURN'));
}

class _ScheduledShutdownDialog extends StatefulWidget {
  const _ScheduledShutdownDialog();

  @override
  State<_ScheduledShutdownDialog> createState() =>
      _ScheduledShutdownDialogState();
}

class _ScheduledShutdownDialogState extends State<_ScheduledShutdownDialog> {
  double _hours = 2;

  void _set(double hours) =>
      setState(() => _hours = hours.clamp(_kHourStep, _kMaxHours).toDouble());

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(translate('Scheduled shutdown')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: const Icon(Icons.remove_circle_outline),
                onPressed:
                    _hours > _kHourStep ? () => _set(_hours - _kHourStep) : null,
              ),
              SizedBox(
                width: 96,
                child: Text(
                  _hoursLabel(_hours),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.add_circle_outline),
                onPressed:
                    _hours < _kMaxHours ? () => _set(_hours + _kHourStep) : null,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              for (final hours in _kPresetHours)
                ChoiceChip(
                  label: Text(_hoursLabel(hours)),
                  selected: _hours == hours,
                  onSelected: (_) => _set(hours),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            translate(
                'The command is typed into the Run box (Win+R), so the computer must be unlocked. A new time replaces the old one.'),
            style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
          ),
          const SizedBox(height: 4),
          TextButton.icon(
            icon: const Icon(Icons.alarm_off),
            label: Text(translate('Cancel scheduled shutdown')),
            onPressed: () => Navigator.of(context).pop(_kCancelShutdown),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(translate('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_hours),
          child: Text(translate('OK')),
        ),
      ],
    );
  }
}
