import 'dart:convert';

import 'package:http/http.dart' as http;

/// A Music Assistant player or group, as `GET /api/data/music_assistant/players` lists it.
class MusicAssistantPlayer {
  const MusicAssistantPlayer({
    required this.playerId,
    required this.deviceId,
    required this.name,
    this.kind = 'player',
    this.groupMembers = const [],
    this.syncedTo,
    this.canGroupWith = const [],
  });

  final String playerId;

  /// The same speaker in the now-playing relay: `ma:{user_id}:{player_id}`.
  final String deviceId;
  final String name;

  /// `player` or `group`. A sync leader stays `player` and lists [groupMembers].
  final String kind;
  final List<String> groupMembers;

  /// The leader this speaker plays along with, if any.
  final String? syncedTo;
  final List<String> canGroupWith;

  bool get isGroup => kind.toLowerCase() == 'group' || groupMembers.isNotEmpty;

  factory MusicAssistantPlayer.fromJson(Map<String, dynamic> json) {
    List<String> ids(Object? value) => value is List ? value.whereType<String>().toList() : const [];
    final syncedTo = (json['synced_to'] as String?)?.trim();
    return MusicAssistantPlayer(
      playerId: json['player_id'] as String? ?? '',
      deviceId: json['device_id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      kind: json['kind'] as String? ?? 'player',
      groupMembers: ids(json['group_members']),
      syncedTo: (syncedTo == null || syncedTo.isEmpty) ? null : syncedTo,
      canGroupWith: ids(json['can_group_with']),
    );
  }
}

/// One grouping command for the speaker a group is edited from.
typedef GroupCommand = ({String action, Map<String, dynamic> args});

/// Turn the speakers ticked for [player] into one command, or null when
/// nothing changes. A plain speaker becomes the leader of a new group. A
/// group gets members added and removed, and is dissolved when none are left.
GroupCommand? planGroup(MusicAssistantPlayer player, Set<String> wanted) {
  final members = player.groupMembers.where((id) => id != player.playerId).toSet();
  final desired = wanted.where((id) => id != player.playerId).toSet();
  if (!player.isGroup) {
    if (desired.isEmpty) return null;
    return (
      action: 'group_many',
      args: {
        'player_ids': [player.playerId, ...desired],
        'target_player': player.playerId,
      },
    );
  }
  if (desired.isEmpty) return (action: 'ungroup', args: const {});
  final add = desired.difference(members).toList();
  final remove = members.difference(desired).toList();
  if (add.isEmpty && remove.isEmpty) return null;
  return (action: 'set_members', args: {'player_ids_to_add': add, 'player_ids_to_remove': remove});
}

/// HTTP client for the speaker list and for commands whose failure the
/// listener has to see. The relay only says a command was delivered; this
/// route answers with Music Assistant's reason when it refuses one.
class MusicAssistantPlayersApi {
  MusicAssistantPlayersApi({required String server, required this.apiKey, http.Client? client})
      : server = server.trim().replaceAll(RegExp(r'/$'), ''),
        _client = client ?? _shared;

  static final http.Client _shared = http.Client();

  final String server;
  final String apiKey;
  final http.Client _client;

  Future<List<MusicAssistantPlayer>> players(int userId) async {
    final response = await _client.get(
      Uri.parse('$server/api/data/music_assistant/players?user_id=$userId'),
      headers: {'Api-Key': apiKey},
    );
    final list = _object(response)['players'];
    if (list is! List) return const [];
    return [
      for (final item in list)
        if (item is Map) MusicAssistantPlayer.fromJson(item.cast<String, dynamic>()),
    ];
  }

  /// Throws the server's message when Music Assistant refuses the command.
  Future<void> command({
    required int userId,
    required String playerId,
    required String action,
    Map<String, dynamic> args = const {},
  }) async {
    final response = await _client.post(
      Uri.parse('$server/api/data/music_assistant/command'),
      headers: {'Api-Key': apiKey, 'Content-Type': 'application/json'},
      body: jsonEncode({'user_id': userId, 'player_id': playerId, 'action': action, 'args': args}),
    );
    _object(response);
  }

  Map<String, dynamic> _object(http.Response response) {
    Map<String, dynamic> body = {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) body = decoded;
    } catch (_) {}
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = body['message'] as String?;
      throw Exception((message == null || message.isEmpty) ? 'Request failed (${response.statusCode})' : message);
    }
    return body;
  }
}
