part of 'vod_detail_dialog.dart';

typedef _DetailLocation = ({int source, int index});
typedef _MainPlay = ({
  int? source,
  int? index,
  String episodeName,
  HistoryRecord? record,
});

/// Playback names/indices are never inferred from the grid's visual sort order.
class _DetailPlayback {
  _DetailPlayback(this.page);

  final _CinematicVodPage page;
  List<PlayFrom> get sources => page.detail.sources;

  bool _belongs(HistoryRecord r) {
    final item = page.detail.item;
    final site = item.siteKey;
    return r.vodId == item.id &&
        (site == null || site.isEmpty || r.siteKey == site);
  }

  late final List<HistoryRecord> _history = [
    if (page.lastWatched case final r? when _belongs(r)) r,
    if (page.history?.resumeRecord case final r? when _belongs(r)) r,
    ...page.episodeHistory.where(_belongs),
  ];

  // A library can explicitly select a different episode than the most recent one.
  late final HistoryRecord? lastWatched =
      page.nativeDetail != null &&
          (page.current != null ||
              page.history != null ||
              page.lastWatched != null)
      ? [
          page.history?.resumeRecord,
          page.lastWatched,
        ].whereType<HistoryRecord>().where(_belongs).firstOrNull
      : _history.fold<HistoryRecord?>(
          null,
          (latest, r) =>
              latest == null || r.timestamp > latest.timestamp ? r : latest,
        );

  late final _DetailLocation? current = _currentLocation();
  late final _DetailLocation? history = _historyLocation();

  _DetailLocation? _currentLocation() {
    final snapshot = page.current;
    if (snapshot == null) return null;
    final matches = <_DetailLocation>[
      for (final (source, line) in sources.indexed)
        if (snapshot.index >= 0 &&
            snapshot.index < line.episodes.length &&
            snapshot.matches(
              sourceName: line.name,
              index: snapshot.index,
              episodeName: line.episodes[snapshot.index].name,
            ))
          (source: source, index: snapshot.index),
    ];
    return matches.singleOrNull;
  }

  _DetailLocation? _historyLocation() {
    final selection = page.history;
    if (selection != null &&
        identical(selection.resumeRecord, lastWatched) &&
        selection.sourceIndex >= 0 &&
        selection.sourceIndex < sources.length) {
      final line = sources[selection.sourceIndex];
      if (line.name == selection.sourceName &&
          selection.index >= 0 &&
          selection.index < line.episodes.length) {
        final episode = line.episodes[selection.index];
        if (episode.name == selection.episode.name &&
            episode.url == selection.episode.url) {
          return (source: selection.sourceIndex, index: selection.index);
        }
      }
    }
    final r = lastWatched;
    if (r == null) return null;
    // With no host selection, only a unique URL or unique title on the original line is safe.
    return _locations(r, byUrl: true, sameLine: true).singleOrNull ??
        _locations(r, byUrl: true, sameLine: false).singleOrNull ??
        _locations(r, byUrl: false, sameLine: true).singleOrNull;
  }

  Iterable<_DetailLocation> _locations(
    HistoryRecord r, {
    required bool byUrl,
    required bool sameLine,
  }) sync* {
    if (byUrl && r.episodeUrl.isEmpty) return;
    for (final (source, line) in sources.indexed) {
      if (sameLine && r.sourceName != line.name) continue;
      for (final (index, episode) in line.episodes.indexed) {
        if (byUrl
            ? r.episodeUrl == episode.url
            : r.episodeName == episode.name) {
          yield (source: source, index: index);
        }
      }
    }
  }

  bool failed(int source) =>
      page.failedLines.contains(lineSwitchKey(source, sources[source].name));

  late final int initialSource =
      current?.source ??
      history?.source ??
      sources.indexed
          .where((line) => line.$2.episodes.isNotEmpty && !failed(line.$1))
          .firstOrNull
          ?.$1 ??
      sources.indexed
          .where((line) => line.$2.episodes.isNotEmpty)
          .firstOrNull
          ?.$1 ??
      0;

  List<VodEpisode> episodes(int source) =>
      sources.isEmpty ? const [] : sources[source].episodes;

  int? initialIndex(int source) => switch ((current, history)) {
    ((source: final s, :final index), _) when s == source => index,
    (_, (source: final s, :final index)) when s == source => index,
    _ => null,
  };

  _MainPlay? mainAction(int source, {required bool followSelectedSource}) {
    final r = lastWatched;
    final target = history;
    if (r?.resumePosition != null &&
        (page.nativeDetail == null || current == null || current == target) &&
        (!followSelectedSource || target?.source == source)) {
      if (target != null) {
        return (
          source: target.source,
          index: target.index,
          episodeName: r!.episodeName,
          record: r,
        );
      }
      if (page.onResumeHistory != null) {
        return (
          source: null,
          index: null,
          episodeName: r!.episodeName,
          record: r,
        );
      }
    }
    final line = episodes(source);
    if (line.isEmpty) return null;
    final index = initialIndex(source) ?? 0;
    return (
      source: source,
      index: index,
      episodeName: line[index].name,
      record: null,
    );
  }

  // Real history only: do not assume all lower-numbered episodes were watched.
  final _watched = <int, Map<int, HistoryRecord>>{};

  Map<int, HistoryRecord> watchedOn(int source) =>
      _watched.putIfAbsent(source, () => _matchWatched(source));

  Map<int, HistoryRecord> _matchWatched(int source) {
    if (_history.isEmpty || sources.isEmpty) return const {};
    final line = sources[source];
    final byUrl = <String, List<int>>{};
    final byName = <String, List<int>>{};
    for (final (i, episode) in line.episodes.indexed) {
      if (episode.url.isNotEmpty) (byUrl[episode.url] ??= []).add(i);
      (byName[episode.name] ??= []).add(i);
    }
    final matched = <int, HistoryRecord>{};
    for (final r in _history) {
      final urls = byUrl[r.episodeUrl];
      final index =
          urls?.singleOrNull ??
          (r.sourceName == line.name
              ? byName[r.episodeName]?.singleOrNull
              : null);
      if (index == null) continue;
      final previous = matched[index];
      if (previous == null || previous.timestamp < r.timestamp) {
        matched[index] = r;
      }
    }
    return matched;
  }
}
