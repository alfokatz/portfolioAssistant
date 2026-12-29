import 'dart:math' as math;

import 'package:portfolio_assistant/domain/entities/price_candle.dart';
import 'package:portfolio_assistant/domain/repositories/quote_repository.dart';
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/features/assistant/models/action_proposal.dart';
import 'package:portfolio_assistant/features/assistant/tools/agenda_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/alert_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/manage_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/plan_tools.dart';
import 'package:portfolio_assistant/features/assistant/tools/share_classes.dart';
import 'package:portfolio_assistant/features/assistant/tools/answer_guide.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_tool_context.dart';
import 'package:portfolio_assistant/features/assistant/tools/tool_args.dart';
import 'package:portfolio_assistant/features/genui_core/tool_calling/data_tool.dart';
import 'package:uuid/uuid.dart';

/// Tools que proponen una operación sobre la cartera. NINGUNA escribe: una
/// alucinación o un reintento del modelo nunca toca la cartera. Validan,
/// completan el precio y devuelven un [ActionProposal]; la card
/// `QaActionProposal` lo muestra y la app recién guarda cuando el usuario
/// confirma (ver docs/superpowers/plans/2026-10-08-acciones-de-porty.md).
///
/// Resultados además de `ok` y `locked`:
/// - `needs_input` + `missing`: faltan datos; el modelo los pide todos en
///   una sola pregunta.
/// - `invalid` + `reason`: el pedido no tiene sentido (fecha futura, vender
///   lo que no tiene…); el modelo lo explica.
/// - `failed` + `reason: price_unavailable`: no se pudo verificar el ticker
///   ni traer su precio, y el usuario no lo dijo.
abstract final class ActionTools {
  static const proposeBuy = 'propose_buy';
  static const proposeSell = 'propose_sell';
  static const proposeDelete = 'propose_delete_position';

  static const names = {proposeBuy, proposeSell, proposeDelete};

  /// Todas las tools cuyo resultado `ok` es una card `QaActionProposal`
  /// (las de la cartera y la de alertas de precio).
  static const proposalTools = {
    ...names,
    AlertTools.proposePriceAlert,
    PlanTools.proposeWatch,
    ...ManageTools.names,
    ...AgendaTools.proposalTools,
  };

  static List<DataTool> build(AssistantToolContext ctx) => [
    ProposeBuyTool(ctx),
    ProposeSellTool(ctx),
    ProposeDeletePositionTool(ctx),
  ];
}

/// Cierre de un día para una operación. La comparten las tools y la card
/// (al cambiar la fecha), así las dos completan el precio igual.
abstract final class ActionPrices {
  /// Cierre de [date] (o el último hábil anterior). `fetched` en `false` si
  /// no hubo histórico; `close` en `null` también si la fecha es anterior a
  /// todo el histórico — no se completa con otro día (a diferencia de
  /// `GetPriceOnDateUseCase`): mejor pedir el precio que poner uno falso.
  static Future<({bool fetched, double? close})> closeOn(
    QuoteRepository quotes,
    String ticker,
    DateTime date,
  ) async {
    final day = DateTime(date.year, date.month, date.day);
    final result = await quotes.getHistoricalDaily(ticker);
    return result.fold((_) => (fetched: false, close: null), (candles) {
      if (candles.isEmpty) return (fetched: false, close: null);
      PriceCandle? best;
      for (final c in candles) {
        final candleDay = DateTime(c.date.year, c.date.month, c.date.day);
        if (candleDay.isAfter(day)) continue;
        if (best == null || c.date.isAfter(best.date)) best = c;
      }
      final close = best?.close;
      return (fetched: true, close: close != null && close > 0 ? close : null);
    });
  }
}

/// Cómo responder con cada resultado (ver [AnswerGuide]). `locked` y
/// `failed` no traen guía: los resuelve el prompt.
abstract final class ActionGuides {
  static const ok =
      'QaAnswerText, one sentence: you PREPARED it for them to review and '
      'confirm ("Preparé la compra, revisala y confirmala"); never that it '
      'was saved, registered or done ("registré", "guardé", "agregué"). '
      'Plus one QaActionProposal {proposalId: proposal_id} per ok result; no '
      'other data widget. If they asked for several changes, prepare ALL of '
      'them now, in parallel in this same round: the app groups them in one '
      'sheet to approve together. Prepare only what they asked for in this '
      'message; never add actions of your own.';
  static const needsInput =
      'QaAnswerText only: ask for EVERYTHING in missing in ONE short '
      'question.';
  static const invalid =
      'QaAnswerText only: explain reason plainly (exceeds_holdings: they '
      'hold held_shares; not_held: they don\'t hold it; managed_by_broker: '
      'imported from their broker (broker: etoro | binance | snaptrade = '
      'their other broker), read-only in Porty — they sell it there (the app '
      'adds a link to open it) and it updates by itself; future_date, '
      'sale_before_purchase…: say why).';

  static const positionLimit =
      'QaAnswerText only: their plan allows up to `limit` holdings and they '
      'are at the limit, so you cannot prepare a buy of a ticker they do not '
      'hold yet; they can upgrade to Premium for unlimited holdings. Say it '
      'in one or two sentences; do not prepare anything.';

  static Map<String, Object?> attachTo(Map<String, Object?> result) =>
      switch (result['status']) {
        'ok' => AnswerGuide.attach(result, ok),
        'needs_input' => AnswerGuide.attach(result, needsInput),
        'invalid' => AnswerGuide.attach(result, invalid),
        'limit_reached' => AnswerGuide.attach(result, positionLimit),
        _ => result,
      };
}

const _uuid = Uuid();

/// Margen para comparar cantidades fraccionarias (mismo criterio que el
/// repositorio de cierres).
const _quantityEpsilon = 1e-6;

const _tickerProperty = {
  'type': 'string',
  'description':
      'US ticker. If the user named a company and the ticker is not known '
      'yet, call search_symbol first.',
};

const _dateProperty = {
  'type': 'string',
  'description':
      'YYYY-MM-DD, resolved from what the user said ("ayer", "el lunes") '
      'using as_of. Omit it if the user did not say when.',
};

const _priceProperty = {
  'type': 'number',
  'description':
      'Price per share in USD, ONLY if the user said it. Otherwise omit it: '
      'the app uses that day\'s close.',
};

/// Base común: gating, faltantes, fecha y precio.
abstract class _ProposeTool implements DataTool {
  _ProposeTool(this.ctx);

  final AssistantToolContext ctx;

  /// La operación propuesta (o por qué no), sin la guía de respuesta.
  Future<Map<String, Object?>> propose(Map<String, Object?> args);

  @override
  Future<Map<String, Object?>> run(Map<String, Object?> args) async {
    // Una empresa con varias clases de acción y el usuario no dijo cuál:
    // se pregunta, nunca se adivina (ver [ShareClasses]).
    final ambiguous = ShareClasses.ambiguity(
      ToolArgs.string(args, 'ticker'),
      userText: ctx.userQuestion,
      held: ctx.heldTickers,
    );
    if (ambiguous != null) {
      return AnswerGuide.attach(ambiguous, ShareClasses.guide);
    }
    return ActionGuides.attachTo(await propose(args));
  }

  DateTime get _today => DateTime(ctx.now.year, ctx.now.month, ctx.now.day);

  Map<String, Object?>? _gate() => ctx.gate(PlanFeature.portfolioActions, []);

  /// Solo `YYYY-MM-DD`: "compré en marzo" no alcanza para el precio del día,
  /// así que un mes suelto cuenta como fecha faltante.
  DateTime? _date(Map<String, Object?> args) {
    final value = ToolArgs.string(args, 'date');
    if (value == null || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
      return null;
    }
    final parsed = ToolArgs.date(args, 'date');
    return parsed == null
        ? null
        : DateTime(parsed.year, parsed.month, parsed.day);
  }

  Map<String, Object?> _needsInput(List<String> missing) => {
    'status': 'needs_input',
    'missing': missing,
  };

  Map<String, Object?> _invalid(
    String reason, [
    Map<String, Object?> extra = const {},
  ]) => {'status': 'invalid', 'reason': reason, ...extra};

  /// Fecha futura o anterior a cualquier dato de mercado razonable.
  Map<String, Object?>? _checkDate(DateTime date) {
    if (date.isAfter(_today)) return _invalid('future_date');
    if (date.year < 1970) return _invalid('date_too_old');
    return null;
  }

  /// Un número que vino del modelo: `null` si no lo mandó, y un valor que
  /// no es positivo cuenta como cantidad inválida.
  double? _positive(Map<String, Object?> args, String key) {
    final value = ToolArgs.number(args, key);
    return value == null || value <= 0 ? null : value;
  }

  bool _sentNonPositive(Map<String, Object?> args, String key) {
    final value = ToolArgs.number(args, key);
    return value != null && value <= 0;
  }

  Future<({bool fetched, double? close})> _closeOn(
    String ticker,
    DateTime date,
  ) => ActionPrices.closeOn(ctx.data.quoteRepository, ticker, date);

  /// Lo que dijo el usuario (precio, monto) en dólares, con el cambio del día
  /// de la operación. Quien compra en Buenos Aires dice pesos: el modelo pasa
  /// el número tal cual, así que lo decide código, no el prompt. Con un
  /// precio, manda cuál de las dos lecturas se parece al cierre de ese día
  /// ([close], en dólares); si no, lo que dijo. `failed` si está en otra
  /// moneda y no hay cambio: nunca se toman pesos por dólares.
  Future<({bool failed, double? price, double? amount})> _inUsd(
    Map<String, Object?> args,
    String ticker,
    DateTime date,
    double? close,
  ) async {
    final price = _positive(args, 'price_usd');
    final amount = _positive(args, 'amount_usd');
    final asIs = (failed: false, price: price, amount: amount);
    if (price == null && amount == null) return asIs;
    final said = _saidPesos;
    final quoted = await ctx.data.fx.currencyOf(ticker);
    final isUsd = quoted == null || quoted == 'USD';
    // Lo que cotiza en dólares solo se lee en pesos si lo dijo.
    if (isUsd && !said) return asIs;
    final rate = await ctx.data.fx.unitsPerUsd(
      isUsd ? 'ARS' : quoted,
      on: date,
    );
    if (rate == null || rate <= 0) {
      return said ? (failed: true, price: null, amount: null) : asIs;
    }
    double distance(double p) => (math.log(p / close!)).abs();
    final native =
        price != null && close != null
            ? distance(price / rate) < distance(price)
            : said;
    if (!native) return asIs;
    return (
      failed: false,
      price: price == null ? null : price / rate,
      amount: amount == null ? null : amount / rate,
    );
  }

  /// `AAPL.BA` si lo que cuenta es un CEDEAR: dijo que pagó en pesos algo que
  /// cotiza en EE. UU. y ese papel existe en Buenos Aires. Contarlo como la
  /// acción entera lo valuaría muchas veces de más. Un precio parecido al de
  /// la acción en dólares no cuenta, aunque hable de pesos.
  Future<String?> _cedearOf(
    Map<String, Object?> args,
    String ticker,
    double? close,
  ) async {
    if (!_saidPesos || !RegExp(r'^[A-Z0-9]{1,6}$').hasMatch(ticker)) {
      return null;
    }
    final price = _positive(args, 'price_usd');
    if (price != null &&
        close != null &&
        (math.log(price / close)).abs() < math.log(3)) {
      return null;
    }
    final local = '$ticker.BA';
    return await ctx.data.fx.currencyOf(local) == 'ARS' ? local : null;
  }

  /// En qué moneda habló: manda el último mensaje que nombre una ("puse 100
  /// mil pesos", "¿cuándo?", "ayer"). Nombrar el dólar solo para decir el
  /// tipo de cambio ("al dólar MEP") no es pagar en dólares.
  bool get _saidPesos {
    final texts = [...ctx.userTexts, ctx.userQuestion ?? ''];
    for (final raw in texts.reversed) {
      final text = raw.toLowerCase().replaceAll(
        RegExp(r'd[oó]lar(es)?\s+(mep|blue|oficial|ccl|cable|bolsa|tarjeta)'),
        ' ',
      );
      final pesos = RegExp(r'\b(pesos?|ars)\b').hasMatch(text);
      final dollars = RegExp(
        r'(d[oó]lar|dollar|\busd\b|u\$s|us\$)',
      ).hasMatch(text);
      if (pesos || dollars) return pesos && !dollars;
    }
    return false;
  }

  /// Los lotes MANUALES del usuario en [ticker], del más viejo al más nuevo
  /// (FIFO). Los importados de eToro no se venden ni se borran desde Porty.
  List<ActionLot> _lotsOf(String ticker) {
    final lots = [
      for (final v in ctx.summary?.lots ?? const [])
        if (v.position.ticker.toUpperCase() == ticker && !v.position.isReadOnly)
          ActionLot(
            id: v.position.id,
            quantity: v.position.quantity,
            purchasePrice: v.position.purchasePrice,
            purchaseDate: v.position.purchaseDate,
          ),
    ]..sort((a, b) => a.purchaseDate.compareTo(b.purchaseDate));
    return lots;
  }

  /// Acciones cargadas a mano que tiene hoy de [ticker], o `null` si no
  /// tiene ninguna (las importadas de eToro no cuentan: no se tocan desde
  /// Porty).
  double? _heldShares(String ticker) {
    final summary = ctx.summary;
    // Un resumen sin lotes (armado a mano) trae solo las valuaciones.
    final rows =
        (summary?.lots.isNotEmpty ?? false)
            ? summary!.lots
            : summary?.valuations ?? const [];
    double? held;
    for (final v in rows) {
      if (v.position.ticker.toUpperCase() != ticker || v.position.isReadOnly) {
        continue;
      }
      held = (held ?? 0) + v.position.quantity;
    }
    return held;
  }

  /// `not_held`, o `managed_by_broker` si [ticker] está en la cartera pero
  /// solo importado de un bróker (se vende allá y llega solo). `broker` dice
  /// de cuál: la app agrega "Abrir en …" (`QaBrokerLink`).
  Map<String, Object?> _notHeld(String ticker) {
    final imported = [
      for (final v in ctx.summary?.lots ?? const [])
        if (v.position.ticker.toUpperCase() == ticker && v.position.isReadOnly)
          v.position.source,
    ];
    if (imported.isEmpty) return _invalid('not_held');
    final broker =
        imported.any((s) => s.isSnaptrade)
            ? 'snaptrade'
            : imported.any((s) => s.isBinance)
            ? 'binance'
            : 'etoro';
    return _invalid('managed_by_broker', {'broker': broker});
  }

  String? _ticker(Map<String, Object?> args) {
    final value = ToolArgs.string(args, 'ticker');
    if (value == null) return null;
    final tickers = ToolArgs.tickers({
      'tickers': [value],
    }, max: 1);
    return tickers.isEmpty ? null : tickers.first;
  }
}

/// Compra que el usuario ya hizo y quiere registrar.
class ProposeBuyTool extends _ProposeTool {
  ProposeBuyTool(super.ctx);

  @override
  String get name => ActionTools.proposeBuy;

  @override
  String get description =>
      'Prepares a BUY the user says they ALREADY made ("compré 10 de Apple el '
      'lunes") or asks to register, for them to review and confirm in a card. '
      'Works for ANY stock, ETF, fund or bond ETF, held or not, with or '
      'without eToro connected — also when the ticker is imported from eToro '
      '(source: etoro): the buy is added as a separate manual purchase. Only '
      'SELLING or DELETING imported shares is read-only; never refuse a buy '
      'for that. Nothing is saved until the user confirms. NOT for advice ("¿compro?") '
      'or hypotheticals ("si comprara…"). One call per purchase. Pass shares '
      'OR amount_usd, as the user said it. status: ok | needs_input | '
      'invalid | limit_reached | failed (price_unavailable: could not verify '
      'the ticker) | locked.';

  @override
  Map<String, Object?> get parameters => const {
    'type': 'object',
    'properties': {
      'ticker': _tickerProperty,
      'shares': {'type': 'number', 'description': 'Number of shares.'},
      'amount_usd': {
        'type': 'number',
        'description': 'Amount invested in USD, if given instead of shares.',
      },
      'date': _dateProperty,
      'price_usd': _priceProperty,
    },
    'required': ['ticker'],
    'additionalProperties': false,
  };

  @override
  Future<Map<String, Object?>> propose(Map<String, Object?> args) async {
    final locked = _gate();
    if (locked != null) return locked;

    final ticker = _ticker(args);
    // Un ticker nuevo con la cartera en el tope del plan (Free: 10): no se
    // pide fecha ni cantidad para después no poder guardarlo. Más compras de
    // lo que ya tiene siguen valiendo.
    final limit = PlanMatrix.of(ctx.tier).positionLimit;
    if (ticker != null &&
        limit != null &&
        !ctx.heldTickers.contains(ticker) &&
        (ctx.summary?.valuations.length ?? 0) >= limit) {
      return {'status': 'limit_reached', 'limit': limit};
    }
    final shares = _positive(args, 'shares');
    final amount = _positive(args, 'amount_usd');
    final date = _date(args);
    if (_sentNonPositive(args, 'shares') ||
        _sentNonPositive(args, 'amount_usd')) {
      return _invalid('invalid_quantity');
    }
    final missing = [
      if (ticker == null) 'ticker',
      if (shares == null && amount == null) 'quantity',
      if (date == null) 'date',
    ];
    if (missing.isNotEmpty) return _needsInput(missing);

    final dateError = _checkDate(date!);
    if (dateError != null) return dateError;

    final market = await _closeOn(ticker!, date);
    final cedear = await _cedearOf(args, ticker, market.close);
    if (cedear != null) {
      return _invalid('bought_in_pesos_is_a_cedear', {
        'cedear': cedear,
        'next':
            'Bought in pesos: it is the CEDEAR, a fraction of the US share. '
            'Call propose_buy again now with this ticker and the same numbers.',
      });
    }
    final said = await _inUsd(args, ticker, date, market.close);
    if (said.failed) {
      return {'status': 'failed', 'reason': 'exchange_rate_unavailable'};
    }
    final userPrice = said.price;
    final amountUsd = said.amount;
    // Sin histórico no se puede verificar que el ticker exista: sin un
    // precio del usuario, no se propone algo que puede ser inventado.
    if (!market.fetched && userPrice == null) {
      return {'status': 'failed', 'reason': 'price_unavailable'};
    }
    final price = userPrice ?? market.close;
    final unit = shares != null ? AmountUnit.shares : AmountUnit.usd;

    return ActionProposal(
      id: _uuid.v4(),
      kind: ActionKind.buy,
      ticker: ticker,
      shares: shares ?? (price == null ? null : amountUsd! / price),
      amountUsd: shares == null ? amountUsd : null,
      unit: unit,
      price: price,
      priceSource:
          userPrice != null
              ? PriceSource.user
              : price != null
              ? PriceSource.closeOnDate
              : PriceSource.missing,
      date: date,
    ).toToolResult();
  }
}

/// Venta (cierre total o parcial) que el usuario ya hizo.
class ProposeSellTool extends _ProposeTool {
  ProposeSellTool(super.ctx);

  @override
  String get name => ActionTools.proposeSell;

  @override
  String get description =>
      'Prepares a SELL (full or partial close) of a position the user HOLDS '
      'and says they ALREADY sold ("vendí todas mis TSLA hoy"), for them to '
      'review and confirm in a card. Nothing is saved until the user '
      'confirms. NOT for advice or hypotheticals. One call per sale. Pass '
      'shares, amount_usd or all=true. Shares are sold oldest purchase '
      'first. status: ok | needs_input | invalid | locked.';

  @override
  Map<String, Object?> get parameters => const {
    'type': 'object',
    'properties': {
      'ticker': _tickerProperty,
      'shares': {'type': 'number', 'description': 'Number of shares sold.'},
      'amount_usd': {
        'type': 'number',
        'description': 'Amount sold in USD, if given instead of shares.',
      },
      'all': {
        'type': 'boolean',
        'description': 'true if they sold the whole position.',
      },
      'date': _dateProperty,
      'price_usd': _priceProperty,
    },
    'required': ['ticker'],
    'additionalProperties': false,
  };

  @override
  Future<Map<String, Object?>> propose(Map<String, Object?> args) async {
    final locked = _gate();
    if (locked != null) return locked;

    final ticker = _ticker(args);
    final all = args['all'] == true;
    final shares = _positive(args, 'shares');
    final amount = _positive(args, 'amount_usd');
    final date = _date(args);
    if (!all &&
        (_sentNonPositive(args, 'shares') ||
            _sentNonPositive(args, 'amount_usd'))) {
      return _invalid('invalid_quantity');
    }
    // Si no la tiene (o es de un bróker), decirlo antes de pedir datos.
    if (ticker != null && _heldShares(ticker) == null) return _notHeld(ticker);
    final missing = [
      if (ticker == null) 'ticker',
      if (!all && shares == null && amount == null) 'quantity',
      if (date == null) 'date',
    ];
    if (missing.isNotEmpty) return _needsInput(missing);

    final held = _heldShares(ticker!)!;

    final dateError = _checkDate(date!);
    if (dateError != null) return dateError;
    final lots = _lotsOf(ticker);
    if (lots.isNotEmpty && date.isBefore(_dayOf(lots.first.purchaseDate))) {
      return _invalid('sale_before_purchase', {
        'first_purchase_date': _format(lots.first.purchaseDate),
      });
    }

    final close = (await _closeOn(ticker, date)).close;
    final said = await _inUsd(args, ticker, date, close);
    if (said.failed) {
      return {'status': 'failed', 'reason': 'exchange_rate_unavailable'};
    }
    final userPrice = said.price;
    final amountUsd = said.amount;
    final price = userPrice ?? close;
    final double? sold =
        all ? held : shares ?? (price == null ? null : amountUsd! / price);
    if (sold != null && sold > held + _quantityEpsilon) {
      return _invalid('exceeds_holdings', {'held_shares': held});
    }

    return ActionProposal(
      id: _uuid.v4(),
      kind: ActionKind.sell,
      ticker: ticker,
      shares: sold,
      amountUsd: !all && shares == null ? amountUsd : null,
      unit: !all && shares == null ? AmountUnit.usd : AmountUnit.shares,
      price: price,
      priceSource:
          userPrice != null
              ? PriceSource.user
              : price != null
              ? PriceSource.closeOnDate
              : PriceSource.missing,
      date: date,
      heldShares: held,
      lots: lots,
    ).toToolResult();
  }
}

/// Borrar una posición cargada por error (no es una venta).
class ProposeDeletePositionTool extends _ProposeTool {
  ProposeDeletePositionTool(super.ctx);

  @override
  String get name => ActionTools.proposeDelete;

  @override
  String get description =>
      'Prepares DELETING a position the user HOLDS because it was loaded by '
      'mistake ("la cargué mal", "borrá AAPL"). It is NOT a sale: no P&L is '
      'recorded — if they sold it, use propose_sell. The card lists the '
      'purchases so the user picks which to delete, and nothing is deleted '
      'until they confirm. status: ok | needs_input | invalid | locked.';

  @override
  Map<String, Object?> get parameters => const {
    'type': 'object',
    'properties': {'ticker': _tickerProperty},
    'required': ['ticker'],
    'additionalProperties': false,
  };

  @override
  Future<Map<String, Object?>> propose(Map<String, Object?> args) async {
    final locked = _gate();
    if (locked != null) return locked;

    final ticker = _ticker(args);
    if (ticker == null) return _needsInput(['ticker']);
    final held = _heldShares(ticker);
    if (held == null) return _notHeld(ticker);

    return ActionProposal(
      id: _uuid.v4(),
      kind: ActionKind.delete,
      ticker: ticker,
      shares: held,
      heldShares: held,
      lots: _lotsOf(ticker),
    ).toToolResult();
  }
}

DateTime _dayOf(DateTime date) => DateTime(date.year, date.month, date.day);

String _format(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';
