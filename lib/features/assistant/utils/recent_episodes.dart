import 'package:portfolio_assistant/features/assistant/utils/pii_scrubber.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/porty_episode.dart';
import 'package:portfolio_assistant/features/porty_opening/domain/porty_opening.dart';

/// Los resúmenes de las últimas charlas para `recent_episodes` del
/// PORTFOLIO_BRIEF (F1). Son texto derivado de lo que escribió el usuario y
/// vuelve al modelo: viaja siempre como datos no confiables dentro del brief,
/// nunca en el system prompt (ver `recentEpisodesGuidance` y `[W:RESUME]`).
abstract final class RecentEpisodes {
  static const maxEpisodes = 3;
  static const maxAgeDays = 30;
  static const maxLoopsPerEpisode = 2;

  /// Un pendiente se le ofrece al modelo como mucho esta cantidad de veces
  /// (S4, S10): la misma cuenta que usa la apertura del chat.
  static const maxLoopShows = PortyOpening.maxLoopShows;

  static const maxSummaryChars = 600;
  static const maxLoopChars = 160;

  /// [episodes] viene del más reciente al más viejo. Sin el de
  /// [currentConversationId]. [loopShown]: cuántas veces se mostró cada
  /// pendiente (`OpeningLoop.countKey`). [alreadyOffered]: los que ya se
  /// ofrecieron (y contaron) en esta charla.
  static RecentEpisodesBrief build(
    List<PortyEpisode> episodes, {
    required DateTime now,
    String? currentConversationId,
    Map<String, int> loopShown = const {},
    Set<String> alreadyOffered = const {},
  }) {
    final brief = <Map<String, Object?>>[];
    final offered = <OpeningLoop>[];
    final recent = [...episodes]
      ..sort((a, b) => b.endedAt.compareTo(a.endedAt));
    for (final e in recent) {
      if (brief.length >= maxEpisodes) break;
      if (e.conversationId == currentConversationId) continue;
      if (now.difference(e.endedAt) > const Duration(days: maxAgeDays)) {
        continue;
      }
      final loops = <Map<String, Object?>>[];
      for (final l in e.activeLoops) {
        if (loops.length >= maxLoopsPerEpisode) break;
        final loop = OpeningLoop(episodeId: e.id, loopId: l.id, text: l.text);
        // Uno ya contado en esta charla sigue a la vista; uno que llegó al
        // tope en otras charlas ya no se ofrece.
        if (!alreadyOffered.contains(loop.countKey) &&
            (loopShown[loop.countKey] ?? 0) >= maxLoopShows) {
          continue;
        }
        loops.add({
          'id': 'e${brief.length + 1}.l${loops.length + 1}',
          'text': _clip(l.text, maxLoopChars),
          'kind': l.kind.wire,
        });
        offered.add(loop);
      }
      final summary = _clip(e.summary, maxSummaryChars);
      if (summary.isEmpty) continue;
      brief.add({
        'when': _day(e.endedAt),
        'summary': summary,
        if (loops.isNotEmpty) 'open_loops': loops,
      });
    }
    return RecentEpisodesBrief(brief, offered);
  }

  static String _clip(String text, int max) {
    final clean = PortyPiiScrubber.clean(text.trim());
    return clean.length <= max ? clean : clean.substring(0, max);
  }

  static String _day(DateTime d) {
    final u = d.toUtc();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${u.year}-${two(u.month)}-${two(u.day)}';
  }
}

class RecentEpisodesBrief {
  const RecentEpisodesBrief(this.entries, this.offeredLoops);

  static const empty = RecentEpisodesBrief([], []);

  /// Lo que va en `recent_episodes`.
  final List<Map<String, Object?>> entries;

  /// Los pendientes que se le ofrecieron al modelo (cuentan una aparición).
  final List<OpeningLoop> offeredLoops;
}
