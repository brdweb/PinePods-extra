import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:pinepods_mobile/entities/chapter.dart';
import 'package:pinepods_mobile/l10n/L.dart';
import 'package:pinepods_mobile/services/global_services.dart';
import 'package:pinepods_mobile/services/nowplaying/nowplaying_service.dart';
import 'package:pinepods_mobile/services/pinepods/pinepods_service.dart';
import 'package:pinepods_mobile/services/podcast/feed_transcript.dart';
import 'package:pinepods_mobile/services/podcast/podcast_service.dart';
import 'package:pinepods_mobile/services/value4value/value4value_api.dart';
import 'package:pinepods_mobile/ui/icons/phosphor_icons.dart';
import 'package:pinepods_mobile/ui/widgets/soft_ui.dart';
import 'package:provider/provider.dart';

/// The chapters and transcript of the episode a speaker is playing.
typedef SpeakerEpisodeContent = ({List<Chapter> chapters, List<TranscriptCue> cues});

/// Loads [SpeakerEpisodeContent] for an episode id.
typedef SpeakerEpisodeLoader = Future<SpeakerEpisodeContent> Function(int episodeId);

/// Where the speaker is now. A device update is a snapshot, so a playing
/// speaker is moved forward by the time since it, for at most 30 seconds: the
/// server sends a new one about every 10, and a lost connection must not run on.
double speakerPosition(NowPlayingDevice device, DateTime now) {
  final base = device.positionSec.isFinite && device.positionSec > 0 ? device.positionSec : 0.0;
  if (!device.playing || device.updatedAt <= 0) return base;
  final elapsed = now.millisecondsSinceEpoch / 1000 - device.updatedAt;
  if (elapsed < 0 || elapsed > 30) return base;
  return base + elapsed * (device.speed > 0 ? device.speed : 1.0);
}

/// Chapters for the table of contents, from the server's Podcasting 2.0 data.
List<Chapter> speakerChapters(Map<String, dynamic>? podcast2Data) {
  final raw = podcast2Data?['chapters'];
  if (raw is! List) return const [];
  double? seconds(Object? value) => value is num ? value.toDouble() : double.tryParse('$value');
  return [
    for (final item in raw)
      if (item is Map && item['toc'] != false)
        Chapter(
          title: '${item['title'] ?? ''}',
          imageUrl: null,
          startTime: seconds(item['startTime'] ?? item['start_time']) ?? 0,
          endTime: seconds(item['endTime'] ?? item['end_time']),
        ),
  ];
}

/// The transcript to show: the one the server has [stored], else the one the
/// episode's feed links to, as the phone's own player does. A feed transcript
/// that cannot be loaded leaves none, without losing the chapters.
Future<List<TranscriptCue>> speakerCues(
    List<TranscriptCue> stored, PodcastService podcasts, Map<String, dynamic>? podcast2Data) async {
  if (stored.isNotEmpty) return stored;
  try {
    return await loadFeedTranscriptCues(podcasts, feedTranscriptUrls(podcast2Data));
  } catch (_) {
    return const [];
  }
}

/// Opens the sheet for the speaker with relay id [deviceId].
Future<void> showSpeakerEpisodeSheet(BuildContext context, NowPlayingService service, String deviceId) async {
  final userId = valueSessionOf(context)?.userId;
  final api = GlobalServices.pinepodsService;
  if (userId == null || api == null) return;
  final podcasts = Provider.of<PodcastService>(context, listen: false);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    builder: (context) => FractionallySizedBox(
      heightFactor: 0.85,
      child: SpeakerEpisodeView(
        service: service,
        deviceId: deviceId,
        loader: (episodeId) async {
          final data = await api.fetchPodcasting2Data(episodeId, userId);
          final stored = (await api.getEpisodeTranscript(episodeId, userId))?.cues ?? const <TranscriptCue>[];
          return (chapters: speakerChapters(data), cues: await speakerCues(stored, podcasts, data));
        },
      ),
    ),
  );
}

/// Chapters and transcript for a speaker's episode. Both follow the speaker,
/// and tapping a chapter or a line seeks the speaker there.
class SpeakerEpisodeView extends StatefulWidget {
  const SpeakerEpisodeView({super.key, required this.service, required this.deviceId, required this.loader});

  final NowPlayingService service;
  final String deviceId;
  final SpeakerEpisodeLoader loader;

  @override
  State<SpeakerEpisodeView> createState() => _SpeakerEpisodeViewState();
}

class _SpeakerEpisodeViewState extends State<SpeakerEpisodeView> {
  static const _rowHeight = 56.0;

  final _transcriptScroll = ScrollController();
  final _currentCue = GlobalKey();
  Timer? _clock;
  int _episodeId = 0;
  SpeakerEpisodeContent? _content;
  double _position = 0;
  int _cue = -1;
  bool _follow = true;

  NowPlayingDevice? get _device =>
      widget.service.devices.value.where((d) => d.deviceId == widget.deviceId).firstOrNull;

  @override
  void initState() {
    super.initState();
    widget.service.devices.addListener(_sync);
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => _sync());
    _sync();
  }

  @override
  void dispose() {
    widget.service.devices.removeListener(_sync);
    _clock?.cancel();
    _transcriptScroll.dispose();
    super.dispose();
  }

  /// Follow the speaker: reload when its episode changes, then move the highlight.
  void _sync() {
    if (!mounted) return;
    final device = _device;
    final episodeId = device?.episodeId ?? 0;
    if (episodeId != _episodeId) {
      _episodeId = episodeId;
      _content = null;
      _cue = -1;
      if (episodeId != 0) _load(episodeId);
    }
    final position = device == null ? 0.0 : speakerPosition(device, DateTime.now());
    final cues = _content?.cues ?? const <TranscriptCue>[];
    final cue = cues.lastIndexWhere((c) => c.start <= position);
    final moved = cue != _cue;
    setState(() {
      _position = position;
      _cue = cue;
    });
    if (moved && _follow) _showCurrentCue();
  }

  Future<void> _load(int episodeId) async {
    SpeakerEpisodeContent content;
    try {
      content = await widget.loader(episodeId);
    } catch (_) {
      content = (chapters: const <Chapter>[], cues: const <TranscriptCue>[]);
    }
    if (!mounted || episodeId != _episodeId) return;
    _content = content;
    _sync();
  }

  void _showCurrentCue() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _cue < 0 || !_transcriptScroll.hasClients) return;
      final row = _currentCue.currentContext;
      if (row != null) {
        Scrollable.ensureVisible(row, alignment: 0.3, duration: const Duration(milliseconds: 300));
      } else {
        // Not built yet: jump close to it. The next tick settles on it.
        final max = _transcriptScroll.position.maxScrollExtent;
        _transcriptScroll.jumpTo(((_cue - 2) * _rowHeight).clamp(0.0, max));
      }
    });
  }

  void _seek(double seconds) {
    if (_device?.supports('seek') != true) return;
    widget.service.sendCommand(widget.deviceId, 'seek', {'position_sec': seconds});
  }

  static String _time(double seconds) {
    final d = Duration(seconds: seconds.isFinite && seconds > 0 ? seconds.floor() : 0);
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    final m = d.inMinutes.remainder(60);
    return d.inHours > 0 ? '${d.inHours}:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
  }

  /// A line to tap. An untimed one ([timed] false) shows no time and seeks nowhere.
  Widget _row({Key? key, required double start, required String text, required bool current, bool timed = true}) {
    final theme = Theme.of(context);
    return InkWell(
      key: key,
      onTap: timed ? () => _seek(start) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (timed)
              SizedBox(
                width: 60,
                child: Text(_time(start), style: theme.textTheme.bodySmall!.copyWith(color: theme.hintColor)),
              ),
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.bodyLarge!.copyWith(
                  color: current ? theme.colorScheme.primary : null,
                  fontWeight: current ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _empty(String text) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(text, textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).hintColor)),
        ),
      );

  Widget _chapters(List<Chapter> chapters) {
    if (chapters.isEmpty) return _empty(L.of(context)!.speakerNoChapters);
    final current = chapters.lastIndexWhere((c) => c.startTime <= _position);
    return ListView.builder(
      itemCount: chapters.length,
      itemBuilder: (context, index) => _row(
        start: chapters[index].startTime,
        text: chapters[index].title,
        current: index == current,
      ),
    );
  }

  Widget _transcript(List<TranscriptCue> cues) {
    if (cues.isEmpty) return _empty(L.of(context)!.no_transcript_available);
    final timed = cuesAreTimed(cues);
    return Stack(
      children: [
        // Scrolling by hand stops the follow, so a line can be read in peace.
        NotificationListener<UserScrollNotification>(
          onNotification: (n) {
            if (n.direction != ScrollDirection.idle && _follow) setState(() => _follow = false);
            return false;
          },
          child: ListView.builder(
            controller: _transcriptScroll,
            padding: const EdgeInsets.only(bottom: 72),
            itemCount: cues.length,
            itemBuilder: (context, index) => _row(
              key: timed && index == _cue ? _currentCue : null,
              start: cues[index].start,
              text: cues[index].text,
              current: timed && index == _cue,
              timed: timed,
            ),
          ),
        ),
        if (timed && !_follow)
          Positioned(
            bottom: 16,
            left: 0,
            right: 0,
            child: Center(
              child: FilterPill(
                label: L.of(context)!.follow_along,
                icon: PhosphorIconsRegular.arrowDown,
                selected: true,
                onTap: () {
                  setState(() => _follow = true);
                  _showCurrentCue();
                },
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L.of(context)!;
    final device = _device;
    final content = _content;
    final title = (device == null || device.title.isEmpty) ? l10n.speakerNothingPlaying : device.title;
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          TabBar(tabs: [Tab(text: l10n.chapters_label), Tab(text: l10n.transcript_label)]),
          Expanded(
            child: _episodeId == 0
                ? _empty(l10n.speakerNothingPlaying)
                : content == null
                    ? const Center(child: CircularProgressIndicator())
                    : TabBarView(children: [_chapters(content.chapters), _transcript(content.cues)]),
          ),
        ],
      ),
    );
  }
}
