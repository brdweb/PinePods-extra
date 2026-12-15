import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pinepods_mobile/l10n/app_localizations.dart';
import 'package:pinepods_mobile/services/global_services.dart';
import 'package:pinepods_mobile/services/nowplaying/nowplaying_service.dart';
import 'package:pinepods_mobile/services/pinepods/pinepods_audio_service.dart';
import 'package:pinepods_mobile/services/pinepods/pinepods_service.dart';
import 'package:pinepods_mobile/ui/podcast/remote_devices_button.dart';

class _Relay extends Mock implements NowPlayingService {}

class _PinePods extends Mock implements PinepodsService {}

class _Audio extends Mock implements PinepodsAudioService {}

void main() {
  testWidgets(
    'Other devices lists a speaker and sends transport to its relay ID',
    (tester) async {
      final relay = _Relay();
      final devices = remoteDevicesFromFrame({
        'devices': [
          {
            'device_id': 'browser',
            'device_type': 'web',
            'device_name': 'Desktop browser',
          },
        ],
        'ma_devices': [
          {
            'device_id': 'ma:7:kitchen',
            'device_type': 'music_assistant',
            'device_name': 'Kitchen',
            'episode_id': 9,
            'title': 'The sound of the forest',
            'playing': true,
            'duration_sec': 1200,
            'position_sec': 240,
            'volume_level': 45,
            'capabilities': [
              'play_episode',
              'pause',
              'seek',
              'volume_set',
              'volume_mute',
              'stop',
            ],
          },
        ],
      }, 'phone');
      when(() => relay.devices).thenReturn(ValueNotifier(devices));
      when(() => relay.lastCommandError).thenReturn(ValueNotifier(null));
      when(() => relay.hasLocalPlayback).thenReturn(false);
      when(
        () => relay.sendCommand(any(), any(), any()),
      ).thenReturn('test-command');
      GlobalServices.initialize(
        pinepodsAudioService: _Audio(),
        pinepodsService: _PinePods(),
        nowPlayingService: relay,
      );
      await tester.binding.setSurfaceSize(const Size(390, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            appBar: AppBar(actions: const [RemoteDevicesButton()]),
          ),
        ),
      );
      await tester.tap(find.byType(IconButton));
      await tester.pumpAndSettle();
      expect(find.text('Kitchen'), findsOneWidget);
      expect(find.text('Desktop browser'), findsOneWidget);
      await tester.tap(find.byTooltip('Pause'));
      verify(() => relay.sendCommand('ma:7:kitchen', 'pause', any())).called(1);
    },
  );

  testWidgets('a speaker offers next episode and a sleep timer, and shows the running one', (tester) async {
    final relay = _Relay();
    Map<String, dynamic> speaker(String id, String name, List<String> extra, [Map<String, dynamic>? timer]) => {
          'device_id': 'ma:7:$id',
          'device_type': 'music_assistant',
          'device_name': name,
          'episode_id': 9,
          'title': 'The sound of the forest',
          'playing': true,
          'capabilities': ['play', 'pause', ...extra],
          'sleep_timer': ?timer,
        };
    final soon = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 20 * 60 - 30;
    final devices = remoteDevicesFromFrame({
      'ma_devices': [
        speaker('kitchen', 'Kitchen', ['next', 'sleep_timer', 'group_many'], {'mode': 'minutes', 'ends_at': soon}),
        speaker('den', 'Den', ['sleep_timer'], {'mode': 'episodes', 'left': 2}),
        speaker('old', 'Old relay', []),
      ],
    }, 'phone');
    expect(devices.last.sleepTimer, isNull);
    when(() => relay.devices).thenReturn(ValueNotifier(devices));
    when(() => relay.lastCommandError).thenReturn(ValueNotifier(null));
    when(() => relay.hasLocalPlayback).thenReturn(false);
    when(() => relay.sendCommand(any(), any(), any())).thenReturn('test-command');
    GlobalServices.initialize(
      pinepodsAudioService: _Audio(),
      pinepodsService: _PinePods(),
      nowPlayingService: relay,
    );
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(appBar: AppBar(actions: const [RemoteDevicesButton()])),
      ),
    );
    await tester.tap(find.byTooltip('Other devices'));
    await tester.pumpAndSettle();

    // Only speakers that advertise an action get its control.
    expect(find.byTooltip('Next episode'), findsOneWidget);
    expect(find.byTooltip('Group speakers'), findsOneWidget);
    expect(find.byTooltip('Chapters and transcript'), findsNWidgets(3));
    expect(find.byTooltip('Sleep Timer'), findsNWidgets(2));
    expect(find.text('Sleep Timer: 20 minutes'), findsOneWidget);
    expect(find.text('Sleep Timer: 2 episodes left'), findsOneWidget);

    await tester.tap(find.byTooltip('Next episode'));
    verify(() => relay.sendCommand('ma:7:kitchen', 'next', any())).called(1);

    await tester.tap(find.byTooltip('Sleep Timer').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('30 minutes'));
    await tester.pumpAndSettle();
    verify(() => relay.sendCommand('ma:7:kitchen', 'sleep_timer', {'mode': 'minutes', 'minutes': 30})).called(1);

    await tester.tap(find.byTooltip('Sleep Timer').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Off'));
    await tester.pumpAndSettle();
    verify(() => relay.sendCommand('ma:7:den', 'sleep_timer', {'mode': 'off'})).called(1);
  });

  test('a speaker is asked to resume only from a real position in an unfinished episode', () {
    expect(speakerStart(savedSec: 600, completed: false, startSkip: 30), (resumeSec: 600.0, startSec: 30.0));
    // A saved position inside the intro resumes after it.
    expect(speakerStart(savedSec: 10, completed: false, startSkip: 30), (resumeSec: 30.0, startSec: 30.0));
    expect(speakerStart(savedSec: 600, completed: true, startSkip: 30), (resumeSec: null, startSec: 30.0));
    expect(speakerStart(savedSec: 3, completed: false, startSkip: 0), (resumeSec: null, startSec: 0.0));
    expect(speakerStart(savedSec: double.nan, completed: false, startSkip: -4), (resumeSec: null, startSec: 0.0));
  });

  test('a speaker gets the playlist only for the episode loaded on this phone', () {
    int? playlist(String target, int episode) =>
        speakerPlaylist(targetDeviceId: target, episodeId: episode, localEpisodeId: 9, localPlaylistId: 4);
    expect(playlist('ma:7:kitchen', 9), 4);
    expect(playlist('ma:7:kitchen', 10), isNull);
    expect(playlist('browser', 9), isNull);
  });

  testWidgets('playing on a speaker asks resume or start over; another client is not asked', (tester) async {
    final relay = _Relay();
    final devices = remoteDevicesFromFrame({
      'devices': [
        {'device_id': 'browser', 'device_type': 'web', 'device_name': 'Desktop browser'},
      ],
      'ma_devices': [
        {
          'device_id': 'ma:7:kitchen',
          'device_type': 'music_assistant',
          'device_name': 'Kitchen',
          'capabilities': ['play_episode'],
        },
      ],
    }, 'phone');
    when(() => relay.devices).thenReturn(ValueNotifier(devices));
    GlobalServices.initialize(
      pinepodsAudioService: _Audio(),
      pinepodsService: _PinePods(),
      nowPlayingService: relay,
    );
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(builder: (c) {
          context = c;
          return const Scaffold();
        }),
      ),
    );

    Future<void> playOn(String device, {double saved = 0, bool completed = false, String? choose}) async {
      showPlayOnDevicePicker(
        context,
        episodeId: 9,
        isYoutube: false,
        savedPositionSec: saved,
        completed: completed,
        startSkip: () async => 30,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(device));
      await tester.pumpAndSettle();
      if (choose != null) {
        await tester.tap(find.text(choose));
        await tester.pumpAndSettle();
      }
    }

    // Resuming leaves the position to the server, which has the newest one.
    await playOn('Kitchen', saved: 754, choose: 'Resume at 12:34');
    verify(() => relay.playOnDevice('ma:7:kitchen', 9, false, positionSec: null)).called(1);

    await playOn('Kitchen', saved: 754, choose: 'Start over');
    verify(() => relay.playOnDevice('ma:7:kitchen', 9, false, positionSec: 30)).called(1);

    // Nothing to resume: no question, and it starts after the intro.
    await playOn('Kitchen', saved: 754, completed: true);
    expect(find.text('Start over'), findsNothing);
    verify(() => relay.playOnDevice('ma:7:kitchen', 9, false, positionSec: 30)).called(1);

    await playOn('Desktop browser', saved: 754);
    expect(find.text('Start over'), findsNothing);
    verify(() => relay.playOnDevice('browser', 9, false, positionSec: null)).called(1);
  });

  testWidgets('a long speaker list scrolls below the status bar', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 920);
    tester.view.padding = const FakeViewPadding(top: 40, bottom: 24);
    addTearDown(tester.view.reset);

    final relay = _Relay();
    final devices = remoteDevicesFromFrame({
      'ma_devices': [
        for (var i = 1; i <= 24; i++)
          {
            'device_id': 'ma:7:speaker$i',
            'device_type': 'music_assistant',
            'device_name': 'Speaker $i',
            'volume_level': 50,
            'capabilities': ['play_episode', 'volume_set'],
          },
      ],
    }, 'phone');
    when(() => relay.devices).thenReturn(ValueNotifier(devices));
    when(() => relay.lastCommandError).thenReturn(ValueNotifier(null));
    when(() => relay.hasLocalPlayback).thenReturn(false);
    GlobalServices.initialize(
      pinepodsAudioService: _Audio(),
      pinepodsService: _PinePods(),
      nowPlayingService: relay,
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(appBar: AppBar(actions: const [RemoteDevicesButton()])),
      ),
    );
    await tester.tap(find.byTooltip('Other devices'));
    await tester.pumpAndSettle();

    final sheet = find.byType(BottomSheet);
    final sheetTop = tester.getTopLeft(sheet).dy;
    // A backdrop remains visible and tappable below the system status bar.
    expect(sheetTop, greaterThanOrEqualTo(40 + 0.2 * (920 - 40) - 1));
    final heading = find.text('Other devices');
    final headingTop = tester.getTopLeft(heading);
    await tester.scrollUntilVisible(find.text('Speaker 24'), 400);
    expect(find.text('Speaker 24').hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(heading), headingTop);

    await tester.tapAt(Offset(200, sheetTop - 10));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
  });
}
