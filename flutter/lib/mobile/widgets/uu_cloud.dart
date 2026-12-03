import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/mobile/widgets/custom_shortcuts.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Where the uu-cloud service is and how to trust it, parsed from the line that
/// server/uu-cloud/install.sh prints:
///   uucloud://<host>:<port>/?token=<hex>&fp=<sha256 of the certificate, hex>
class UuCloudConfig {
  final String host;
  final int port;
  final String token;
  final String fingerprint;
  final String raw;

  const UuCloudConfig._(
      this.host, this.port, this.token, this.fingerprint, this.raw);

  static UuCloudConfig? parse(String text) {
    final s = text.trim();
    if (s.isEmpty) return null;
    final uri = Uri.tryParse(s);
    if (uri == null || uri.scheme != 'uucloud' || uri.host.isEmpty) {
      return null;
    }
    if (!uri.hasPort || uri.port <= 0 || uri.port > 65535) return null;
    final token = uri.queryParameters['token'] ?? '';
    final fp =
        (uri.queryParameters['fp'] ?? '').replaceAll(':', '').toLowerCase();
    if (token.length < 32 || !RegExp(r'^[0-9a-f]{64}$').hasMatch(fp)) {
      return null;
    }
    return UuCloudConfig._(uri.host, uri.port, token, fp, s);
  }

  Uri endpoint(String path) =>
      Uri(scheme: 'https', host: host, port: port, path: path);

  /// An HTTP client that trusts only the pinned certificate of this server.
  http.Client makeClient() {
    final hc = HttpClient(context: SecurityContext(withTrustedRoots: false))
      ..connectionTimeout = const Duration(seconds: 10)
      ..badCertificateCallback = (X509Certificate cert, String h, int p) =>
          h == host &&
          p == port &&
          sha256.convert(cert.der).toString() == fingerprint;
    return IOClient(hc);
  }

  Map<String, String> get headers => {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      };
}

class _ServerData {
  final int rev;
  final List<CustomShortcut>? items;
  _ServerData(this.rev, this.items);

  static _ServerData fromJson(dynamic json) {
    if (json is! Map || json['rev'] is! int) {
      throw const FormatException('bad response');
    }
    final items = json['items'];
    return _ServerData(
        json['rev'] as int,
        items is List
            ? items
                .map(CustomShortcut.fromJson)
                .whereType<CustomShortcut>()
                .toList()
            : null);
  }
}

class UuCloudException implements Exception {
  final String message;
  UuCloudException(this.message);
  @override
  String toString() => message;
}

/// Keeps [CustomShortcutStore] in step with the uu-cloud server.
///
/// The server stores the list with a revision number. A device remembers the
/// revision it last synced and whether it has local changes since:
/// - server moved on, no local changes  -> take the server's list;
/// - local changes, server unchanged    -> upload;
/// - both changed                       -> merge both lists and upload.
class UuCloudSync {
  UuCloudSync._();
  static final UuCloudSync instance = UuCloudSync._();

  static const String _kConfigKey = 'uu-cloud-config';
  static const String _kStateKey = 'uu-cloud-sync-state';

  /// Last result, shown in the settings dialog. Empty when sync is off.
  final ValueNotifier<String> status = ValueNotifier('');

  Future<void>? _running;
  Timer? _pushTimer;
  // Bumped on every local edit, so an edit made during an upload stays dirty.
  int _changeSeq = 0;

  UuCloudConfig? get config =>
      UuCloudConfig.parse(bind.mainGetLocalOption(key: _kConfigKey));

  bool get enabled => config != null;

  ({int rev, bool dirty}) _loadState() {
    try {
      final m = jsonDecode(bind.mainGetLocalOption(key: _kStateKey));
      if (m is Map && m['rev'] is int && m['dirty'] is bool) {
        return (rev: m['rev'] as int, dirty: m['dirty'] as bool);
      }
    } catch (_) {}
    return (rev: 0, dirty: false);
  }

  Future<void> _saveState(int rev, bool dirty) => bind.mainSetLocalOption(
      key: _kStateKey, value: jsonEncode({'rev': rev, 'dirty': dirty}));

  /// Called by [CustomShortcutStore] after the user changed the list.
  void onLocalChange() {
    _changeSeq++;
    final s = _loadState();
    _saveState(s.rev, true);
    if (!enabled) return;
    _pushTimer?.cancel();
    _pushTimer = Timer(const Duration(seconds: 1), () => sync());
  }

  /// Checks [config] by calling the server, then saves it and syncs.
  Future<void> setConfig(UuCloudConfig c) async {
    final client = c.makeClient();
    try {
      await _ping(client, c);
    } finally {
      client.close();
    }
    await bind.mainSetLocalOption(key: _kConfigKey, value: c.raw);
    // A list this device already customized is merged with the cloud's rather
    // than replaced by it.
    await _saveState(0, CustomShortcutStore.hasSavedList);
    await sync();
  }

  Future<void> disable() async {
    _pushTimer?.cancel();
    await bind.mainSetLocalOption(key: _kConfigKey, value: '');
    await bind.mainSetLocalOption(key: _kStateKey, value: '');
    status.value = '';
  }

  /// Runs one sync; concurrent calls share it.
  Future<void> sync() {
    final running = _running;
    if (running != null) return running;
    final f = _sync().whenComplete(() => _running = null);
    _running = f;
    return f;
  }

  Future<void> _sync() async {
    final c = config;
    if (c == null) return;
    final client = c.makeClient();
    try {
      for (var attempt = 0; attempt < 3; attempt++) {
        final server = await _get(client, c);
        final state = _loadState();
        final serverItems = server.items;
        final serverMoved = serverItems != null && server.rev != state.rev;
        if (serverMoved && !state.dirty) {
          await CustomShortcutStore.replaceFromCloud(serverItems!);
          await _saveState(server.rev, false);
          _setOk();
          return;
        }
        if (serverItems != null && !serverMoved && !state.dirty) {
          _setOk();
          return;
        }
        // Upload: the server is empty, or this device has changes.
        var items = CustomShortcutStore.shortcuts.value;
        if (serverMoved) {
          items = _merge(serverItems!, items);
          await CustomShortcutStore.replaceFromCloud(items);
        }
        final seq = _changeSeq;
        final saved = await _put(client, c, server.rev, items);
        if (saved == null) continue; // someone else uploaded first: retry
        final stillDirty = seq != _changeSeq;
        await _saveState(saved.rev, stillDirty);
        _setOk();
        if (stillDirty) {
          _pushTimer?.cancel();
          _pushTimer = Timer(const Duration(seconds: 1), () => sync());
        }
        return;
      }
      status.value = translate('Sync failed: too many conflicts, try again');
    } catch (e) {
      status.value = '${translate('Sync failed')}: ${_describe(e)}';
    } finally {
      client.close();
    }
  }

  void _setOk() {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    status.value =
        '${translate('Synced')} ${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
  }

  static List<CustomShortcut> _merge(
      List<CustomShortcut> server, List<CustomShortcut> local) {
    final seen = server.map((e) => jsonEncode(e.toJson())).toSet();
    return [
      ...server,
      for (final s in local)
        if (seen.add(jsonEncode(s.toJson()))) s,
    ];
  }

  Future<void> _ping(http.Client client, UuCloudConfig c) async {
    final r = await client
        .get(c.endpoint('/v1/ping'), headers: c.headers)
        .timeout(const Duration(seconds: 15));
    _check(r);
  }

  Future<_ServerData> _get(http.Client client, UuCloudConfig c) async {
    final r = await client
        .get(c.endpoint('/v1/shortcuts'), headers: c.headers)
        .timeout(const Duration(seconds: 15));
    _check(r);
    return _ServerData.fromJson(jsonDecode(utf8.decode(r.bodyBytes)));
  }

  /// Returns null when the server answers 409 (base revision is stale).
  Future<_ServerData?> _put(http.Client client, UuCloudConfig c, int baseRev,
      List<CustomShortcut> items) async {
    final r = await client
        .put(c.endpoint('/v1/shortcuts'),
            headers: c.headers,
            body: jsonEncode({
              'base_rev': baseRev,
              'items': items.map((e) => e.toJson()).toList(),
            }))
        .timeout(const Duration(seconds: 15));
    if (r.statusCode == 409) return null;
    _check(r);
    return _ServerData.fromJson(jsonDecode(utf8.decode(r.bodyBytes)));
  }

  void _check(http.Response r) {
    if (r.statusCode == 401) {
      throw UuCloudException(translate('wrong token'));
    }
    if (r.statusCode != 200) {
      throw UuCloudException('HTTP ${r.statusCode}');
    }
  }

  static String _describe(Object e) {
    if (e is UuCloudException) return e.message;
    if (e is HandshakeException || e is TlsException) {
      return translate('certificate does not match');
    }
    if (e is TimeoutException || e is SocketException) {
      return translate('cannot reach the server');
    }
    return e.toString();
  }
}

/// Settings dialog: paste the connection string, test it, turn sync off.
Future<void> showUuCloudDialog(BuildContext context) {
  return showDialog(
    context: context,
    builder: (context) => const _UuCloudDialog(),
  );
}

class _UuCloudDialog extends StatefulWidget {
  const _UuCloudDialog();

  @override
  State<_UuCloudDialog> createState() => _UuCloudDialogState();
}

class _UuCloudDialogState extends State<_UuCloudDialog> {
  final _controller = TextEditingController();
  String _error = '';
  bool _busy = false;

  UuCloudSync get _sync => UuCloudSync.instance;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final c = UuCloudConfig.parse(_controller.text);
    if (c == null) {
      setState(() => _error = translate('Invalid connection string'));
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await _sync.setConfig(c);
      _controller.clear();
    } catch (e) {
      _error = '${translate('Connection failed')}: ${UuCloudSync._describe(e)}';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _syncNow() async {
    setState(() => _busy = true);
    await _sync.sync();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _disable() async {
    await _sync.disable();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final current = _sync.config;
    return AlertDialog(
      title: Text(translate('Cloud sync')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (current != null) ...[
              Text('${translate('Server')}: ${current.host}:${current.port}'),
              const SizedBox(height: 4),
              ValueListenableBuilder<String>(
                valueListenable: _sync.status,
                builder: (context, s, _) => Text(s,
                    style: TextStyle(color: Theme.of(context).hintColor)),
              ),
              const SizedBox(height: 16),
            ],
            Text(translate(
                'Paste the connection string printed by the server install script')),
            const SizedBox(height: 8),
            TextField(
              controller: _controller,
              minLines: 2,
              maxLines: 4,
              enabled: !_busy,
              decoration: const InputDecoration(
                hintText: 'uucloud://…',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(_error, style: const TextStyle(color: Colors.red)),
            ],
            if (_busy) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],
          ],
        ),
      ),
      actions: [
        if (current != null)
          TextButton(
            onPressed: _busy ? null : _disable,
            child: Text(translate('Turn off'),
                style: const TextStyle(color: Colors.red)),
          ),
        if (current != null)
          TextButton(
            onPressed: _busy ? null : _syncNow,
            child: Text(translate('Sync now')),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(translate('Close')),
        ),
        TextButton(
          onPressed: _busy ? null : _save,
          child: Text(translate('Save')),
        ),
      ],
    );
  }
}
