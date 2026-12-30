import 'package:portfolio_assistant/features/home_widget/domain/widget_insight_copy.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_items_selector.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_questions.dart';
import 'package:portfolio_assistant/features/home_widget/domain/widget_snapshot.dart';

/// A qué se refiere un renglón tocado del widget que no es una noticia ni un
/// resultado.
sealed class WidgetTapSubject {
  const WidgetTapSubject();
}

class WidgetTapTicker extends WidgetTapSubject {
  const WidgetTapTicker(this.ticker);
  final String ticker;
}

class WidgetTapInsight extends WidgetTapSubject {
  const WidgetTapInsight(this.insight);
  final WidgetInsightInput insight;
}

/// Reconoce lo que se tocó en el widget a partir de los datos del usuario de
/// ahora. La URL solo trae ids opacos, pero son determinísticos: se vuelven a
/// calcular con cada ticker, meta o aviso y se comparan. Así un toque funciona
/// aunque la caché privada no tenga el id (el widget se escribió pero la caché
/// no, o la escribió el refresco de fondo en otro isolate).
class WidgetTapResolver {
  const WidgetTapResolver({
    this.tickers = const [],
    this.biggestTicker,
    this.goalLabels = const [],
    this.insights = const [],
  });

  /// Los tickers de la cartera (y el del desvío del plan, si hay).
  final List<String> tickers;
  final String? biggestTicker;
  final List<String> goalLabels;
  final List<WidgetInsightInput> insights;

  static const _risks = ['conservative', 'moderate', 'aggressive'];

  Set<String> get _allTickers => {
    for (final t in [...tickers, for (final i in insights) i.ticker])
      if (t != null && t.isNotEmpty) ...[t, t.toUpperCase()],
  };

  Set<String> get _allGoals => {
    ...goalLabels,
    for (final i in insights)
      if (i.goalLabel != null) i.goalLabel!,
  };

  /// Los datos y la variante de la pregunta [ref] de [template], o `null` si
  /// no es de nada que tenga este usuario.
  ({Map<String, String> args, bool hidden})? question(
    WidgetQuestionTemplate template,
    String ref,
  ) {
    final candidates = <Map<String, String>>[
      ...switch (template) {
        WidgetQuestionTemplate.goalProgress => [
          for (final g in _allGoals) {'goal': g},
        ],
        WidgetQuestionTemplate.profile => [
          for (final r in _risks) {'risk': r},
        ],
        WidgetQuestionTemplate.moverToday ||
        WidgetQuestionTemplate.moverLast => [
          for (final t in _allTickers) ...[
            {'ticker': t},
            {'ticker': t, 'dir': 'up'},
            {'ticker': t, 'dir': 'down'},
          ],
        ],
        _ => [
          for (final t in _allTickers) {'ticker': t},
        ],
      },
    ];
    for (final args in candidates) {
      if (_refOf(template, args, hidden: false) == ref) {
        return (args: args, hidden: false);
      }
    }
    // Con posiciones ocultas la pregunta no lleva ningún dato (el ref es igual
    // para todos): solo vale si el usuario tiene de qué preguntar.
    final hasSubject =
        template == WidgetQuestionTemplate.goalProgress
            ? _allGoals.isNotEmpty
            : tickers.isNotEmpty;
    if (hasSubject &&
        template.hiddenKey != null &&
        _refOf(template, const {}, hidden: true) == ref) {
      return (args: const {}, hidden: true);
    }
    return null;
  }

  static String _refOf(
    WidgetQuestionTemplate template,
    Map<String, String> args, {
    required bool hidden,
  }) => WidgetQuestionDraft(
    template: template,
    source: WidgetQuestionSource.novelty,
    subject: '',
    args: args,
  ).ref(hidden: hidden);

  /// De qué es el renglón [id] de clase [kind]. Sin [id] (un widget dibujado
  /// por una versión anterior) solo se sabe la posición más grande.
  WidgetTapSubject? item(WidgetFeedKind? kind, String? id) {
    switch (kind) {
      case WidgetFeedKind.mover || WidgetFeedKind.biggest:
        for (final t in _allTickers) {
          if (id == feedId(kind!.wire, t.toUpperCase())) {
            return WidgetTapTicker(t);
          }
        }
        final biggest = biggestTicker;
        return kind == WidgetFeedKind.biggest && id == null && biggest != null
            ? WidgetTapTicker(biggest)
            : null;
      case WidgetFeedKind.insight:
        for (final i in insights) {
          if (id == feedId('insight', i.id)) return WidgetTapInsight(i);
        }
        return null;
      case _:
        return null;
    }
  }

  /// El id de un renglón del feed: el mismo que arma `WidgetFeedBuilder`.
  static String feedId(String kind, String subject) =>
      WidgetItemsSelector.itemId('$kind|$subject');
}
