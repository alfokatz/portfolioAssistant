import 'dart:convert';

import 'package:portfolio_assistant/config/translate/app_language.dart';
import 'package:portfolio_assistant/features/assistant/models/action_proposal.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_time.dart';
import 'package:portfolio_assistant/features/assistant/catalog/widgets/analysis_widgets.dart';
import 'package:portfolio_assistant/features/assistant/catalog/widgets/buy_plan_widgets.dart';
import 'package:portfolio_assistant/features/assistant/catalog/widgets/savings_plan_widgets.dart';
import 'package:portfolio_assistant/features/assistant/data/user/user_data_cards.dart';
import 'package:portfolio_assistant/features/assistant/data/plan/allocation_plan_card_data.dart';
import 'package:portfolio_assistant/features/assistant/data/plan/buy_plan_builder.dart';
import 'package:portfolio_assistant/features/assistant/data/analysis/company_analysis_data.dart';
import 'package:portfolio_assistant/features/assistant/data/market/etf_holdings_data.dart';
import 'package:portfolio_assistant/features/assistant/data/card_numbers.dart';
import 'package:portfolio_assistant/features/assistant/utils/news_card_items.dart';
import 'package:portfolio_assistant/features/assistant/data/plan/goal_projection_builder.dart';
import 'package:portfolio_assistant/features/assistant/tools/action_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/advice_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/insight_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/practice_tools.dart';
import 'package:portfolio_assistant/features/assistant/utils/analysis_prose_check.dart';
import 'package:portfolio_assistant/features/assistant/utils/assistant_grounding_check.dart';
import 'package:portfolio_assistant/features/assistant/utils/assistant_layout_guard.dart';
import 'package:portfolio_assistant/features/genui_core/services/openai_genui_service.dart';
import 'package:portfolio_assistant/features/genui_core/tool_calling/data_tool.dart';

/// Revisión de la respuesta final de Porty, en dos momentos del turno:
///
/// 1. [check] (`answerCheck` del servicio), sobre la respuesta cruda:
///    - un widget de datos sin la tool que lo respalda → corrección que
///      obliga a llamar la tool ([AssistantGroundingCheck]);
///    - texto del análisis con números que no están en las tools, o con
///      consejo de compra/venta → corrección para reescribir (sin tools);
///    El modelo tiene UNA oportunidad de corregir.
/// 2. [postProcess], sobre la respuesta ya normalizada: guard de layout y,
///    si el modelo no corrigió, se sacan las oraciones problemáticas (y las
///    de la intro que repiten números de la card). Un número inventado nunca
///    llega a la pantalla.
abstract final class AssistantAnswerReview {
  /// Widgets de texto/decoración: su texto no es "una card con números".
  static const _nonData = {'Column', 'Text', 'QaAnswerText', 'QaTipBanner'};

  /// [outletAttribution]: también revisa que los medios que nombra la prosa
  /// salgan de las noticias del turno. Es de la fase 2 del brief diario:
  /// con el interruptor apagado queda en `false` y el chat revisa lo mismo
  /// que antes.
  static AnswerCorrection? check(
    String raw,
    TurnEvidence evidence, {
    bool outletAttribution = true,
  }) {
    final grounding = AssistantGroundingCheck.check(raw, evidence.calls);
    if (grounding != null) return AnswerCorrection(grounding);

    final components = AssistantGroundingCheck.components(raw).toList();
    final stalePlan = _stalePlan(components, evidence);
    if (stalePlan != null) return AnswerCorrection(stalePlan);
    final phantom = _phantomAction(components, evidence);
    if (phantom != null) return AnswerCorrection(phantom);
    final promise = _emptyPromise(components, evidence);
    if (promise != null) return AnswerCorrection(promise);
    final missing = _missingAnalysisTools(components, evidence);
    if (missing != null) return AnswerCorrection(missing);
    final skipped = _analysisNotShown(components, evidence);
    if (skipped != null) {
      return AnswerCorrection(skipped, requiresTools: false);
    }
    final problems = <String>[
      ..._planProseProblems(components, evidence),
      ..._infoListProblems(components, evidence),
      if (outletAttribution)
        for (final outlet in AssistantGroundingCheck.unlistedOutlets(
          components,
          evidence.calls,
          pinnedContext: evidence.pinnedContext,
        ))
          'you attribute something to "$outlet" but no news result of this '
              'conversation lists that outlet: name only outlets that appear '
              'in get_news / compare_sources, or drop the attribution',
    ];
    for (final c in components) {
      if (c['component'] != 'QaCompanyAnalysis') continue;
      final data = CompanyAnalysisData.from(evidence, '${c['ticker'] ?? ''}');
      final backing = data.backingNumbers.toList();
      for (final text in _prose(c)) {
        for (final s in AnalysisProseCheck.sentences(text)) {
          problems.addAll(AnalysisProseCheck.problemsIn(s, backing));
        }
      }
    }
    // La intro que repite los números de la card NO dispara una ronda
    // extra: costaba 2-5 s en ~1 de cada 5 respuestas (medido en evals) y
    // el arreglo es mecánico — [postProcess] saca esas oraciones.
    if (problems.isEmpty) return null;
    final original = _dataTypes(components);
    return AnswerCorrection(
      'Fix your answer text (the data is fine, do not call tools): '
      '${problems.join('; ')}. Every number you write must come from a tool '
      'result of this conversation; no buy/sell advice. Answer again with '
      'the same widgets.',
      requiresTools: false,
      rejectRewrite:
          (rewritten) =>
              !_dataTypes(
                AssistantGroundingCheck.components(rewritten).toList(),
              ).containsAll(original),
    );
  }

  /// Lo que la vista previa del streaming puede tipear de [text] (el texto
  /// a medias de Porty) sin que después lo borre ni lo reescriba ningún
  /// control: las oraciones COMPLETAS del principio sin cifras, sin consejo
  /// ni juicio de valuación, sin "preparé la operación" ni "voy a
  /// revisar". En la primera que no cumple se detiene: el resto lo tipea
  /// la respuesta final, ya controlada (antes, una oración que el control
  /// sacaba se veía tipear y después desaparecía).
  static String previewSafePrefix(String text) {
    var safeEnd = 0;
    var start = 0;
    for (final boundary in _sentenceEnd.allMatches(text)) {
      final sentence = text.substring(start, boundary.end);
      if (!_safeInPreview(sentence)) break;
      safeEnd = boundary.end;
      start = boundary.end;
    }
    return text.substring(0, safeEnd);
  }

  /// Fin de una oración ya completa: puntuación final seguida de espacio, o
  /// un salto de línea (una viñeta sin punto).
  static final _sentenceEnd = RegExp(r'[.!?…](\s+)|\n+');

  static final _digit = RegExp(r'\d');

  static bool _safeInPreview(String sentence) =>
      !_digit.hasMatch(sentence) &&
      !AnalysisProseCheck.hasAdvice(sentence) &&
      !AnalysisProseCheck.hasValuationJudgment(sentence) &&
      !_actionClaim.hasMatch(sentence) &&
      !_promise.hasMatch(sentence);

  /// "Preparé la operación, revisala y confirmala" sin haber llamado a
  /// `propose_*`: no hay ninguna card que revisar (visto en evals: "Compré
  /// 10 acciones de Apple…" respondido solo con texto).
  static String? _phantomAction(
    List<Map<String, dynamic>> components,
    TurnEvidence evidence,
  ) {
    final claims = components.any(
      (c) =>
          c['component'] == 'QaAnswerText' &&
          c['text'] is String &&
          _actionClaim.hasMatch(c['text'] as String),
    );
    if (!claims) return null;
    final proposed = evidence.turnCalls.any(
      (call) =>
          ActionTools.proposalTools.contains(call.name) ||
          call.name == PracticeTools.proposeOrder,
    );
    if (proposed) return null;
    return 'You said you prepared an operation, but you did not call '
        'propose_buy / propose_sell / propose_delete_position / '
        'propose_price_alert. Call it now '
        'with what the user reported (or ask for what is missing, without '
        'saying you prepared anything).';
  }

  /// "Voy a revisar tu plan para ver…" sin haber llamado ninguna tool en el
  /// turno: prometió y no hizo (visto en evals con "¿cuántas consultas me
  /// quedan?"). Se le pide que lo consulte ahora.
  static String? _emptyPromise(
    List<Map<String, dynamic>> components,
    TurnEvidence evidence,
  ) {
    if (evidence.turnCalls.isNotEmpty) return null;
    final promises = components.any(
      (c) =>
          c['component'] == 'QaAnswerText' &&
          c['text'] is String &&
          _promise.hasMatch(c['text'] as String),
    );
    if (!promises) return null;
    return 'You said you would check something but called no tool. Call the '
        'tool that has it now (get_app_settings, get_portfolio_details, '
        'get_watchlist…) and answer with the data.';
  }

  static final _promise = RegExp(
    r'\b(voy a|d[eé]jame|ahora)\s+(revisar|consultar|fijarme|mirar|buscar|'
    r'chequear|ver)\b'
    r"|\b(let\s+me|i'll|i\s+will|i'm\s+going\s+to|i\s+am\s+going\s+to)\s+"
    r'(check|look\s+(it\s+)?up|look\s+into|look\s+at|search|review|find\s+out|pull\s+up)\b',
    caseSensitive: false,
  );

  static final _actionClaim = RegExp(
    r'prepar[eé]\s+(la|una|tu)\s+(operaci[oó]n|compra|venta|alerta)|'
    r'revisal[ao]\s+y\s+confirmal[ao]|'
    r"\bi(?:'ve|\s+have)?\s+prepared\s+(the|a|an|your)\s+(operation|order|purchase|buy|sale|sell|alert|trade)|"
    r'review\s+(it\s+)?and\s+confirm',
    caseSensitive: false,
  );

  /// Un plan de un turno anterior: el modelo reusó el `plan_id` de la meta
  /// de antes en vez de calcular la que el usuario acaba de pedir (visto:
  /// "100 mil en 10 años para una casa" mostró el plan de jubilación). El
  /// plan es un cálculo local, sin costo: se rehace siempre.
  static String? _stalePlan(
    List<Map<String, dynamic>> components,
    TurnEvidence evidence,
  ) {
    for (final c in components) {
      if (c['component'] == 'QaBuyPlan') {
        final fresh = evidence.turnCalls.any(
          (call) =>
              call.status == 'ok' &&
              call.result[BuyPlanBuilder.buyPlanIdKey] == c['buyPlanId'],
        );
        if (!fresh) {
          return 'QaBuyPlan must show a buy plan computed in THIS turn. Call '
              'get_monthly_buy_plan now, then answer again with its '
              'buy_plan_id.';
        }
        continue;
      }
      if (c['component'] != 'QaSavingsPlan') continue;
      final fresh = evidence.turnCalls.any(
        (call) =>
            SavingsPlanCardData.toolNames.contains(call.name) &&
            call.status == 'ok' &&
            call.result[GoalProjectionBuilder.planIdKey] == c['planId'],
      );
      if (!fresh) {
        return 'QaSavingsPlan must show a plan computed in THIS turn. Call '
            'get_goal_projection now with the goal of the user\'s LAST '
            'message, then answer again with its plan_id.';
      }
    }
    return null;
  }

  /// Todos los números de los resultados de las tools a la vista y del
  /// brief: el respaldo de la card genérica `QaInfoList`.
  static List<double> _evidenceNumbers(TurnEvidence evidence) => [
    for (final call in evidence.calls)
      for (final n in AnalysisProseCheck.numbersIn(jsonEncode(call.result)))
        n.value,
    if (evidence.pinnedContext case final brief?)
      for (final n in AnalysisProseCheck.numbersIn(brief)) n.value,
  ];

  static const _infoListFields = ['title', 'detail', 'value'];

  /// Cada número de una `QaInfoList` tiene que estar en lo que trajeron las
  /// tools (la card la llena el modelo).
  static Iterable<String> _infoListProblems(
    List<Map<String, dynamic>> components,
    TurnEvidence evidence,
  ) sync* {
    final lists = components.where((c) => c['component'] == 'QaInfoList');
    if (lists.isEmpty) return;
    final backing = _evidenceNumbers(evidence);
    for (final c in lists) {
      for (final r in (c['rows'] as List? ?? const [])) {
        if (r is! Map) continue;
        for (final f in _infoListFields) {
          final v = r[f];
          if (v is! String) continue;
          final unbacked = [
            for (final n in AnalysisProseCheck.numbersIn(v))
              if (!AnalysisProseCheck.isBacked(n, backing)) n.value,
          ];
          if (unbacked.isNotEmpty) {
            yield 'QaInfoList row "${r['title']}" has numbers not in the tool '
                'results ($unbacked)';
          }
        }
      }
    }
  }

  /// Los números del texto que acompaña al plan: tienen que salir del
  /// cálculo (Porty explica el plan con sus números, pero no inventa).
  static Iterable<String> _planProseProblems(
    List<Map<String, dynamic>> components,
    TurnEvidence evidence,
  ) sync* {
    final backing = _planBacking(components, evidence);
    if (backing == null) return;
    for (final c in components) {
      if (c['component'] != 'QaAnswerText' || c['text'] is! String) continue;
      for (final s in AnalysisProseCheck.sentences(c['text'] as String)) {
        yield* AnalysisProseCheck.problemsIn(s, backing);
      }
    }
  }

  static List<double>? _planBacking(
    List<Map<String, dynamic>> components,
    TurnEvidence evidence,
  ) {
    List<double>? out;
    for (final c in components) {
      if (c['component'] == 'QaSavingsPlan') {
        final d = SavingsPlanCardData.from(evidence.calls, '${c['planId']}');
        if (d != null) (out ??= []).addAll(d.backingNumbers);
      } else if (c['component'] == 'QaBuyPlan') {
        final d = BuyPlanCardData.from(evidence.calls, '${c['buyPlanId']}');
        if (d != null) (out ??= []).addAll(d.backingNumbers);
        // El plan recalculado que trae la compra también se puede citar.
        for (final call in evidence.calls) {
          if (call.result[BuyPlanBuilder.buyPlanIdKey] != c['buyPlanId']) {
            continue;
          }
          final p = SavingsPlanCardData.fromToolResult(call.result);
          if (p != null) (out ??= []).addAll(p.backingNumbers);
        }
      }
    }
    return out;
  }

  /// La app ya dibuja una tarjeta propia debajo de la respuesta (fondos,
  /// dividendos, rendimiento, simulación): una `QaInfoList` con esos mismos
  /// números la repite, peor presentada. La guía de la tool lo pide y el
  /// modelo a veces la arma igual, así que se saca acá. Queda si trae algún
  /// número de otra tool (pidió también sus alertas) o si no hay frase.
  static bool _dropRepeatedInfoList(
    List<Map<String, dynamic>> components,
    TurnEvidence evidence,
  ) {
    if (!components.any((c) => c['component'] == 'QaInfoList')) return false;
    final ownCard = [
      for (final call in evidence.turnCalls)
        if (InsightTools.names.contains(call.name) && call.status == 'ok')
          for (final n in AnalysisProseCheck.numbersIn(jsonEncode(call.result)))
            n.value,
    ];
    if (ownCard.isEmpty) return false;
    final hasText = components.any(
      (c) =>
          c['component'] == 'QaAnswerText' && '${c['text'] ?? ''}'.trim() != '',
    );
    if (!hasText) return false;
    final repeated = <Object?>{
      for (final c in components)
        if (c['component'] == 'QaInfoList' && _repeats(c, ownCard)) c['id'],
    };
    if (repeated.isEmpty) return false;
    components.removeWhere((c) => repeated.contains(c['id']));
    for (final c in components) {
      if (c['children'] case final List children) {
        c['children'] = [
          for (final id in children)
            if (!repeated.contains(id)) id,
        ];
      }
    }
    return true;
  }

  static bool _repeats(Map<String, dynamic> list, List<double> backing) {
    final numbers = [
      for (final r in (list['rows'] as List? ?? const []))
        if (r is Map)
          for (final f in _infoListFields)
            if (r[f] case final String text)
              ...AnalysisProseCheck.numbersIn(text),
    ];
    return numbers.isNotEmpty &&
        numbers.every((n) => AnalysisProseCheck.isBacked(n, backing));
  }

  static String postProcess(String normalized, TurnEvidence evidence) {
    final guarded = AssistantLayoutGuard.enforce(normalized);
    return [
      for (final line in guarded.split('\n')) _sanitizeLine(line, evidence),
    ].join('\n');
  }

  static String _sanitizeLine(String line, TurnEvidence evidence) {
    if (line.trim().isEmpty) return line;
    Map<String, dynamic> message;
    try {
      final decoded = jsonDecode(line);
      if (decoded is! Map<String, dynamic>) return line;
      message = decoded;
    } catch (_) {
      return line;
    }
    final update = message['updateComponents'];
    final list = update is Map ? update['components'] : null;
    if (list is! List) return line;
    final components = list.whereType<Map<String, dynamic>>().toList();
    var changed = _dropRepeatedInfoList(components, evidence);
    if (changed) {
      (update as Map)['components'] = components;
    }

    // Cards de datos: el modelo elige qué mostrar y los números se ponen
    // acá desde las tools o el PORTFOLIO_BRIEF (ver `CardNumbers`). Quedan
    // escritos en el componente: la card no depende de que la evidencia
    // siga en memoria, y todo lo que lee el componente (chequeos de abajo,
    // tono de Porty) ve los números.
    for (final c in components) {
      if (!CardNumbers.components.contains(c['component'])) continue;
      final filled = CardNumbers.fill(c, evidence);
      if (jsonEncode(filled) == jsonEncode(c)) continue;
      c
        ..clear()
        ..addAll(filled);
      changed = true;
    }

    // Si el modelo no corrigió la card genérica: afuera las filas con
    // números sin respaldo.
    if (components.any((c) => c['component'] == 'QaInfoList')) {
      final backing = _evidenceNumbers(evidence);
      for (final c in components) {
        if (c['component'] != 'QaInfoList') continue;
        final rows = c['rows'];
        if (rows is! List) continue;
        final kept = [
          for (final r in rows)
            if (r is Map &&
                _infoListFields.every(
                  (f) =>
                      r[f] is! String ||
                      AnalysisProseCheck.numbersIn(
                        r[f] as String,
                      ).every((n) => AnalysisProseCheck.isBacked(n, backing)),
                ))
              r,
        ];
        if (kept.length != rows.length) {
          c['rows'] = kept;
          changed = true;
        }
      }
    }

    for (final c in components) {
      if (c['component'] != 'QaCompanyAnalysis') continue;
      final data = CompanyAnalysisData.from(evidence, '${c['ticker'] ?? ''}');
      final backing = data.backingNumbers.toList();
      String clean(Object? v) =>
          v is String ? AnalysisProseCheck.clean(v, backing) : '';
      for (final field in const ['summary', 'newsTake']) {
        if (c[field] is String) {
          final cleaned = clean(c[field]);
          if (cleaned != c[field]) {
            c[field] = cleaned;
            changed = true;
          }
        }
      }
      final points = c['keyPoints'];
      if (points is List) {
        final kept = [
          for (final p in points)
            if (p is Map && clean(p['text']).isNotEmpty)
              {...p, 'text': clean(p['text'])},
        ];
        if (kept.length != points.length ||
            jsonEncode(kept) != jsonEncode(points)) {
          c['keyPoints'] = kept;
          changed = true;
        }
      }
      final metrics = c['metrics'];
      if (metrics is List) {
        final cleaned = [
          for (final m in metrics)
            if (m is Map) {...m, 'explanation': clean(m['explanation'])},
        ];
        if (jsonEncode(cleaned) != jsonEncode(metrics)) {
          c['metrics'] = cleaned;
          changed = true;
        }
      }
    }

    // El layout pide siempre una frase de intro; si al reescribir el modelo
    // la omitió, va una neutra (sin números) delante de la card.
    final analysis = components.where(
      (c) => c['component'] == 'QaCompanyAnalysis',
    );
    final root = components.where((c) => c['id'] == 'root').firstOrNull;
    if (analysis.isNotEmpty &&
        root != null &&
        root['children'] is List &&
        !components.any((c) => c['component'] == 'QaAnswerText')) {
      const id = 'analysisIntro';
      list.add({
        'id': id,
        'component': 'QaAnswerText',
        'text': _describe(analysis.first, _languageOf(analysis.first)),
      });
      root['children'] = [id, ...(root['children'] as List)];
      changed = true;
    }

    if (_withGoldTeaser(list, components, root, evidence)) {
      changed = true;
    }

    if (_withBrokerLink(list, components, root, evidence)) {
      changed = true;
    }

    if (_withNewsCard(list, components, root, evidence)) {
      changed = true;
    }

    if (_goalStatusInsteadOfPlan(list, components, root, evidence)) {
      changed = true;
      components
        ..clear()
        ..addAll(list.whereType<Map<String, dynamic>>());
    } else if (_withPlanCard(list, components, root, evidence)) {
      changed = true;
      components
        ..clear()
        ..addAll(list.whereType<Map<String, dynamic>>());
    }

    final planBacking = _planBacking(components, evidence);
    if (planBacking != null) {
      for (final c in components) {
        if (c['component'] != 'QaAnswerText' || c['text'] is! String) continue;
        final text = c['text'] as String;
        final cleaned = AnalysisProseCheck.clean(text, planBacking);
        final next =
            cleaned.isNotEmpty
                ? cleaned
                : _fallbackIntro(components, AppLanguage.detect(text));
        if (next != text) {
          c['text'] = next;
          changed = true;
        }
      }
    }

    // Desde una noticia, la frase con el peso en la cartera ES la respuesta
    // ("NVDA es el 50 % de tu cartera"): no se saca por repetir la card.
    final newsItem = _asksAboutNewsItem(evidence);
    if (newsItem && _dropUnmentionedNews(list, components, root, evidence)) {
      changed = true;
      components
        ..clear()
        ..addAll(list.whereType<Map<String, dynamic>>());
    }
    final widgetNumbers = newsItem ? null : _widgetNumbers(components, evidence);
    if (widgetNumbers != null) {
      // Con cards que listan muchos valores, citar UNO señala el que importa
      // ("NVDA es el 50 % de tu cartera" sobre la barra de concentración): es
      // la respuesta, no una repetición. Dos o más ya es recitar la card.
      final allowed = _onlyListCards(components) ? 1 : 0;
      for (final c in components) {
        if (c['component'] != 'QaAnswerText' || c['text'] is! String) continue;
        final text = c['text'] as String;
        final kept = AnalysisProseCheck.keepSentences(
          text,
          (s) =>
              AnalysisProseCheck.repeatedNumbers(s, widgetNumbers) <= allowed,
        );
        final next =
            kept.isNotEmpty
                ? kept
                : _fallbackIntro(components, AppLanguage.detect(text));
        if (next != text) {
          c['text'] = next;
          changed = true;
        }
      }
    }
    // Una propuesta lista del turno (propose_* ok) sin su card en la
    // respuesta: la app la agrega. El usuario nunca se queda sin la card
    // de algo que Porty preparó (visto en evals: "preparé…" sin la card).
    if (_appendMissingProposals(list, components, evidence)) changed = true;
    return changed ? jsonEncode(message) : line;
  }

  /// Agrega a [list] (y a los hijos de la raíz) un `QaActionProposal` por
  /// cada propuesta `ok` de este turno que no está en [components].
  /// `true` si agregó alguna.
  static bool _appendMissingProposals(
    List<dynamic> list,
    List<Map<String, dynamic>> components,
    TurnEvidence evidence,
  ) {
    final root = components.where((c) => c['id'] == 'root').firstOrNull;
    final children = root?['children'];
    if (root == null || children is! List) return false;
    final shownIds = {
      for (final c in components)
        if (c['component'] == 'QaActionProposal') '${c['proposalId']}',
    };
    final ready = [
      for (final call in evidence.turnCalls)
        if (ActionTools.proposalTools.contains(call.name) &&
            call.status == 'ok' &&
            call.result[ActionProposal.toolResultIdKey] is String)
          call,
    ];
    // La misma propuesta repetida en el turno (misma tool y args, visto en
    // evals) cuenta una vez: si ya se ve una, no se agrega la otra.
    String keyOf(ToolCallRecord c) => '${c.name}${jsonEncode(c.args)}';
    final shownKeys = {
      for (final c in ready)
        if (shownIds.contains(c.result[ActionProposal.toolResultIdKey]))
          keyOf(c),
    };
    var added = false;
    for (final call in ready) {
      if (!shownKeys.add(keyOf(call))) continue;
      final id = call.result[ActionProposal.toolResultIdKey] as String;
      final componentId = 'proposal_$id';
      list.add({
        'id': componentId,
        'component': 'QaActionProposal',
        'proposalId': id,
      });
      children.add(componentId);
      added = true;
    }
    return added;
  }

  /// El último resultado de ESTE turno con un plan completo para mostrar.
  static ToolCallRecord? _turnPlan(TurnEvidence evidence) {
    for (final call in evidence.turnCalls.reversed) {
      if (!SavingsPlanCardData.toolNames.contains(call.name)) continue;
      if (call.status != 'ok' || call.result['has_complete_goal'] != true) {
        continue;
      }
      if (SavingsPlanCardData.fromToolResult(call.result) == null) continue;
      return call;
    }
    return null;
  }

  /// Lo que cambia un plan en get_goal_projection: sin ninguno de estos,
  /// una llamada con `goal_id` solo rehízo el plan de una meta guardada tal
  /// como estaba.
  static const _planChanges = {
    'target_amount',
    'target_date',
    'goal_label',
    'base_plan_id',
    'is_retirement',
    'goal_type',
    'monthly_contribution',
    'current_savings',
    'desired_monthly_income',
    'income_strategy',
    'risk',
  };

  /// "¿Cómo va mi meta Viaje a Japón?" se responde con la meta como está
  /// hoy (`QaGoalStatus`), no con un plan nuevo. Si el modelo igual rehízo
  /// el plan de una meta guardada sin cambiarle nada, la card del plan (con
  /// "Confirmar y actualizar meta", que nadie pidió) se reemplaza por la del
  /// estado de la meta. Visto: contestaba con el plan inicial desde 0 $ y
  /// lo proponía de nuevo.
  static bool _goalStatusInsteadOfPlan(
    List list,
    List<Map<String, dynamic>> components,
    Map<String, dynamic>? root,
    TurnEvidence evidence,
  ) {
    final call = _turnPlan(evidence);
    if (call == null || root == null || root['children'] is! List) {
      return false;
    }
    final goalId = '${call.args['goal_id'] ?? ''}'.trim();
    if (goalId.isEmpty ||
        call.args.keys.any(
          (k) => _planChanges.contains(k) && call.args[k] != null,
        )) {
      return false;
    }
    final active = call.result['active_goal'];
    final label = active is Map ? '${active['label'] ?? ''}'.trim() : '';
    if (label.isEmpty) return false;

    const id = 'goalStatus';
    final plans = {
      for (final c in components)
        if (c['component'] == 'QaSavingsPlan' || c['component'] == 'QaBuyPlan')
          c['id'],
    };
    final hasStatus = components.any((c) => c['component'] == 'QaGoalStatus');
    if (plans.isEmpty && hasStatus) return false;
    list.removeWhere((c) => c is Map && plans.contains(c['id']));
    final children = [
      for (final child in root['children'] as List)
        if (!plans.contains(child)) child,
    ];
    if (!hasStatus) {
      list.add({'id': id, 'component': 'QaGoalStatus', 'goal': label});
      final introAt = children.lastIndexWhere(
        (child) => components.any(
          (c) => c['id'] == child && c['component'] == 'QaAnswerText',
        ),
      );
      children.insert(introAt < 0 ? 0 : introAt + 1, id);
    }
    root['children'] = children;
    return true;
  }

  /// Si en ESTE turno se calculó un plan completo, la respuesta lo muestra
  /// en su card (con el botón para confirmar y crear la meta). Visto: "un
  /// auto de 25 mil en 3 años" contestado solo con texto — sin el desglose
  /// ni forma de crear la meta. Si el modelo puso la card con un `planId`
  /// que no existe, se corrige al del plan del turno; si no la puso, va
  /// después del texto.
  static bool _withPlanCard(
    List list,
    List<Map<String, dynamic>> components,
    Map<String, dynamic>? root,
    TurnEvidence evidence,
  ) {
    final call = _turnPlan(evidence);
    if (call == null || root == null || root['children'] is! List) {
      return false;
    }
    final planId = call.result[GoalProjectionBuilder.planIdKey];
    final buyPlanId = call.result[BuyPlanBuilder.buyPlanIdKey];
    var changed = false;
    var shown = false;
    for (final c in components) {
      if (c['component'] == 'QaBuyPlan') {
        shown = true;
      } else if (c['component'] == 'QaSavingsPlan') {
        shown = true;
        if (SavingsPlanCardData.from(evidence.calls, '${c['planId']}') ==
            null) {
          c['planId'] = planId;
          changed = true;
        }
      }
    }
    if (shown) return changed;

    final buy =
        call.name == GetMonthlyBuyPlanTool.toolName && buyPlanId != null;
    final id = buy ? 'buyPlanCard' : 'planCard';
    list.add(
      buy
          ? {'id': id, 'component': 'QaBuyPlan', 'buyPlanId': buyPlanId}
          : {
            'id': id,
            'component': 'QaSavingsPlan',
            'planId': planId,
            'focus': SavingsPlanFocus.savings.key,
          },
    );
    final children = List.of(root['children'] as List);
    final introAt = children.lastIndexWhere(
      (child) => components.any(
        (c) => c['id'] == child && c['component'] == 'QaAnswerText',
      ),
    );
    children.insert(introAt < 0 ? 0 : introAt + 1, id);
    root['children'] = children;
    return true;
  }

  /// Si en ESTE turno get_news trajo titulares y la respuesta no los
  /// muestra, agrega un `QaNewsSummary` armado con esos titulares (título,
  /// url, medio y fecha tal cual vinieron, nunca escritos por el modelo).
  /// Visto: "¿qué noticias hay de AMZN?" contestado solo con texto. Va
  /// cuando la respuesta no tiene un widget de datos, o cuando el principal
  /// es de precio ("por qué se movió": precio + noticias, la composición
  /// que permite el layout).
  static bool _withNewsCard(
    List list,
    List<Map<String, dynamic>> components,
    Map<String, dynamic>? root,
    TurnEvidence evidence,
  ) {
    if (root == null || root['children'] is! List) return false;
    if (components.any((c) => c['component'] == 'QaNewsSummary')) return false;
    // "¿Cómo me afecta?" desde una noticia: la respuesta es sobre ESA nota y
    // el modelo muestra otras solo si dice qué aportan (guía de
    // screen_context.news). Agregarlas acá dejaba notas que el texto nunca
    // nombra.
    if (_asksAboutNewsItem(evidence)) return false;
    final data = [
      for (final c in components)
        if (!_nonData.contains(c['component'])) c['component'],
    ];
    if (data.isNotEmpty && !_priceWidgets.contains(data.first)) return false;

    final call = evidence.turnCalls.lastWhere(
      (c) => c.name == 'get_news' && c.status == 'ok',
      orElse: () => const ToolCallRecord(name: '', args: {}, result: {}),
    );
    final news = NewsCardItems.of(
      call.result,
      tickers: [
        for (final t in (call.args['tickers'] as List? ?? const [])) '$t',
      ],
    );
    if (news.isEmpty) return false;
    final asOf = DateTime.tryParse('${call.result['as_of'] ?? ''}');
    final tickers = {for (final n in news) n.ticker}..remove('');

    const id = 'newsCard';
    list.add({
      'id': id,
      'component': 'QaNewsSummary',
      'ticker': tickers.length == 1 ? tickers.first : tickers.join(', '),
      'items': NewsCardItems.toItems(
        news,
        dateLabel: (published) => QaTime.ago(published, now: asOf),
        withTicker: tickers.length > 1,
      ),
    });
    // Después del widget de precio si lo hay; si no, después del texto.
    final children = List.of(root['children'] as List);
    final after = children.lastIndexWhere(
      (child) => components.any(
        (c) =>
            c['id'] == child &&
            (_priceWidgets.contains(c['component']) ||
                c['component'] == 'QaAnswerText'),
      ),
    );
    children.insert(after < 0 ? 0 : after + 1, id);
    root['children'] = children;
    return true;
  }

  /// Desde una noticia, una card de noticias que el texto no nombra (ningún
  /// medio de las notas de get_news aparece en el texto) se saca: eran
  /// notas que Porty mostraba sin decir para qué. `true` si sacó alguna.
  static bool _dropUnmentionedNews(
    List<dynamic> list,
    List<Map<String, dynamic>> components,
    Map<String, dynamic>? root,
    TurnEvidence evidence,
  ) {
    final cards = [
      for (final c in components)
        if (c['component'] == 'QaNewsSummary' && c['id'] is String) c,
    ];
    if (cards.isEmpty || root == null || root['children'] is! List) {
      return false;
    }
    final text = [
      for (final c in components)
        if (c['component'] == 'QaAnswerText' && c['text'] is String)
          c['text'] as String,
    ].join(' ').toLowerCase();
    final outlets = <String>{
      for (final call in evidence.turnCalls)
        if (call.name == 'get_news' && call.result['news'] is List)
          for (final n in call.result['news'] as List)
            if (n is Map && n['source'] is String)
              (n['source'] as String).trim().toLowerCase(),
    }..remove('');
    if (outlets.any(text.contains)) return false;
    final ids = {for (final c in cards) c['id']};
    root['children'] = [
      for (final id in root['children'] as List)
        if (!ids.contains(id)) id,
    ];
    list.removeWhere((c) => c is Map && ids.contains(c['id']));
    return true;
  }

  /// Cards que muestran una lista de valores (pesos, posiciones, métricas):
  /// la frase puede nombrar uno para señalar el que responde la pregunta.
  /// Las de un dato principal (precio, cambio del período) no están: ahí el
  /// número ya es lo primero que se ve.
  static const _listCards = {
    'QaConcentrationBar',
    'QaPositionList',
    'QaPositionsSnapshot',
    'QaClosedPositionList',
    'QaTopMovers',
    'QaFundamentals',
    'QaMetricStrip',
    'QaPnLBreakdown',
    'QaBudgetSplit',
    'QaEtfHoldings',
    'QaWatchlist',
    'QaComparisonRow',
    'QaEarningsCalendar',
    'QaInfoList',
  };

  /// Todas las cards de datos de la respuesta son de [_listCards].
  static bool _onlyListCards(List<Map<String, dynamic>> components) {
    final data = [
      for (final c in components)
        if (!_nonData.contains(c['component'])) c['component'],
    ];
    return data.isNotEmpty && data.every(_listCards.contains);
  }

  /// La pregunta de este turno se hizo desde una noticia
  /// (`screen_context.screen == news_item` con `turns_ago` 0).
  static bool _asksAboutNewsItem(TurnEvidence evidence) =>
      _newsItemNow.hasMatch(evidence.pinnedContext ?? '');

  static final _newsItemNow = RegExp(
    r'"screen_context":\{"screen":"news_item".*?"turns_ago":0[,}]',
  );

  static const _priceWidgets = {
    'QaPriceChart',
    'QaTickerMove',
    'QaTickerSnapshot',
    'QaPeriodChange',
  };

  static const _goldSources = {'get_fundamentals', 'get_earnings', 'get_news'};

  static const _sellTools = {'propose_sell', 'propose_delete_position'};

  /// Si en ESTE turno quiso vender o borrar algo que vino de un bróker
  /// (`managed_by_broker`), agrega "Abrir en eToro ↗" (`QaBrokerLink`)
  /// después del texto: Porty no opera, pero lo lleva adonde sí. Uno solo.
  static bool _withBrokerLink(
    List list,
    List<Map<String, dynamic>> components,
    Map<String, dynamic>? root,
    TurnEvidence evidence,
  ) {
    if (root == null || root['children'] is! List) return false;
    if (components.any((c) => c['component'] == 'QaBrokerLink')) return false;
    Map<String, String>? link;
    for (final call in evidence.turnCalls) {
      if (!_sellTools.contains(call.name)) continue;
      final broker = call.result['broker'];
      final ticker = call.args['ticker'];
      if (call.result['reason'] == 'managed_by_broker' &&
          broker is String &&
          ticker is String &&
          ticker.trim().isNotEmpty) {
        link = {'ticker': ticker.trim().toUpperCase(), 'broker': broker};
        break;
      }
    }
    if (link == null) return false;
    const id = 'brokerLink';
    list.add({'id': id, 'component': 'QaBrokerLink', ...link});
    final children = List.of(root['children'] as List);
    final introAt = children.indexWhere(
      (child) => components.any(
        (c) => c['id'] == child && c['component'] == 'QaAnswerText',
      ),
    );
    children.insert(introAt < 0 ? 0 : introAt + 1, id);
    root['children'] = children;
    return true;
  }

  /// Si en ESTE turno una fuente de Gold vino `locked` y la respuesta quedó
  /// en solo texto, agrega un `QaGoldTeaser` después del texto: lo bloqueado
  /// se ve (y se toca para abrir el paywall) en vez de desaparecer detrás de
  /// un "no está incluido en tu plan". Uno solo por respuesta.
  static bool _withGoldTeaser(
    List list,
    List<Map<String, dynamic>> components,
    Map<String, dynamic>? root,
    TurnEvidence evidence,
  ) {
    if (root == null || root['children'] is! List) return false;
    if (components.any((c) => !_nonData.contains(c['component']))) {
      return false;
    }
    String? ticker;
    for (final call in evidence.turnCalls) {
      if (!_goldSources.contains(call.name) || call.status != 'locked')
        continue;
      final tickers = call.args['tickers'];
      if (tickers is List && tickers.isNotEmpty) {
        ticker = '${tickers.first}'.toUpperCase();
        break;
      }
    }
    if (ticker == null) return false;
    const id = 'goldTeaser';
    list.add({'id': id, 'component': 'QaGoldTeaser', 'ticker': ticker});
    final children = List.of(root['children'] as List);
    final introAt = children.indexWhere(
      (child) => components.any(
        (c) => c['id'] == child && c['component'] == 'QaAnswerText',
      ),
    );
    children.insert(introAt < 0 ? 0 : introAt + 1, id);
    root['children'] = children;
    return true;
  }

  /// Las 4 fuentes del análisis. Un resultado locked/empty/failed cuenta
  /// como consultado (la card muestra el aviso u omite la sección); lo que
  /// no se puede es armar el análisis sin haberla pedido.
  static const analysisTools = [
    'get_quote',
    'get_fundamentals',
    'get_earnings',
    'get_news',
  ];

  static Set<Object?> _dataTypes(List<Map<String, dynamic>> components) => {
    for (final c in components)
      if (!_nonData.contains(c['component'])) c['component'],
  };

  static String? _missingAnalysisTools(
    List<Map<String, dynamic>> components,
    TurnEvidence evidence,
  ) {
    for (final c in components) {
      if (c['component'] != 'QaCompanyAnalysis') continue;
      final ticker = '${c['ticker'] ?? ''}'.toUpperCase();
      final missing = [
        for (final tool in analysisTools)
          if (!evidence.calls.any(
            (call) =>
                call.name == tool &&
                (call.args['tickers'] as List? ?? const []).any(
                  (x) => '$x'.toUpperCase() == ticker,
                ),
          ))
            tool,
      ];
      if (missing.isEmpty) continue;
      return 'QaCompanyAnalysis ($ticker) needs every source: call '
          '${missing.join(', ')} for $ticker now, in ONE parallel round, then '
          'answer again with the same widget.';
    }
    return null;
  }

  /// El modelo pidió en ESTE turno las 4 fuentes del análisis para un mismo
  /// ticker (ninguna otra pregunta lo hace) pero respondió con otra card.
  /// Pasa sobre todo cuando parte viene locked (Premium): cae a un gráfico
  /// de precio. Se infiere del comportamiento, no de palabras de la pregunta.
  static String? _analysisNotShown(
    List<Map<String, dynamic>> components,
    TurnEvidence evidence,
  ) {
    if (components.any((c) => c['component'] == 'QaCompanyAnalysis')) {
      return null;
    }
    Set<String> tickersOf(String tool) => {
      for (final call in evidence.turnCalls)
        if (call.name == tool)
          for (final t in (call.args['tickers'] as List? ?? const []))
            '$t'.toUpperCase(),
    };
    final common = analysisTools
        .map(tickersOf)
        .reduce((a, b) => a.intersection(b));
    if (common.length != 1) return null;
    final ticker = common.single;
    return 'You fetched all four analysis sources for $ticker: this is '
        '[W:ANALYSIS]. Answer with QaCompanyAnalysis for $ticker (the card '
        'marks locked sources itself), not another widget.';
  }

  /// Si se sacaron todas las oraciones de la intro: una que explica qué
  /// muestra la card de abajo y cómo leerla, sin datos. Nunca un "esto es
  /// lo que encontré" vacío.
  static String _fallbackIntro(
    List<Map<String, dynamic>> components,
    String language,
  ) {
    for (final c in components) {
      if (_nonData.contains(c['component'])) continue;
      final intro = _describe(c, language);
      if (intro != null) return intro;
    }
    return language == 'en'
        ? 'Here are the details below.'
        : 'Te dejo el detalle abajo.';
  }

  /// El idioma de una card por el texto que escribió el modelo en ella (o
  /// el de la app si no escribió nada).
  static String _languageOf(Map<String, dynamic> c) =>
      AppLanguage.detect(_prose(c).join(' '));

  static String? _describe(Map<String, dynamic> c, String language) {
    final en = language == 'en';
    String t(String es, String english) => en ? english : es;
    final rawTicker = c['ticker'];
    final ticker =
        rawTicker is String && rawTicker.trim().isNotEmpty
            ? rawTicker.trim().toUpperCase()
            : null;
    final of = ticker ?? t('la acción', 'the stock');
    return switch (c['component']) {
      'QaCompanyAnalysis' => t(
        'Este es el análisis de $of.',
        'Here is the analysis of $of.',
      ),
      'QaTickerSnapshot' => t(
        'Este es el precio actual de $of y cómo se movió en el día, la semana '
            'y el mes.',
        "Here is $of's current price and how it moved over the day, the "
            'week and the month.',
      ),
      'QaTickerMove' => t(
        'Así se movió el precio de $of en el período que pediste, del '
            'inicio al cierre.',
        "This is how $of's price moved over the period you asked about, "
            'from start to close.',
      ),
      'QaPriceChart' => t(
        'Este es el gráfico de precio de $of; podés cambiar el período '
            'desde el mismo gráfico.',
        "Here is $of's price chart; you can change the period right on the "
            'chart.',
      ),
      'QaCompareChart' => t(
        'Este gráfico compara cuánto subió o bajó cada una desde el inicio '
            'del período, en porcentaje.',
        'This chart compares how much each one rose or fell since the start '
            'of the period, in percent.',
      ),
      'QaMetricStrip' => t(
        'Comparé lado a lado cómo se movió el precio de cada una en el '
            'período.',
        'I compared side by side how the price of each one moved over the '
            'period.',
      ),
      'QaComparisonRow' => t(
        'Comparé ${c['leftTicker'] ?? 'las dos'} y '
            '${c['rightTicker'] ?? 'la otra'} lado a lado; se resalta la '
            'mayor.',
        'I compared ${c['leftTicker'] ?? 'both'} and '
            '${c['rightTicker'] ?? 'the other'} side by side; the larger one '
            'is highlighted.',
      ),
      'QaPositionsSnapshot' => t(
        'Esta es la foto actual de tus posiciones: cuánto valen hoy y cuánto '
            'ganaste o perdiste desde la compra.',
        'Here is a snapshot of your holdings: what they are worth today and '
            'how much you gained or lost since you bought them.',
      ),
      'QaPeriodChange' => t(
        'Así cambió el valor de tu portfolio en el período que pediste.',
        'This is how the value of your portfolio changed over the period you '
            'asked about.',
      ),
      'QaTopMovers' => t(
        'Comparé tus posiciones: a la izquierda la que mejor le fue y a la '
            'derecha la que peor.',
        'I compared your holdings: the best performer on the left and the '
            'worst on the right.',
      ),
      'QaConcentrationBar' => t(
        'Esto muestra qué parte de tu portfolio ocupa cada acción, de mayor '
            'a menor.',
        'This shows how much of your portfolio each stock takes up, from '
            'largest to smallest.',
      ),
      'QaPnLBreakdown' => t(
        'Este desglose va de lo que invertiste a lo que vale hoy, y el '
            'resultado entre ambos.',
        'This breakdown goes from what you invested to what it is worth '
            'today, and the result in between.',
      ),
      'QaPositionList' => t(
        'Estas son tus posiciones, ordenadas por cuánto pesan en tu '
            'portfolio.',
        'These are your holdings, sorted by how much they weigh in your '
            'portfolio.',
      ),
      'QaClosedPositionList' => t(
        'Estas son tus posiciones cerradas y lo que ganaste o perdiste en '
            'cada una.',
        'These are your closed positions and what you gained or lost on '
            'each one.',
      ),
      'QaFundamentals' => t(
        'Estos son los indicadores de $of que tienen que ver con tu pregunta.',
        "These are $of's metrics that relate to your question.",
      ),
      'QaEtfHoldings' => t(
        'Estas son las principales posiciones de ${ticker ?? 'el fondo'}, con '
            'cuánto pesa cada una, y cómo se reparte entre sectores.',
        'These are the top holdings of ${ticker ?? 'the fund'}, how much '
            'each one weighs, and how it splits across sectors.',
      ),
      'QaWatchlist' => t(
        'Esta es tu lista de seguimiento: precio de hoy, el día y cuánto '
            'cambió cada una desde que la agregaste.',
        "Here is your watchlist: today's price, the day's move and how much "
            'each one changed since you added it.',
      ),
      'QaWeeklyReport' => t(
        'Este es tu informe de la semana: cuánto se movió tu cartera, lo que '
            'más la movió y lo que dice Porty.',
        'Here is your weekly report: how much your portfolio moved, what '
            'moved it the most and what Porty has to say.',
      ),
      'QaAllocationPlan' => t(
        'Este es tu plan de cartera contra cómo está hoy tu cartera; si '
            'pediste repartir un aporte, cuánto va a cada una.',
        'Here is your portfolio plan next to how your portfolio looks today; '
            'if you asked to split a contribution, how much goes to each.',
      ),
      'QaEarningsCalendar' => t(
        'Esto resume los resultados de $of: su próximo reporte y cómo le fue '
            'frente a lo que esperaba el mercado.',
        "This sums up $of's earnings: its next report and how it did "
            'against what the market expected.',
      ),
      'QaSourceComparison' => t(
        'Esto es lo que dice cada medio: en qué coinciden, en qué difieren y '
            'lo que cuenta uno solo.',
        'This is what each outlet says: where they agree, where they differ '
            'and what only one reports.',
      ),
      'QaNewsSummary' => t(
        'Estos son los titulares más recientes de $of, cada uno resumido en '
            'una línea.',
        "These are $of's latest headlines, each summed up in one line.",
      ),
      'QaInvestOption' => t(
        'Estas son algunas ideas para mirar, cada una con su a favor, su en '
            'contra y qué tan bien encaja con tu perfil.',
        'Here are a few ideas to look at, each with its pros, its cons and '
            'how well it fits your profile.',
      ),
      'QaBudgetSplit' => t(
        'Así se podría repartir el presupuesto entre estas acciones, a modo '
            'de ejemplo.',
        'This is one way the budget could be split across these stocks, as '
            'an example.',
      ),
      'QaInvestConfirm' => t(
        'Este es el resumen de la simulación; no se hace ninguna operación '
            'real.',
        'Here is the summary of the simulation; no real trade is placed.',
      ),
      'QaBuyPlan' => t(
        'Esta es una compra mensual de ejemplo: cuánto iría a cada '
            'instrumento y cuánto rinde cada uno.',
        'Here is a sample monthly buy: how much would go to each instrument '
            'and what each one yields.',
      ),
      'QaSavingsPlan' => t(
        'Este es tu plan: cuánto ahorrar por mes, cómo crecería con los '
            'intereses y en qué invertir según tu perfil.',
        'Here is your plan: how much to save each month, how it would grow '
            'with returns and what to invest in for your profile.',
      ),
      'QaActionProposal' => t(
        'Revisá los datos y confirmá para guardarlo en tu cartera.',
        'Check the details and confirm to save it to your portfolio.',
      ),
      _ => null,
    };
  }

  static Iterable<String> _prose(Map<String, dynamic> c) sync* {
    for (final field in const ['summary', 'newsTake']) {
      if (c[field] is String) yield c[field] as String;
    }
    for (final p in (c['keyPoints'] as List? ?? const [])) {
      if (p is Map && p['text'] is String) yield p['text'] as String;
    }
    for (final m in (c['metrics'] as List? ?? const [])) {
      if (m is Map && m['explanation'] is String) {
        yield m['explanation'] as String;
      }
    }
  }

  /// Los números que muestra la card de datos de la respuesta (null si no
  /// hay card). El análisis los toma de las tools; el resto, de su JSON.
  static List<double>? _widgetNumbers(
    List<Map<String, dynamic>> components,
    TurnEvidence evidence,
  ) {
    final data = [
      for (final c in components)
        if (!_nonData.contains(c['component'])) c,
    ];
    if (data.isEmpty) return null;
    final out = <double>[];
    for (final c in data) {
      if (c['component'] == 'QaCompanyAnalysis') {
        final d = CompanyAnalysisData.from(evidence, '${c['ticker'] ?? ''}');
        out.addAll(d.backingNumbers);
        // Las métricas que la card muestra, además de todo lo de las tools.
        for (final m in AnalysisMetric.values) {
          final v = d.metric(m.key);
          if (v != null) out.add(v);
        }
      } else if (c['component'] == 'QaSavingsPlan' ||
          c['component'] == 'QaBuyPlan') {
        // El texto del plan SÍ explica con sus números (ver
        // [_planProseProblems]): no se sacan por repetir la card.
        continue;
      } else if (c['component'] == 'QaWatchlist') {
        final d = WatchlistCardData.from(evidence);
        if (d != null) out.addAll(d.backingNumbers);
      } else if (c['component'] == 'QaWeeklyReport') {
        final d = WeeklyReportCardData.from(evidence);
        if (d != null) out.addAll(d.backingNumbers);
      } else if (c['component'] == 'QaAllocationPlan') {
        // Como el ETF: los números los pone la app desde la tool.
        final d = AllocationPlanCardData.from(evidence);
        if (d != null) out.addAll(d.backingNumbers);
      } else if (c['component'] == 'QaEtfHoldings') {
        // Como el análisis: los pesos los pone la app, no están en el JSON.
        final d = EtfHoldingsData.from(evidence, '${c['ticker'] ?? ''}');
        if (d != null) out.addAll(d.backingNumbers);
      } else {
        for (final n in AnalysisProseCheck.numbersIn(jsonEncode(c))) {
          out.add(n.value);
        }
      }
    }
    return out;
  }
}
