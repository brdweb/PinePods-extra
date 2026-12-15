import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pinepods_mobile/entities/chapter.dart';
import 'package:pinepods_mobile/l10n/app_localizations.dart';
import 'package:pinepods_mobile/services/nowplaying/nowplaying_service.dart';
import 'package:pinepods_mobile/services/pinepods/pinepods_service.dart';
import 'package:pinepods_mobile/ui/podcast/speaker_episode_sheet.dart';

class _Relay extends Mock implements NowPlayingService {}

NowPlayingDevice _speaker({int episodeId = 9, double position = 0, bool playing = false, int updatedAt = 0}) =>
    NowPlayingDevice.fromJson({
      'device_id': 'ma:7:kitchen',
      'device_type': 'music_assistant',
      'device_name': 'Kitchen',
      'episode_id': episodeId,
      'title': episodeId == 9 ? 'The sound of the forest' : 'Another episode',
      'position_sec': position,
      'playing': playing,
      'speed': 1.0,
      'updated_at': updatedAt,
      'capabilities': ['seek'],
    });

void main() {
  test('a playing speaker moves on from its last update, for at most 30 seconds', () {
    final at = DateTime.fromMillisecondsSinceEpoch(1000 * 1000);
    expect(speakerPosition(_speaker(position: 100, playing: true, updatedAt: 990), at), 110);
    expect(speakerPosition(_speaker(position: 100, playing: false, updatedAt: 990), at), 100);
    expect(speakerPosition(_speaker(position: 100, playing: true, updatedAt: 900), at), 100);
    expect(speakerPosition(_speaker(position: 100, playing: true), at), 100);
  });

  test('chapters come from the Podcasting 2.0 data, without hidden ones', () {
    final chapters = speakerChapters({
      'chapters': [
        {'title': 'Intro', 'startTime': 0},
        {'title': 'Hidden', 'startTime': 30, 'toc': false},
        {'title': 'Interview', 'start_time': '60.5'},
      ],
    });
    expect(chapters.map((c) => (c.title, c.startTime)), [('Intro', 0.0), ('Interview', 60.5)]);
    expect(speakerChapters(null), isEmpty);
  });

  testWidgets('chapters and transcript follow the speaker and seek it when tapped', (tester) async {
    final relay = _Relay();
    final devices = ValueNotifier([_speaker(position: 70)]);
    when(() => relay.devices).thenReturn(devices);
    when(() => relay.sendCommand(any(), any(), any())).thenReturn('test-command');
    final loaded = <int>[];

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SpeakerEpisodeView(
            service: relay,
            deviceId: 'ma:7:kitchen',
            loader: (episodeId) async {
              loaded.add(episodeId);
              return (
                chapters: [
                  Chapter(title: 'Intro', imageUrl: null, startTime: 0),
                  Chapter(title: 'Interview', imageUrl: null, startTime: 60),
                ],
                cues: [
                  for (var i = 0; i < 40; i++) TranscriptCue(start: i * 10.0, end: i * 10.0 + 10, text: 'Line $i'),
                ],
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    bool highlighted(String text) => tester.widget<Text>(find.text(text)).style!.fontWeight == FontWeight.w600;
    expect(find.text('The sound of the forest'), findsOneWidget);
    expect(highlighted('Interview'), isTrue);
    expect(highlighted('Intro'), isFalse);
    await tester.tap(find.text('Intro'));
    verify(() => relay.sendCommand('ma:7:kitchen', 'seek', {'position_sec': 0.0})).called(1);

    await tester.tap(find.text('Transcript'));
    await tester.pumpAndSettle();
    expect(highlighted('Line 7'), isTrue);

    // The speaker moves on: the highlight follows and the line is scrolled into view.
    devices.value = [_speaker(position: 305)];
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(highlighted('Line 30'), isTrue);
    expect(find.text('Line 30').hitTestable(), findsOneWidget);
    expect(find.text('Follow along'), findsNothing);

    // Scrolling by hand stops the follow until it is asked for again.
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(find.text('Follow along'), findsOneWidget);
    await tester.tap(find.text('Follow along'));
    await tester.pumpAndSettle();
    expect(find.text('Follow along'), findsNothing);
    expect(find.text('Line 30').hitTestable(), findsOneWidget);

    await tester.tap(find.text('Line 30'));
    verify(() => relay.sendCommand('ma:7:kitchen', 'seek', {'position_sec': 300.0})).called(1);

    // Another episode starts on the speaker: its content is loaded.
    devices.value = [_speaker(episodeId: 10)];
    await tester.pumpAndSettle();
    expect(loaded, [9, 10]);
    expect(find.text('Another episode'), findsOneWidget);

    devices.value = [];
    await tester.pumpAndSettle();
    expect(find.text('Nothing is playing on this speaker.'), findsWidgets);

    // Let the one-second clock stop with the widget.
    await tester.pumpWidget(const SizedBox());
  });
}
