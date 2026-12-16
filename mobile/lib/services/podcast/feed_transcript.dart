import 'package:pinepods_mobile/entities/transcript.dart';
import 'package:pinepods_mobile/services/pinepods/pinepods_service.dart';
import 'package:pinepods_mobile/services/podcast/podcast_service.dart';

/// The transcript links an episode's feed publishes (Podcasting 2.0), from the
/// server's data for the episode. The format is read from the link's address,
/// MIME type or type, in that order of preference: JSON, SubRip, then HTML.
List<TranscriptUrl> feedTranscriptUrls(Map<String, dynamic>? podcast2Data) {
  final raw = podcast2Data?['transcripts'];
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is Map && '${item['url'] ?? ''}'.isNotEmpty)
        TranscriptUrl(
          url: '${item['url']}',
          type: _format(item),
          language: '${item['language'] ?? item['lang'] ?? 'en'}',
          rel: item['rel']?.toString(),
        ),
  ];
}

TranscriptFormat _format(Map<dynamic, dynamic> item) {
  final url = '${item['url'] ?? ''}'.toLowerCase();
  final mime = '${item['mime_type'] ?? ''}'.toLowerCase();
  final type = '${item['type'] ?? ''}'.toLowerCase();
  bool any(String word) => mime.contains(word) || type.contains(word);
  if (url.contains('.json') || any('json')) return TranscriptFormat.json;
  if (url.contains('.srt') || url.contains('subrip') || any('srt') || type.contains('subrip')) {
    return TranscriptFormat.subrip;
  }
  if (url.contains('transcript') || any('html')) return TranscriptFormat.html;
  return TranscriptFormat.unsupported;
}

/// Whether [cues] carry times. An HTML transcript arrives as one untimed block.
bool cuesAreTimed(List<TranscriptCue> cues) => cues.length > 1 || cues.any((c) => c.start > 0);

/// The lines of the first usable transcript in [urls], timed formats first.
/// Empty when there is none or it cannot be loaded.
Future<List<TranscriptCue>> loadFeedTranscriptCues(PodcastService service, List<TranscriptUrl> urls) async {
  final usable = urls.where((u) => u.type != TranscriptFormat.unsupported).toList();
  if (usable.isEmpty) return const [];
  final url = usable.firstWhere((u) => u.type != TranscriptFormat.html, orElse: () => usable.first);
  final transcript = await service.loadTranscriptByUrl(transcriptUrl: url);
  return [
    for (final s in transcript.subtitles)
      if ((s.data ?? '').trim().isNotEmpty)
        TranscriptCue(
          start: s.start.inMilliseconds / 1000,
          end: (s.end ?? s.start).inMilliseconds / 1000,
          text: _plainText(s.data!),
        ),
  ];
}

String _plainText(String data) => data
    .replaceAll('{{HTMLFULL}}', '')
    .replaceAll(RegExp(r'<[^>]*>'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
