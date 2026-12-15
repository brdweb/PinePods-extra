import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pinepods_mobile/l10n/app_localizations.dart';
import 'package:pinepods_mobile/services/music_assistant/music_assistant_api.dart';
import 'package:pinepods_mobile/ui/settings/music_assistant_settings.dart';

const _saved = {
  'enabled': true,
  'server_url': 'http://192.168.1.20:8095',
  'external_base_url': 'http://192.168.1.10:8040',
  'has_token': true,
  'connected': true,
  'server_version': '2.10.13',
};

Future<List<http.Request>> _open(WidgetTester tester, Map<String, Object?> settings, {http.Response? reply}) async {
  final requests = <http.Request>[];
  final client = MockClient((request) async {
    requests.add(request);
    if (request.method == 'GET') return http.Response(jsonEncode(settings), 200);
    return reply ?? http.Response(jsonEncode(_saved), 200);
  });
  // A page from an earlier call would otherwise keep its state and its client.
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MusicAssistantSettingsPage(
        api: MusicAssistantApi(server: 'https://pods.example/', apiKey: 'key', client: client),
        userId: 7,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return requests;
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  test('localhost, loopback and link-local PinePods addresses are refused', () {
    for (final url in ['http://localhost:8040', 'http://127.0.0.1:8040', 'http://[::1]:8040', 'http://169.254.1.2', 'pods.localhost']) {
      expect(externalBaseIsRejected(url), isTrue, reason: url);
    }
    for (final url in ['', 'http://192.168.1.10:8040', 'https://pods.example']) {
      expect(externalBaseIsRejected(url), isFalse, reason: url);
    }
  });

  testWidgets('shows the saved connection without the token', (tester) async {
    final requests = await _open(tester, _saved);

    expect(requests.single.url.toString(), 'https://pods.example/api/data/music_assistant/settings?user_id=7');
    expect(requests.single.headers['Api-Key'], 'key');
    String field(int index) => tester.widget<TextField>(find.byType(TextField).at(index)).controller!.text;
    expect(field(0), 'http://192.168.1.20:8095');
    expect(field(1), isEmpty);
    expect(field(2), 'http://192.168.1.10:8040');
    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('Server 2.10.13'), findsOneWidget);
    expect(find.text('Remove saved token'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isTrue);
  });

  testWidgets('saves what was typed and keeps the stored token when the field is blank', (tester) async {
    final requests = await _open(tester, {'enabled': false, 'has_token': false});
    expect(find.text('Not connected yet'), findsOneWidget);
    expect(find.text('Remove saved token'), findsNothing);

    await tester.tap(find.byType(SwitchListTile));
    await tester.enterText(find.byType(TextField).at(0), ' http://192.168.1.20:8095 ');
    await tester.enterText(find.byType(TextField).at(2), 'http://192.168.1.10:8040');
    await _tap(tester, 'Save');

    final put = requests.last;
    expect(put.method, 'PUT');
    expect(put.url.path, '/api/data/music_assistant/settings');
    expect(jsonDecode(put.body), {
      'user_id': 7,
      'enabled': true,
      'server_url': 'http://192.168.1.20:8095',
      'external_base_url': 'http://192.168.1.10:8040',
      'token': null,
      'clear_token': false,
    });
    expect(find.text('Music Assistant settings saved.'), findsOneWidget);
    expect(find.text('Connected'), findsOneWidget);
  });

  testWidgets('a localhost PinePods address is explained and not sent', (tester) async {
    final requests = await _open(tester, {'enabled': false});
    await tester.enterText(find.byType(TextField).at(2), 'http://localhost:8040');
    await _tap(tester, 'Save');
    await _tap(tester, 'Test connection');

    expect(requests, hasLength(1));
    expect(find.textContaining('cannot use localhost'), findsOneWidget);
  });

  testWidgets('a failed test shows the reason and a refused save shows the server message', (tester) async {
    var requests = await _open(
      tester,
      {'enabled': false},
      reply: http.Response(jsonEncode({'ok': false, 'detail': 'Invalid or expired token'}), 200),
    );
    await tester.enterText(find.byType(TextField).at(1), 'secret-token');
    await _tap(tester, 'Test connection');
    expect(requests.last.url.path, '/api/data/music_assistant/test');
    expect(jsonDecode(requests.last.body)['token'], 'secret-token');
    expect(find.text('Invalid or expired token'), findsOneWidget);

    requests = await _open(
      tester,
      {'enabled': false},
      reply: http.Response(jsonEncode({'message': 'server_url is required to enable Music Assistant'}), 400),
    );
    await _tap(tester, 'Save');
    expect(find.text('server_url is required to enable Music Assistant'), findsOneWidget);
  });
}
