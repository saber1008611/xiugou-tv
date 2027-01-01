import 'dart:async';

import '../config/models/vod_config.dart';
import 'cms_json_api.dart' show VodDetailNotFound;
import 'models/vod_models.dart';
import 'search_cancel_token.dart';
import 'search_engine.dart';

typedef MatchedDetail = ({Site site, VodDetail detail});

/// FongMi VideoActivity's automatic search stays inside the detail flow.
/// Do not play a fuzzy result or a known remake without user selection.
Future<MatchedDetail?> firstPlayableDetail({
  required VodItem origin,
  required Stream<SearchBatch> results,
  required SearchCancelToken token,
  required Future<VodDetail?> Function(Site, VodItem) load,
}) async {
  final title = origin.name.trim();
  final year = origin.year?.trim() ?? '';
  bool matches(VodItem item) {
    final date = item.year?.trim() ?? '';
    return (year.isEmpty || date.isEmpty || date == year) &&
        !item.isFolder &&
        item.action == null &&
        (item.name.trim().isEmpty || item.name.trim() == title);
  }

  final seen = <(String, String)>{};
  await for (final batch in results) {
    if (token.isCancelled) return null;
    if (batch.site.changeable != 1 || batch.site.searchable != 1) continue;
    for (final item in batch.items) {
      if (token.isCancelled) return null;
      if (item.name.trim() != title ||
          !matches(item) ||
          item.id.isEmpty ||
          item.id.startsWith('msearch:') ||
          !seen.add((batch.site.key, item.id))) {
        continue;
      }
      try {
        final detail = await load(
          batch.site,
          item,
        ).timeout(const Duration(seconds: 5));
        if (token.isCancelled) return null;
        if (detail != null &&
            matches(detail.item) &&
            detail.sources.any((source) => source.episodes.isNotEmpty)) {
          return (site: batch.site, detail: detail.withCardFallbacks(item));
        }
      } on VodDetailNotFound {
        continue;
      } on Exception {
        // A failed source should not prevent another exact match from playing.
      }
    }
  }
  return null;
}
