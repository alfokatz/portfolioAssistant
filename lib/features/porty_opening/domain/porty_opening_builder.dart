import 'package:intl/intl.dart';
import 'package:portfolio_assistant/features/display_currency/domain/display_currency.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/porty_episode.dart';
import 'package:portfolio_assistant/features/porty_opening/domain/next_step.dart';
import 'package:portfolio_assistant/features/porty_opening/domain/porty_opening.dart';
import 'package:portfolio_assistant/features/subscription/config/paywall_source.dart';

/// Una tenencia de hoy (con su precio actual).
class OpeningHolding {
  const OpeningHolding({required this.ticker, required this.price});

  final String ticker;
  final double price;
}

/// Una alerta que se disparó. [condition] ya viene armada sin palabras
/// (">= $120", "+5 %"): sirve igual en los dos idiomas.
class OpeningAlert {
  const OpeningAlert({
    required this.ticker,
    required this.condition,
    required this.triggeredAt,
  });

  final String ticker;
  final String condition;
  final DateTime triggeredAt;
}

/// Lo que más se alejó del plan guardado, ya pasado su umbral.
class OpeningPlanDrift {
  const OpeningPlanDrift({
    required this.ticker,
    required this.currentPct,
    required this.targetPct,
    required this.thresholdPts,
  });

  final String ticker;
  final double currentPct;
  final double targetPct;
  final double thresholdPts;
}

/// Una meta atrasada: lo aportado hasta hoy contra lo previsto.
class OpeningGoalBehind {
  const OpeningGoalBehind({
    required this.goalId,
    required this.label,
    required this.done,
    required this.needed,
    this.currency = DisplayCurrency.usd,
  });

  final String goalId;
  final String label;
  final double done;
  final double needed;
  final DisplayCurrency currency;
}

/// La fecha ex-dividendo de una tenencia del usuario (nunca de la watchlist
/// ni de un ticker que no tiene: revisión de compliance, B5).
class OpeningExDividend {
  const OpeningExDividend({required this.ticker, required this.date});

  final String ticker;
  final DateTime date;
}

/// Todo lo que el builder necesita, ya leído. Puro: ni red ni providers.
class PortyOpeningInput {
  const PortyOpeningInput({
    required this.now,
    required this.language,
    this.useEpisodes = true,
    this.episodes = const [],
    this.topicsLastAskedAt,
    this.holdings = const [],
    this.triggeredAlerts = const [],
    this.planDrift,
    this.goalsBehind = const [],
    this.exDividends = const [],
    this.whyMovedLocked = false,
    this.unreadPortyMessages = 0,
    this.loopShown = const {},
  });

  final DateTime now;

  /// `es` o `en` (`AppLanguage.code`): fechas y días de la semana.
  final String language;

  /// Los resúmenes de charlas se pueden usar: el interruptor está prendido
  /// y el aviso reconocido (S3). Si es `false` la apertura usa el respaldo
  /// sin episodios: "la última vez" sale de [topicsLastAskedAt] y no hay
  /// movimiento por tenencia ni pendiente.
  final bool useEpisodes;

  /// Los más recientes primero.
  final List<PortyEpisode> episodes;

  /// `porty_topics.last_asked_at` más reciente (el respaldo).
  final DateTime? topicsLastAskedAt;
  final List<OpeningHolding> holdings;
  final List<OpeningAlert> triggeredAlerts;
  final OpeningPlanDrift? planDrift;
  final List<OpeningGoalBehind> goalsBehind;

  /// Fechas ex-dividendo de tenencias; entra la más próxima dentro de
  /// [PortyOpeningBuilder.exDividendWindow].
  final List<OpeningExDividend> exDividends;

  /// Free con el flag `porty_why_moved` prendido (O8): la línea de una
  /// tenencia que se movió lleva `why_moved_free` en vez del chip de
  /// "¿por qué se movió?".
  final bool whyMovedLocked;

  /// Mensajes de Porty sin leer en la bandeja (F4; hasta entonces 0).
  final int unreadPortyMessages;

  /// Cuántas veces se mostró cada pendiente (`OpeningLoop.countKey`).
  final Map<String, int> loopShown;
}

/// Arma la apertura del chat (F3) sin modelo y sin gastar consultas. Puro:
/// [PortyOpeningInput.now] es inyectable. Los textos son las plantillas de
/// la revisión de compliance §5.5; los chips, la lista cerrada de §5.4.
abstract final class PortyOpeningBuilder {
  /// Si la última charla terminó hace menos que esto, no hay apertura.
  static const minGap = Duration(hours: 6);

  /// Una tenencia entra si se movió al menos esto (en %) desde la última
  /// charla...
  static const minMovePct = 3.0;

  /// ...o si aportó al menos esto a la cartera (puntos). Constantes de
  /// producto, no de compliance.
  static const minContributionPts = 0.5;

  /// Cuántas tenencias en movimiento como máximo.
  static const maxMoves = 3;

  /// La línea de ex-dividendo entra si la fecha cae dentro de este plazo.
  static const exDividendWindow = Duration(days: 7);

  /// Desde cuándo se nombra el día con la fecha y no con el día de la
  /// semana ("desde el jueves" deja de ser claro).
  static const weekdayWindow = Duration(days: 6);

  /// `null` si no hay nada que mostrar: sin charla anterior, o hace menos
  /// de [minGap].
  static PortyOpening? build(PortyOpeningInput input) {
    final episodes =
        input.useEpisodes ? input.episodes : const <PortyEpisode>[];
    final last = episodes.isEmpty ? null : episodes.first;
    final since = last?.endedAt ?? input.topicsLastAskedAt;
    if (since == null) return null;
    if (input.now.difference(since) < minGap) return null;

    final moves = _moves(last?.snapshot, input);
    final alert = _alert(input, since);
    final candidates = <OpeningLine?>[
      alert,
      if (moves.isNotEmpty) moves[0].line,
      _plan(input.planDrift),
      _goal(input.goalsBehind),
      _exDividend(input),
      if (moves.length > 1) moves[1].line,
      if (moves.length > 2) moves[2].line,
      _messages(input.unreadPortyMessages),
    ];
    var lines =
        [
          for (final l in candidates)
            if (l != null) l,
        ].take(PortyOpening.maxLines).toList();
    if (input.whyMovedLocked) {
      lines = _lockWhyMoved(lines);
    }

    return PortyOpening(
      since: since,
      lines: lines,
      loop: _loop(last, input.loopShown),
      chips: _chips(lines, moves, input),
      quietArgs: {'day': _day(since, input)},
    );
  }

  /// O8: la primera línea de movimiento lleva el texto de Premium.
  static List<OpeningLine> _lockWhyMoved(List<OpeningLine> lines) {
    var done = false;
    return [
      for (final l in lines)
        if (!done && l.kind == OpeningKind.holdingMove)
          () {
            done = true;
            return OpeningLine(
              kind: l.kind,
              textKey: l.textKey,
              args: l.args,
              upsell: OpeningUpsell(
                textKey: 'why_moved_free',
                args: {'ticker': l.args['ticker']!},
                paywallSource: PaywallSource.whyMoved,
              ),
            );
          }()
        else
          l,
    ];
  }

  static List<_Move> _moves(
    EpisodeSnapshot? snapshot,
    PortyOpeningInput input,
  ) {
    if (snapshot == null) return const [];
    final today = {
      for (final h in input.holdings)
        if (h.price > 0) h.ticker.toUpperCase(): h.price,
    };
    final moves = <_Move>[];
    for (final then in snapshot.holdings) {
      final now = today[then.ticker];
      if (now == null || then.price <= 0) continue;
      final change = (now - then.price) / then.price * 100;
      final contribution = then.weightPct * change / 100;
      if (change.abs() < minMovePct &&
          contribution.abs() < minContributionPts) {
        continue;
      }
      moves.add(
        _Move(
          then.ticker,
          contribution,
          OpeningLine(
            kind: OpeningKind.holdingMove,
            textKey: change >= 0 ? 'opening_move_up' : 'opening_move_down',
            args: {
              'ticker': then.ticker,
              'pct': _number(change.abs()),
              'date': DateFormat.MMMd(
                input.language,
              ).format(snapshot.asOf.toLocal()),
              'contrib': _number(contribution, signed: true),
            },
          ),
        ),
      );
    }
    moves.sort((a, b) => b.contribution.abs().compareTo(a.contribution.abs()));
    return moves.take(maxMoves).toList();
  }

  static OpeningLine? _alert(PortyOpeningInput input, DateTime since) {
    final fresh = [
      for (final a in input.triggeredAlerts)
        if (a.triggeredAt.isAfter(since)) a,
    ]..sort((a, b) => b.triggeredAt.compareTo(a.triggeredAt));
    if (fresh.isEmpty) return null;
    return OpeningLine(
      kind: OpeningKind.alertTriggered,
      textKey: 'opening_alert',
      args: {'ticker': fresh.first.ticker, 'condition': fresh.first.condition},
    );
  }

  static OpeningLine? _plan(OpeningPlanDrift? drift) {
    if (drift == null) return null;
    return OpeningLine(
      kind: OpeningKind.planDrift,
      textKey: 'opening_plan_drift',
      args: {
        'ticker': drift.ticker,
        'pct': _number(drift.currentPct),
        'target': _number(drift.targetPct),
        'thr': _number(drift.thresholdPts),
      },
    );
  }

  static OpeningLine? _goal(List<OpeningGoalBehind> goals) {
    if (goals.isEmpty) return null;
    final g = goals.first;
    return OpeningLine(
      kind: OpeningKind.goalBehind,
      textKey: 'opening_goal_behind',
      args: {
        'goal': g.label,
        'done': g.currency.money(g.done),
        'needed': g.currency.money(g.needed),
      },
    );
  }

  /// La fecha ex-dividendo más próxima de una tenencia, de hoy a 7 días.
  /// Plantilla sin "pronto" ni "no te lo pierdas" (B5, compliance).
  static OpeningLine? _exDividend(PortyOpeningInput input) {
    final today = DateTime(input.now.year, input.now.month, input.now.day);
    final limit = today.add(exDividendWindow);
    OpeningExDividend? best;
    for (final e in input.exDividends) {
      final d = DateTime(e.date.year, e.date.month, e.date.day);
      if (d.isBefore(today) || d.isAfter(limit)) continue;
      if (best == null || e.date.isBefore(best.date)) best = e;
    }
    if (best == null) return null;
    return OpeningLine(
      kind: OpeningKind.exDividend,
      textKey: 'div_exdate_line',
      args: {
        'ticker': best.ticker,
        'date': DateFormat.MMMd(input.language).format(best.date),
      },
    );
  }

  static OpeningLine? _messages(int unread) {
    if (unread <= 0) return null;
    return OpeningLine(
      kind: OpeningKind.portyMessages,
      textKey: unread == 1 ? 'opening_inbox_one' : 'opening_inbox',
      args: {'n': '$unread'},
    );
  }

  /// El pendiente más reciente de la última charla, mientras no se haya
  /// mostrado [PortyOpening.maxLoopShows] veces.
  static OpeningLoop? _loop(PortyEpisode? last, Map<String, int> shown) {
    if (last == null) return null;
    for (final loop in last.activeLoops) {
      final candidate = OpeningLoop(
        episodeId: last.id,
        loopId: loop.id,
        text: loop.text,
      );
      if ((shown[candidate.countKey] ?? 0) < PortyOpening.maxLoopShows) {
        return candidate;
      }
    }
    return null;
  }

  /// Un chip por cada línea que lo admite (sin repetir), hasta 2. Los
  /// tickers salen de las tenencias y alertas del usuario, nunca de otro
  /// lado (§5.4). Sin cambios: "qué cambió esta semana" y la cartera.
  static List<NextStep> _chips(
    List<OpeningLine> lines,
    List<_Move> moves,
    PortyOpeningInput input,
  ) {
    final steps = <NextStep>[];
    for (final line in lines) {
      final step = switch (line.kind) {
        OpeningKind.holdingMove =>
          line.upsell != null
              ? null
              : NextSteps.askWhyMoved(line.args['ticker']!),
        OpeningKind.alertTriggered => NextSteps.openAlerts(),
        OpeningKind.planDrift => NextSteps.openAllocation(),
        OpeningKind.goalBehind => _goalChip(input.goalsBehind),
        OpeningKind.exDividend => null,
        OpeningKind.portyMessages => null,
      };
      if (step != null && steps.every((s) => s.labelKey != step.labelKey)) {
        steps.add(step);
      }
    }
    if (lines.isEmpty) {
      return [NextSteps.askWeekChanged(), NextSteps.openPortfolio()];
    }
    return steps.take(PortyOpening.maxChips).toList();
  }

  static NextStep? _goalChip(List<OpeningGoalBehind> goals) =>
      goals.isEmpty
          ? null
          : NextSteps.openGoal(
            goalId: goals.first.goalId,
            goal: goals.first.label,
          );

  /// El día de la semana si fue esta semana; si no, la fecha.
  static String _day(DateTime since, PortyOpeningInput input) {
    final local = since.toLocal();
    return input.now.difference(since) <= weekdayWindow
        ? DateFormat.EEEE(input.language).format(local)
        : DateFormat.MMMd(input.language).format(local);
  }

  /// Un decimal, con el separador de la app; con [signed], "+0.6" / "-0.6".
  static String _number(double value, {bool signed = false}) {
    final f = NumberFormat.decimalPatternDigits(decimalDigits: 1);
    if (!signed) return f.format(value);
    return '${value < 0 ? '-' : '+'}${f.format(value.abs())}';
  }
}

class _Move {
  const _Move(this.ticker, this.contribution, this.line);

  final String ticker;
  final double contribution;
  final OpeningLine line;
}
