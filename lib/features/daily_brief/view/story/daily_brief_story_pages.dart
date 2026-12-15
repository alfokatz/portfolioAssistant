import 'package:easy_localization/easy_localization.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_bundle.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_numbers.dart';
import 'package:portfolio_assistant/features/daily_brief/domain/daily_brief_writer.dart';

/// Lo que las pantallas del brief le piden a quien las abrió (eventos,
/// navegación, paywall). Así las historias no conocen ni el router ni
/// `ProductEvents`.
class BriefStoryActions {
  const BriefStoryActions({
    required this.canCompare,
    required this.feedAvailable,
    required this.onRead,
    required this.onAskAffects,
    required this.onCompare,
    required this.onAskPorty,
    required this.onTeaser,
    required this.onOpenTopic,
    required this.onSeeAll,
    required this.onFeedback,
  });

  final bool canCompare;
  final bool feedAvailable;
  final void Function(String kind, BriefSource? source) onRead;
  final void Function(String title, {BriefSource? source, String? ticker})
  onAskAffects;
  final void Function(String ticker, {required bool held, String? url})
  onCompare;
  final void Function() onAskPorty;
  final void Function() onTeaser;
  final void Function(String topicId) onOpenTopic;
  final void Function() onSeeAll;
  final void Function(bool useful, String? reason) onFeedback;
}

/// Las notas de una posición: la primera se ve en la pantalla; las otras,
/// en el detalle.
class BriefNoteGroup {
  BriefNoteGroup(this.ticker, {required this.watch});

  final String ticker;
  final bool watch;
  final List<BriefLine> lines = [];

  BriefLine get first => lines.first;
}

/// Una pantalla de las historias del brief: una sola idea cada una.
sealed class BriefStoryPage {
  const BriefStoryPage();

  /// Cómo se llama la pantalla (los segmentos de arriba y el lector de
  /// pantalla).
  String get label;

  /// Las pantallas que tiene [brief], en orden: portada, un activo por cada
  /// posición que más pesó (y por cada una con notas), seguidos, mercado,
  /// "Atento a" y cierre. Una sin nada que contar no existe; la portada y el
  /// cierre siempre. Las mismas condiciones que tenían los capítulos.
  static List<BriefStoryPage> of(DailyBrief brief) {
    final movers = brief.numbers.movers;
    final mine = groupNotes([...brief.why, ...brief.heldNews], brief: brief);
    final byTicker = {for (final g in mine) g.ticker: g};
    final assetPages = <BriefAssetPage>[
      for (final m in movers)
        BriefAssetPage(
          ticker: m.ticker,
          mover: m,
          group: byTicker.remove(m.ticker),
        ),
      // Las posiciones con notas que no están entre las que más pesaron.
      for (final g in byTicker.values)
        BriefAssetPage(ticker: g.ticker, group: g),
    ];
    final watch = groupNotes(brief.watchNews, brief: brief, watch: true);
    final hasConcentration = brief.signals.any(
      (s) =>
          s.kind == 'concentration' && s.ticker != null && s.weightPct != null,
    );
    return [
      const BriefCoverPage(),
      ...assetPages,
      if (watch.isNotEmpty) BriefWatchPage(watch),
      if (brief.market.isNotEmpty) const BriefMarketPage(),
      if (brief.earnings.isNotEmpty || hasConcentration) const BriefHeadsPage(),
      const BriefClosePage(),
    ];
  }

  /// Agrupa por ticker las líneas que tienen nota y medio (una nota, una vez),
  /// en el orden en que aparecen.
  static List<BriefNoteGroup> groupNotes(
    List<BriefLine> lines, {
    required DailyBrief brief,
    bool watch = false,
  }) {
    final byTicker = <String, BriefNoteGroup>{};
    final seen = <String>{};
    for (final l in lines) {
      final id = l.newsId;
      if (id == null || brief.sourceOf(id) == null || !seen.add(id)) continue;
      byTicker
          .putIfAbsent(l.ticker, () => BriefNoteGroup(l.ticker, watch: watch))
          .lines
          .add(l);
    }
    return byTicker.values.toList();
  }
}

class BriefCoverPage extends BriefStoryPage {
  const BriefCoverPage();

  @override
  String get label => 'brief_story_title_cover'.tr();
}

/// Un activo: su logo, el % del día y la nota si la hay.
class BriefAssetPage extends BriefStoryPage {
  const BriefAssetPage({required this.ticker, this.mover, this.group});

  final String ticker;

  /// Lo que aportó al cierre (`null` si la posición tiene nota pero no
  /// estuvo entre las que más pesaron).
  final BriefMover? mover;
  final BriefNoteGroup? group;

  @override
  String get label => ticker;
}

class BriefWatchPage extends BriefStoryPage {
  const BriefWatchPage(this.groups);

  final List<BriefNoteGroup> groups;

  @override
  String get label => 'brief_chapter_watch'.tr();
}

class BriefMarketPage extends BriefStoryPage {
  const BriefMarketPage();

  @override
  String get label => 'brief_chapter_market'.tr();
}

class BriefHeadsPage extends BriefStoryPage {
  const BriefHeadsPage();

  @override
  String get label => 'brief_story_heads_title'.tr();
}

class BriefClosePage extends BriefStoryPage {
  const BriefClosePage();

  @override
  String get label => 'brief_story_title_close'.tr();
}
