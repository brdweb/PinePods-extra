import 'package:flutter/material.dart';
import 'package:pinepods_mobile/l10n/L.dart';
import 'package:pinepods_mobile/l10n/app_localizations.dart';
import 'package:pinepods_mobile/services/music_assistant/music_assistant_players_api.dart';
import 'package:pinepods_mobile/services/value4value/value4value_api.dart';

/// Choose which Music Assistant speakers play together with one speaker.
/// [deviceId] is that speaker's relay id (`ma:{user_id}:{player_id}`).
Future<void> showSpeakerGroupDialog(BuildContext context, String deviceId) async {
  final session = valueSessionOf(context);
  if (session == null) return;
  await showDialog<void>(
    context: context,
    builder: (context) => SpeakerGroupDialog(
      api: MusicAssistantPlayersApi(server: session.server, apiKey: session.apiKey),
      userId: session.userId,
      deviceId: deviceId,
    ),
  );
}

class SpeakerGroupDialog extends StatefulWidget {
  const SpeakerGroupDialog({super.key, required this.api, required this.userId, required this.deviceId});

  final MusicAssistantPlayersApi api;
  final int userId;
  final String deviceId;

  @override
  State<SpeakerGroupDialog> createState() => _SpeakerGroupDialogState();
}

class _SpeakerGroupDialogState extends State<SpeakerGroupDialog> {
  List<MusicAssistantPlayer> _players = const [];
  MusicAssistantPlayer? _player;
  final _wanted = <String>{};
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final players = await widget.api.players(widget.userId);
      if (!mounted) return;
      final player = players.where((p) => p.deviceId == widget.deviceId).firstOrNull;
      setState(() {
        _players = players;
        _player = player;
        _wanted.addAll(player?.groupMembers.where((id) => id != player.playerId) ?? const []);
        _loading = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _message(err);
      });
    }
  }

  String _message(Object err) => '$err'.replaceFirst('Exception: ', '');

  String _name(String playerId) {
    final name = _players.where((p) => p.playerId == playerId).firstOrNull?.name ?? '';
    return name.isEmpty ? playerId : name;
  }

  Future<void> _send(GroupCommand? plan) async {
    final player = _player;
    if (player == null || plan == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.command(
        userId: widget.userId,
        playerId: player.playerId,
        action: plan.action,
        args: plan.args,
      );
      if (mounted) Navigator.of(context).pop();
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _message(err);
      });
    }
  }

  Widget _body(AppLocalizations l10n) {
    final player = _player;
    if (_loading) return const Center(heightFactor: 2, child: CircularProgressIndicator());
    if (player == null) return Text(_error ?? l10n.speakerGroupNone);
    final leader = player.syncedTo;
    if (leader != null && leader != player.playerId) return Text(l10n.speakerInGroup(_name(leader)));
    // Current members stay listed even if Music Assistant no longer offers them.
    final candidates = {...player.groupMembers, ...player.canGroupWith}..remove(player.playerId);
    if (candidates.isEmpty) return Text(l10n.speakerGroupNone);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final id in candidates)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(_name(id)),
                  value: _wanted.contains(id),
                  onChanged: _busy
                      ? null
                      : (on) => setState(() => on == true ? _wanted.add(id) : _wanted.remove(id)),
                ),
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L.of(context)!;
    final player = _player;
    final editable = player != null && (player.syncedTo == null || player.syncedTo == player.playerId);
    return AlertDialog(
      title: Text(player == null ? l10n.speakerGroup : l10n.speakerGroupTitle(_name(player.playerId))),
      content: SizedBox(width: double.maxFinite, child: _body(l10n)),
      actions: [
        if (editable && player.isGroup)
          TextButton(
            onPressed: _busy ? null : () => _send((action: 'ungroup', args: const {})),
            child: Text(l10n.speakerUngroup),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel_button_label),
        ),
        if (editable)
          FilledButton(
            onPressed: _busy ? null : () => _send(planGroup(player, _wanted)),
            child: Text(l10n.save),
          ),
      ],
    );
  }
}
