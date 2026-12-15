import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pinepods_mobile/entities/chapter.dart';
import 'package:pinepods_mobile/entities/transcript.dart';
import 'package:pinepods_mobile/l10n/app_localizations.dart';
import 'package:pinepods_mobile/services/nowplaying/nowplaying_service.dart';
import 'package:pinepods_mobile/services/pinepods/pinepods_service.dart';
import 'package:pinepods_mobile/services/podcast/feed_transcript.dart';
import 'package:pinepods_mobile/services/podcast/podcast_service.dart';
import 'package:pinepods_mobile/ui/podcast/speaker_episode_sheet.dart';

class _Relay extends Mock implements NowPlayingService {}

class _Podcasts extends Mock implements PodcastService {}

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

  test('feed transcript links get their format from the address or type', () {
    final urls = feedTranscriptUrls({
      'transcripts': [
        {'url': 'https://example.com/e1.html', 'type': 'text/html'},
        {'url': 'https://example.com/e1.srt', 'type': 'application/x-subrip', 'language': 'de'},
        {'url': 'https://example.com/e1', 'mime_type': 'application/json'},
        {'url': 'https://example.com/e1.vtt', 'type': 'text/vtt'},
        {'url': ''},
      ],
    });
    expect(urls.map((u) => u.type), [
      TranscriptFormat.html,
      TranscriptFormat.subrip,
      TranscriptFormat.json,
      TranscriptFormat.unsupported,
    ]);
    expect(urls[1].language, 'de');
    expect(feedTranscriptUrls(null), isEmpty);
    expect(feedTranscriptUrls({'transcripts': 'none'}), isEmpty);
  });

  group('the transcript for a speaker', () {
    final data = {
      'transcripts': [
        {'url': 'https://example.com/e1.html', 'type': 'text/html'},
        {'url': 'https://example.com/e1.srt', 'type': 'application/x-subrip'},
      ],
    };
    late _Podcasts podcasts;
    setUpAll(() => registerFallbackValue(TranscriptUrl(url: 'https://example.com', type: TranscriptFormat.html)));
    setUp(() => podcasts = _Podcasts());

    test('is the stored one when the server has it, without fetching the feed one', () async {
      const stored = [TranscriptCue(start: 0, end: 5, text: 'Stored')];
      expect(await speakerCues(stored, podcasts, data), stored);
      verifyNever(() => podcasts.loadTranscriptByUrl(transcriptUrl: any(named: 'transcriptUrl')));
    });

    test('falls back to the feed one, timed format first, as plain text', () async {
      when(() => podcasts.loadTranscriptByUrl(transcriptUrl: any(named: 'transcriptUrl'))).thenAnswer(
        (_) async => Transcript(subtitles: [
          Subtitle(index: 0, start: Duration.zero, end: const Duration(seconds: 4), data: '<b>Hello</b>  there'),
          Subtitle(index: 1, start: const Duration(seconds: 4), data: '  '),
          Subtitle(index: 2, start: const Duration(seconds: 9), data: 'Second line'),
        ]),
      );
      final cues = await speakerCues(const [], podcasts, data);
      expect(cues.map((c) => (c.start, c.text)), [(0.0, 'Hello there'), (9.0, 'Second line')]);
      expect(cuesAreTimed(cues), isTrue);
      final asked = verify(() => podcasts.loadTranscriptByUrl(transcriptUrl: captureAny(named: 'transcriptUrl')))
          .captured
          .single as TranscriptUrl;
      expect(asked.url, 'https://example.com/e1.srt');
    });

    test('is empty when the feed has none, only an unknown format, or it fails to load', () async {
      expect(await speakerCues(const [], podcasts, null), isEmpty);
      expect(
        await speakerCues(const [], podcasts, {
          'transcripts': [
            {'url': 'https://example.com/e1.vtt', 'type': 'text/vtt'},
          ],
        }),
        isEmpty,
      );
      verifyNever(() => podcasts.loadTranscriptByUrl(transcriptUrl: any(named: 'transcriptUrl')));
      when(() => podcasts.loadTranscriptByUrl(transcriptUrl: any(named: 'transcriptUrl')))
          .thenThrow(Exception('offline'));
      expect(await speakerCues(const [], podcasts, data), isEmpty);
    });
  });

  testWidgets('a transcript without times is shown to read, and tapping it does not seek', (tester) async {
    final relay = _Relay();
    when(() => relay.devices).thenReturn(ValueNotifier([_speaker(position: 70)]));
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SpeakerEpisodeView(
            service: relay,
            deviceId: 'ma:7:kitchen',
            loader: (_) async => (
              chapters: const <Chapter>[],
              cues: const [TranscriptCue(start: 0, end: 1, text: 'The whole page of text')],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('Transcript'));
    await tester.pumpAndSettle();

    expect(find.text('0:00'), findsNothing);
    expect(tester.widget<Text>(find.text('The whole page of text')).style!.fontWeight, FontWeight.normal);
    await tester.tap(find.text('The whole page of text'));
    verifyNever(() => relay.sendCommand(any(), any(), any()));
    await tester.pumpWidget(const SizedBox());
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
