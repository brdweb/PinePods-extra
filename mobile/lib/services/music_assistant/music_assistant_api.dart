import 'dart:convert';

import 'package:http/http.dart' as http;

class MusicAssistantApiException implements Exception {
  MusicAssistantApiException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The saved configuration and the live session. The token is never returned.
class MusicAssistantSettingsView {
  MusicAssistantSettingsView({
    required this.enabled,
    required this.serverUrl,
    required this.externalBaseUrl,
    required this.hasToken,
    required this.connected,
    this.serverVersion,
    this.warning,
    this.lastError,
  });

  final bool enabled;
  final String serverUrl;
  final String externalBaseUrl;
  final bool hasToken;
  final bool connected;
  final String? serverVersion;
  final String? warning;
  final String? lastError;

  factory MusicAssistantSettingsView.fromJson(Map<String, dynamic> json) => MusicAssistantSettingsView(
        enabled: json['enabled'] == true,
        serverUrl: (json['server_url'] as String?) ?? '',
        externalBaseUrl: (json['external_base_url'] as String?) ?? '',
        hasToken: json['has_token'] == true,
        connected: json['connected'] == true,
        serverVersion: _text(json['server_version']),
        warning: _text(json['warning']),
        lastError: _text(json['last_error']),
      );
}

/// The result of probing a Music Assistant server without saving.
class MusicAssistantTestReport {
  MusicAssistantTestReport({required this.ok, required this.detail, this.serverVersion, this.warning});

  final bool ok;
  final String detail;
  final String? serverVersion;
  final String? warning;

  factory MusicAssistantTestReport.fromJson(Map<String, dynamic> json) => MusicAssistantTestReport(
        ok: json['ok'] == true,
        detail: (json['detail'] as String?) ?? '',
        serverVersion: _text(json['server_version']),
        warning: _text(json['warning']),
      );
}

String? _text(Object? value) => value is String && value.isNotEmpty ? value : null;

String? _nonEmpty(String value) => value.trim().isEmpty ? null : value.trim();

/// True when Music Assistant could never fetch episodes from [raw]: localhost,
/// loopback, unspecified and link-local hosts. It mirrors the server's check so
/// the form can explain the problem; the server stays authoritative.
bool externalBaseIsRejected(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return false;
  final uri = Uri.tryParse(trimmed.contains('://') ? trimmed : 'http://$trimmed');
  final host = (uri?.host ?? '').toLowerCase().split('%').first;
  if (host.isEmpty) return false;
  return host == 'localhost' ||
      host == 'localhost.localdomain' ||
      host.endsWith('.localhost') ||
      host == 'metadata.google.internal' ||
      host.endsWith('.metadata.google.internal') ||
      host == '127.0.0.1' ||
      host == '::1' ||
      host == '0.0.0.0' ||
      host == '::' ||
      host.startsWith('169.254.') ||
      host.startsWith('fe80:');
}

/// HTTP client for `/api/data/music_assistant/settings` and `/test`.
class MusicAssistantApi {
  MusicAssistantApi({required String server, required this.apiKey, http.Client? client})
      : server = server.trim().replaceAll(RegExp(r'/$'), ''),
        _client = client ?? _shared;

  static final http.Client _shared = http.Client();

  final String server;
  final String apiKey;
  final http.Client _client;

  Map<String, String> get _headers => {'Api-Key': apiKey, 'Content-Type': 'application/json'};

  Future<MusicAssistantSettingsView> getSettings(int userId) async {
    final url = Uri.parse('$server/api/data/music_assistant/settings?user_id=$userId');
    final response = await _client.get(url, headers: {'Api-Key': apiKey});
    return MusicAssistantSettingsView.fromJson(_object(response));
  }

  /// An empty [token] keeps the stored one; [clearToken] deletes it.
  Future<MusicAssistantSettingsView> saveSettings({
    required int userId,
    required bool enabled,
    required String serverUrl,
    required String externalBaseUrl,
    required String token,
    required bool clearToken,
  }) async {
    final response = await _client.put(
      Uri.parse('$server/api/data/music_assistant/settings'),
      headers: _headers,
      body: jsonEncode({
        'user_id': userId,
        'enabled': enabled,
        'server_url': _nonEmpty(serverUrl),
        'external_base_url': _nonEmpty(externalBaseUrl),
        'token': _nonEmpty(token),
        'clear_token': clearToken,
      }),
    );
    return MusicAssistantSettingsView.fromJson(_object(response));
  }

  /// Empty fields fall back to the stored values for this call only.
  Future<MusicAssistantTestReport> testConnection({
    required int userId,
    required String serverUrl,
    required String externalBaseUrl,
    required String token,
  }) async {
    final response = await _client.post(
      Uri.parse('$server/api/data/music_assistant/test'),
      headers: _headers,
      body: jsonEncode({
        'user_id': userId,
        'server_url': _nonEmpty(serverUrl),
        'external_base_url': _nonEmpty(externalBaseUrl),
        'token': _nonEmpty(token),
      }),
    );
    return MusicAssistantTestReport.fromJson(_object(response));
  }

  Map<String, dynamic> _object(http.Response response) {
    Map<String, dynamic> body = {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) body = decoded;
    } catch (_) {}
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = body['message'] as String?;
      throw MusicAssistantApiException(
        (message == null || message.isEmpty) ? 'Request failed (${response.statusCode})' : message,
      );
    }
    return body;
  }
}
