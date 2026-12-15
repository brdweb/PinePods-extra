import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pinepods_mobile/l10n/app_localizations.dart';
import 'package:pinepods_mobile/services/music_assistant/music_assistant_players_api.dart';
import 'package:pinepods_mobile/ui/podcast/speaker_group_dialog.dart';

Map<String, Object?> _player(String id, String name, {List<String> members = const [], String? syncedTo}) => {
      'player_id': id,
      'device_id': 'ma:7:$id',
      'name': name,
      'kind': 'player',
      'group_members': members,
      'synced_to': syncedTo,
      'can_group_with': ['kitchen', 'den', 'porch']..remove(id),
    };

/// Opens the dialog for [speaker] and returns the commands it sends.
Future<List<Map<String, dynamic>>> _open(
  WidgetTester tester,
  String speaker,
  List<Map<String, Object?>> players, {
  http.Response? reply,
}) async {
  final commands = <Map<String, dynamic>>[];
  final client = MockClient((request) async {
    if (request.method == 'GET') {
      expect(request.url.toString(), 'https://pods.example/api/data/music_assistant/players?user_id=7');
      return http.Response(jsonEncode({'enabled': true, 'connected': true, 'players': players}), 200);
    }
    expect(request.url.path, '/api/data/music_assistant/command');
    commands.add(jsonDecode(request.body) as Map<String, dynamic>);
    return reply ?? http.Response('{"ok":true}', 200);
  });
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: SpeakerGroupDialog(
        api: MusicAssistantPlayersApi(server: 'https://pods.example', apiKey: 'key', client: client),
        userId: 7,
        deviceId: 'ma:7:$speaker',
      ),
    ),
  );
  await tester.pumpAndSettle();
  return commands;
}

void main() {
  const kitchen = MusicAssistantPlayer(playerId: 'kitchen', deviceId: 'ma:7:kitchen', name: 'Kitchen');
  const group = MusicAssistantPlayer(
    playerId: 'kitchen',
    deviceId: 'ma:7:kitchen',
    name: 'Kitchen',
    groupMembers: ['kitchen', 'den'],
  );

  test('a plain speaker leads a new group, and a group is edited or dissolved', () {
    expect(planGroup(kitchen, {}), isNull);
    final made = planGroup(kitchen, {'den'})!;
    expect(made.action, 'group_many');
    expect(made.args, {
      'player_ids': ['kitchen', 'den'],
      'target_player': 'kitchen',
    });
    expect(planGroup(group, {'den'}), isNull);
    final edited = planGroup(group, {'porch'})!;
    expect(edited.action, 'set_members');
    expect(edited.args, {
      'player_ids_to_add': ['porch'],
      'player_ids_to_remove': ['den'],
    });
    expect(planGroup(group, {})?.action, 'ungroup');
  });

  testWidgets('ticking speakers groups them with this one', (tester) async {
    final commands = await _open(tester, 'kitchen', [
      _player('kitchen', 'Kitchen'),
      _player('den', 'Den'),
      _player('porch', 'Porch'),
    ]);
    expect(find.text('Play together with Kitchen'), findsOneWidget);
    expect(find.text('Ungroup'), findsNothing);

    await tester.tap(find.text('Den'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(commands.single, {
      'user_id': 7,
      'player_id': 'kitchen',
      'action': 'group_many',
      'args': {
        'player_ids': ['kitchen', 'den'],
        'target_player': 'kitchen',
      },
    });
  });

  testWidgets('a group shows its members ticked, and a refusal keeps the dialog open with the reason', (tester) async {
    final commands = await _open(
      tester,
      'kitchen',
      [
        _player('kitchen', 'Kitchen', members: ['kitchen', 'den']),
        _player('den', 'Den', syncedTo: 'kitchen'),
        _player('porch', 'Porch'),
      ],
      reply: http.Response(jsonEncode({'message': 'Player porch cannot be grouped with kitchen'}), 400),
    );
    bool ticked(String name) => tester.widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, name)).value!;
    expect(ticked('Den'), isTrue);
    expect(ticked('Porch'), isFalse);

    await tester.tap(find.text('Porch'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(commands.single['action'], 'set_members');
    expect(commands.single['args'], {
      'player_ids_to_add': ['porch'],
      'player_ids_to_remove': <String>[],
    });
    expect(find.text('Player porch cannot be grouped with kitchen'), findsOneWidget);

    await tester.tap(find.text('Ungroup'));
    await tester.pumpAndSettle();
    expect(commands.last['action'], 'ungroup');
  });

  testWidgets('a speaker that follows another one points to its leader', (tester) async {
    final commands = await _open(tester, 'den', [
      _player('kitchen', 'Kitchen', members: ['kitchen', 'den']),
      _player('den', 'Den', syncedTo: 'kitchen'),
    ]);
    expect(find.textContaining('in the Kitchen group'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
    expect(find.text('Ungroup'), findsNothing);
    expect(commands, isEmpty);
  });
}
