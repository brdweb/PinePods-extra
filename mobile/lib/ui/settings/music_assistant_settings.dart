import 'package:flutter/material.dart';
import 'package:pinepods_mobile/l10n/L.dart';
import 'package:pinepods_mobile/services/music_assistant/music_assistant_api.dart';
import 'package:pinepods_mobile/services/value4value/value4value_api.dart';

/// Music Assistant connection for this account. The server holds the
/// connection, so saving here also sets it up for the web app, and speakers
/// then appear in Other devices.
class MusicAssistantSettingsPage extends StatefulWidget {
  const MusicAssistantSettingsPage({super.key, this.api, this.userId});

  /// Tests pass these. The app reads the signed-in account instead.
  final MusicAssistantApi? api;
  final int? userId;

  @override
  State<MusicAssistantSettingsPage> createState() => _MusicAssistantSettingsPageState();
}

class _MusicAssistantSettingsPageState extends State<MusicAssistantSettingsPage> {
  final _serverUrl = TextEditingController();
  final _token = TextEditingController();
  final _externalUrl = TextEditingController();
  bool _enabled = false;
  bool _hasToken = false;
  bool _clearToken = false;
  bool _loading = true;
  bool _busy = false;
  MusicAssistantSettingsView? _view;
  String? _notice;
  bool _noticeOk = false;
  MusicAssistantApi? _api;
  int? _userId;

  @override
  void initState() {
    super.initState();
    _api = widget.api;
    _userId = widget.userId;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_api != null && _userId != null) return;
    final session = valueSessionOf(context);
    if (session != null) {
      _api ??= MusicAssistantApi(server: session.server, apiKey: session.apiKey);
      _userId ??= session.userId;
    }
  }

  @override
  void dispose() {
    _serverUrl.dispose();
    _token.dispose();
    _externalUrl.dispose();
    super.dispose();
  }

  void _fail(Object err) {
    if (!mounted) return;
    setState(() {
      _loading = false;
      _busy = false;
      _noticeOk = false;
      _notice = '$err';
    });
  }

  Future<void> _load() async {
    final api = _api;
    final userId = _userId;
    if (api == null || userId == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final view = await api.getSettings(userId);
      if (!mounted) return;
      setState(() {
        _view = view;
        _enabled = view.enabled;
        _hasToken = view.hasToken;
        _serverUrl.text = view.serverUrl;
        _externalUrl.text = view.externalBaseUrl;
        _loading = false;
      });
    } catch (err) {
      _fail(err);
    }
  }

  /// The address is refused before the round trip, with a translated reason.
  bool _rejectsExternalUrl() {
    if (!externalBaseIsRejected(_externalUrl.text)) return false;
    setState(() {
      _noticeOk = false;
      _notice = L.of(context)!.ma_localhost_rejected;
    });
    return true;
  }

  Future<void> _save() async {
    final api = _api;
    final userId = _userId;
    if (api == null || userId == null || _rejectsExternalUrl()) return;
    setState(() => _busy = true);
    try {
      final view = await api.saveSettings(
        userId: userId,
        enabled: _enabled,
        serverUrl: _serverUrl.text,
        externalBaseUrl: _externalUrl.text,
        token: _token.text,
        clearToken: _clearToken,
      );
      if (!mounted) return;
      setState(() {
        _view = view;
        _hasToken = view.hasToken;
        _token.clear();
        _clearToken = false;
        _busy = false;
        _noticeOk = true;
        _notice = L.of(context)!.ma_saved;
      });
    } catch (err) {
      _fail(err);
    }
  }

  Future<void> _test() async {
    final api = _api;
    final userId = _userId;
    if (api == null || userId == null || _rejectsExternalUrl()) return;
    setState(() => _busy = true);
    try {
      final report = await api.testConnection(
        userId: userId,
        serverUrl: _serverUrl.text,
        externalBaseUrl: _externalUrl.text,
        token: _token.text,
      );
      if (!mounted) return;
      final l10n = L.of(context)!;
      final version = report.serverVersion == null ? '' : ' ${l10n.ma_server_version(report.serverVersion!)}';
      final warning = report.warning == null ? '' : ' ${report.warning}';
      setState(() {
        _busy = false;
        _noticeOk = report.ok;
        _notice = report.ok ? '${l10n.ma_test_ok}$version$warning' : report.detail;
      });
    } catch (err) {
      _fail(err);
    }
  }

  Widget _status() {
    final l10n = L.of(context)!;
    final view = _view!;
    final small = Theme.of(context).textTheme.bodySmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(view.connected ? l10n.ma_connected : l10n.ma_not_connected),
        if (view.serverVersion != null) Text(l10n.ma_server_version(view.serverVersion!), style: small),
        if (view.warning != null) Text(view.warning!, style: small),
        if (view.lastError != null)
          Text(view.lastError!, style: small?.copyWith(color: Theme.of(context).colorScheme.error)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.ma_title)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(l10n.ma_description),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.ma_enabled),
                  value: _enabled,
                  onChanged: (value) => setState(() => _enabled = value),
                ),
                TextField(
                  controller: _serverUrl,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: l10n.ma_server_url,
                    hintText: 'http://192.168.1.20:8095', // i18n-ignore
                  ),
                ),
                TextField(
                  controller: _token,
                  obscureText: true,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: l10n.ma_token,
                    helperText: l10n.ma_token_help,
                    helperMaxLines: 3,
                    hintText: _hasToken ? l10n.ma_token_saved : null,
                  ),
                ),
                if (_hasToken)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(l10n.ma_clear_token),
                    value: _clearToken,
                    onChanged: (value) => setState(() => _clearToken = value ?? false),
                  ),
                TextField(
                  controller: _externalUrl,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: l10n.ma_external_url,
                    helperText: l10n.ma_external_url_help,
                    helperMaxLines: 4,
                    hintText: 'http://192.168.1.10:8040', // i18n-ignore
                  ),
                ),
                const SizedBox(height: 16),
                if (_view != null) _status(),
                if (_notice != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _notice!,
                      style: TextStyle(color: _noticeOk ? Colors.green : Theme.of(context).colorScheme.error),
                    ),
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    OutlinedButton(onPressed: _busy ? null : _test, child: Text(l10n.ma_test)),
                    const SizedBox(width: 8),
                    FilledButton(onPressed: _busy ? null : _save, child: Text(l10n.ma_save)),
                  ],
                ),
              ],
            ),
    );
  }
}
