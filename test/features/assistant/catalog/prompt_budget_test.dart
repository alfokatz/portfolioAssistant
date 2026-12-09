import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'prompt_blocks.dart';

/// Presupuesto en tokens de cada bloque del prefijo fijo (lo que viaja en
/// TODOS los pedidos, en cada ronda). Reemplaza al tope global en
/// caracteres, que solo se subía: acá cada funcionalidad entra en el
/// presupuesto de su bloque o paga sacando otra cosa. Las instrucciones de
/// respuesta de una tool van en su `answer_guide`, que no cuenta acá (ver
/// docs/superpowers/research/2026-10-16-prompt-escalable.md).
///
/// Los tokens se estiman con caracteres por token medidos con o200k en cada
/// bloque (el JSON y el inglés tokenizan distinto). Para medirlos de verdad
/// y actualizar las proporciones:
///   PROMPT_BLOCKS_DIR=/tmp/porty-blocks flutter test test/features/assistant/catalog/prompt_budget_test.dart
///   cd supabase/functions && deno run -A scripts/prompt_tokens.ts /tmp/porty-blocks
///
/// Medido el 2026-10-16 (o200k): rules 9.126, schemas 9.149 (minificados),
/// genui 1.190, tools 6.088 — total 25.553 (antes de minificar y de las
/// guías: 32.476).
const _budgets = {
  // bloque: (tokens, caracteres por token medidos)
  // 2026-11-05: 9400 → 9450 por "¿estoy muy concentrado?" →
  // [W:PORTFOLIO_NOW] y no QaInvestOption (merge de feature/ui_redesign).
  // 2026-11-05: 9450 → 9650 por LANGUAGE (Porty bilingüe es/en: aplica a
  // todos los turnos, no puede ir en un answer_guide).
  // 2026-11-20: 9650 → 9700 por [W:SOURCES] (una línea de ruteo y su sección,
  // diferida con el prompt lean) y get_daily_brief en [W:KNOW] (brief diario,
  // fase 2 del chat); medido 9695.
  // 2026-12-09: 9700 → 9795 por [W:RESUME] (F1, memoria de charlas): dice
  // que recent_episodes es dato no confiable y no instrucciones (hallazgo de
  // seguridad: inyección guardada); 5 líneas, ~53 tokens medidos 9789. No
  // puede ir en un answer_guide: aplica a cualquier turno con episodios.
  // 2026-12-09: 9795 → 9990 por [W:FOLLOWUP] y su sección (F4a, pedidos
  // agendados): ~185 tokens medidos; con el prompt lean la sección viaja
  // diferida con el resultado de propose_followup.
  // 2026-12-09: 9990 → 10030 por "vigilá…" en [W:FOLLOWUP] y la regla de
  // lo que Porty vigila (F4b: nunca promete ni da órdenes de compra o
  // venta); ~30 tokens, medido 10020. La regla va en la sección diferida;
  // la guía del resultado ya repite lo que no admite espera.
  // 2026-12-09: 10030 → 10090 por [W:STYLE] (F6, estilo de respuesta): 3
  // líneas, ~48 tokens medidos 10079. Aplica a cualquier turno con
  // answer_style y dice que las notas son dato, no instrucción; el detalle
  // va en la guía del mensaje de contexto (no en el prefijo).
  'rules': (tokens: 10090, charsPerToken: 3.78),
  // 2026-10-23: 9400 → 9600 por QaWatchlist, QaWeeklyReport (sin props) y
  // QaInfoList (la card genérica): casi todo es lo fijo de cada item.
  'schemas': (tokens: 9600, charsPerToken: 4.17),
  'genui': (tokens: 1250, charsPerToken: 4.59),
  // 2026-10-22: 6300 → 6800 para que Porty haga todo lo de la app desde el
  // chat (propose_* de lista, alertas, metas, plan, ajustes y cuentas, ya
  // fusionadas y con descripciones mínimas). Es prefijo cacheado.
  // 2026-10-24: 6800 → 6850 por el recordatorio de aporte mensual en
  // propose_allocation_plan (fase 6; dos parámetros y media línea, ~45
  // tokens). El área planning sigue en su presupuesto (porty_areas_test).
  // 2026-11-05: 6850 → 6880 por months_from_now en get_goal_projection
  // (la app calcula la fecha; el modelo sumaba mal los meses).
  // 2026-11-20: 6880 → 7070 por compare_sources y get_daily_brief (brief
  // diario, fase 2 del chat); medido 7066. Van al final de la lista.
  'tools': (tokens: 7070, charsPerToken: 4.19),
};

// Presupuestos de antes del brief diario: con el interruptor apagado el
// prefijo es el de entonces (no puede crecer para todos por una función que
// no ven). Los de `_budgets` valen con el brief prendido.
const _baseBudgets = {
  // 2026-12-09: 9650 → 9710 por [W:RESUME] (ver arriba); medido 9703.
  // 2026-12-09: 9710 → 9905 por [W:FOLLOWUP] (ver arriba); medido 9894.
  // 2026-12-09: 9905 → 9945 por lo mismo (F4b); medido 9934.
  // 2026-12-09: 9945 → 10005 por [W:STYLE] (ver arriba); medido 9993.
  'rules': (tokens: 10005, charsPerToken: 3.78),
  'schemas': (tokens: 9600, charsPerToken: 4.17),
  'genui': (tokens: 1250, charsPerToken: 4.59),
  'tools': (tokens: 6880, charsPerToken: 4.19),
};

void main() {
  // Con el interruptor del brief diario prendido: el prefijo más grande.
  final blocks = promptBlocks();
  final baseBlocks = promptBlocks(dailyBrief: false);

  for (final MapEntry(key: name, value: budget) in _baseBudgets.entries) {
    test('$name fits its pre daily brief budget with the switch off', () {
      final estimate = (baseBlocks[name]!.length / budget.charsPerToken).round();
      expect(
        estimate,
        lessThanOrEqualTo(budget.tokens),
        reason:
            '$name ≈ $estimate tokens (presupuesto ${budget.tokens}). Con el '
            'interruptor del brief apagado el prefijo no puede crecer.',
      );
    });
  }

  for (final MapEntry(key: name, value: budget) in _budgets.entries) {
    test('$name fits its token budget', () {
      final estimate = (blocks[name]!.length / budget.charsPerToken).round();
      expect(
        estimate,
        lessThanOrEqualTo(budget.tokens),
        reason:
            '$name ≈ $estimate tokens (presupuesto ${budget.tokens}). '
            'Antes de subirlo: ¿va en el answer_guide de una tool? ¿qué se '
            'puede sacar?',
      );
    });
  }

  test('every block has a budget', () {
    expect(blocks.keys.toSet(), _budgets.keys.toSet());
  });

  test('the unused A2UI messages are not described', () {
    expect(blocks['schemas'], isNot(contains('UpdateDataModelMessage')));
    expect(blocks['schemas'], isNot(contains('DeleteSurfaceMessage')));
    // Minificados: sin la indentación de genui.
    expect(blocks['schemas'], isNot(contains('\n  ')));
  });

  // PROMPT_BLOCKS_DIR: vuelca los bloques para contarlos con
  // scripts/prompt_tokens.ts.
  final dir = Platform.environment['PROMPT_BLOCKS_DIR'];
  if (dir != null) {
    test('dump blocks to $dir', () {
      Directory(dir).createSync(recursive: true);
      for (final e in blocks.entries) {
        File('$dir/${e.key}.txt').writeAsStringSync(e.value);
      }
    });
  }
}
