import 'package:portfolio_assistant/features/assistant/tools/answer_guide.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_tool_context.dart';
import 'package:portfolio_assistant/features/assistant/tools/tool_args.dart';
import 'package:portfolio_assistant/features/assistant/utils/user_named_tickers.dart';
import 'package:portfolio_assistant/features/genui_core/tool_calling/data_tool.dart';
import 'package:portfolio_assistant/features/trading/domain/trading_order.dart';
import 'package:uuid/uuid.dart';

/// Lo que el usuario pidió operar. Sin un solo dato de eToro: el
/// precio, el efectivo y sus compras los pide la tarjeta, y el modelo no los
/// ve.
class TradingOrderDraft {
  const TradingOrderDraft({
    required this.id,
    required this.side,
    required this.ticker,
    this.amountUsd,
    this.units,
    this.practice = false,
  });

  /// El mismo en cada redibujado: la tarjeta nunca arma dos órdenes.
  final String id;
  final TradingSide side;
  final String ticker;

  /// Compra.
  final double? amountUsd;

  /// Venta; `null` = toda la compra que elija.
  final double? units;

  /// Dijo que quería practicar: con una cuenta real, la tarjeta no ofrece la
  /// orden.
  final bool practice;
}

/// Comprar y vender en eToro desde el chat (solo develop y con el interruptor
/// `trading`). La tool SOLO prepara: la orden sale
/// con el botón de la tarjeta, nunca con un "sí" escrito.
abstract final class TradingTools {
  static const proposeOrder = 'propose_trade_order';

  static List<DataTool> build(AssistantToolContext ctx) => [
    if (ctx.tradingEnabled) ProposeTradeOrderTool(ctx),
  ];

  static final _practiceWord = RegExp(
    r'(?<!\p{L})(pr[aá]cti(c|qu)\p{L}*|demo|virtual(es)?|simul\p{L}*|'
    r'de (prueba|mentira|jugando)|ficti\p{L}*|paper[ -]?trad\p{L}*|'
    r'(fake|pretend|play) money)(?!\p{L})',
    caseSensitive: false,
    unicode: true,
  );

  static final _realWord = RegExp(
    r'(?<!\p{L})(plata real|dinero real|cuenta real|de verdad|real money|'
    r'real account|for real)(?!\p{L})',
    caseSensitive: false,
    unicode: true,
  );

  /// Si lo último que dijo sobre el tema es que es de práctica.
  static bool saysPractice(Iterable<String> texts) {
    for (final t in texts.toList().reversed) {
      if (_practiceWord.hasMatch(t)) return true;
      if (_realWord.hasMatch(t)) return false;
    }
    return false;
  }

  static RegExp _words(String pattern) => RegExp(
    '(?<!\\p{L})($pattern)(?!\\p{L})',
    caseSensitive: false,
    unicode: true,
  );

  static final _notNow = _words(
    r"y si\s+\p{L}+|qu[eé] pasa(r[ií]a)? si|si (yo )?(compr|vend)\p{L}+|"
    r"deber[ií]a|convien\p{L}+|convendr[ií]a|buena idea|"
    r"no (quiero|compr\p{L}+|vend\p{L}+)|what if|what would|what happens|"
    r"should i|if i (buy|sell|bought|sold|were)|good idea|worth it|"
    r"(don['’]?t|do not) (want|buy|sell)",
  );
  static final _done = _words(
    r'compr[eé]|compramos|comprado|vend[ií]|vendimos|vendido|bought|sold',
  );
  static final _order = _words(
    r'compr([aá]|ar|[aá]me|o)|vend([eé]|er|[eé]me|o)|invert\p{L}+|'
    r'buy|sell|purchase|invest',
  );

  /// Si lo último que dijo de comprar o vender es un pedido para ahora, y no
  /// una pregunta ("¿y si compro…?") ni algo que ya hizo ("compré…").
  static bool ordersNow(List<String> texts) {
    for (final t in texts.reversed) {
      if (_notNow.hasMatch(t)) return false;
      if (_order.hasMatch(t)) return true;
      if (_done.hasMatch(t)) return false;
    }
    return true;
  }

  static final _allWord = RegExp(
    r'(?<!\p{L})(tod[oa]s?|all|everything|entire|whole)(?!\p{L})',
    caseSensitive: false,
    unicode: true,
  );

  static bool saysAll(Iterable<String> texts) => texts.any(_allWord.hasMatch);

  static final _number = RegExp(
    r'(\d[\d.,]*)(?:\s*(k|mil|thousand)(?!\p{L}))?',
    caseSensitive: false,
    unicode: true,
  );

  /// Si [value] es un número que escribió el usuario ("1.500", "1,500",
  /// "0,5", "2 mil", "1k").
  static bool saysNumber(double value, Iterable<String> texts) {
    for (final text in texts) {
      for (final m in _number.allMatches(text)) {
        final times = m.group(2) == null ? 1 : 1000;
        for (final n in _readings(m.group(1)!)) {
          if ((n * times - value).abs() < 1e-6) return true;
        }
      }
    }
    return false;
  }

  /// Cómo se puede leer un número con puntos y comas: el separador decimal
  /// puede ser cualquiera de los dos.
  static Iterable<double> _readings(String raw) {
    final digits = raw.replaceFirst(RegExp(r'[.,]+$'), '');
    return [
      double.tryParse(digits.replaceAll(',', '')),
      double.tryParse(digits.replaceAll('.', '').replaceAll(',', '.')),
    ].whereType<double>();
  }
}

class ProposeTradeOrderTool implements DataTool {
  ProposeTradeOrderTool(this.ctx);

  final AssistantToolContext ctx;

  static const _uuid = Uuid();

  @override
  String get name => TradingTools.proposeOrder;

  @override
  String get description =>
      'Prepares a buy or sell in the user\'s eToro account, for them to '
      'confirm with a button. Use it when the user asks you to buy or sell '
      'NOW ("comprá 100 de Apple", "sell my Tesla"): the result tells you '
      'what to ask. NOT for a purchase or sale they ALREADY made ("compré", '
      '"I bought"): that is propose_buy / propose_sell. NOT for advice or '
      'hypotheticals. Buy: amount_usd. Sell: units or all=true. Only what the '
      'user said: never pick a ticker or suggest a figure. status: ok | '
      'needs_input | failed.';

  @override
  Map<String, Object?> get parameters => const {
    'type': 'object',
    'properties': {
      'side': {
        'type': 'string',
        'enum': ['buy', 'sell'],
      },
      'ticker': {
        'type': 'string',
        'description': 'The ticker the user named, uppercase.',
      },
      'amount_usd': {'type': 'number', 'description': 'Buy only.'},
      'units': {'type': 'number', 'description': 'Sell only: shares.'},
      'all': {'type': 'boolean', 'description': 'Sell the whole purchase.'},
    },
    'required': ['side'],
    'additionalProperties': false,
  };

  static const okGuide =
      'NOTHING was sent. The app shows a card below with the price, which '
      'account it is and the button that sends the order. One short sentence: '
      'you left the order ready and they confirm it in the card. Never say it '
      'was bought, sold, sent or confirmed, do not state a price or whether '
      'the money is real, and do not add any card. If they later write "yes" '
      'or "confirm", nothing is sent: tell them to use the button. No opinion '
      'about the trade.';

  static const askGuide =
      'Ask only for what is missing, in one short question, and have them '
      'write amounts as numbers. Never suggest a ticker, a figure or a range.';

  static const sharesGuide =
      'Buys are in dollars and sales in shares. Ask for that '
      'number in one short question, without converting or suggesting one.';

  static const notAnOrderGuide =
      'Nothing was prepared: the user did not ask to do it now. If it was a '
      'question, answer it. If they already made the trade, use propose_buy '
      'or propose_sell. If unclear, ask whether they want to buy or sell now.';

  Map<String, Object?> _ask(List<String> missing, String guide) =>
      AnswerGuide.attach({'status': 'needs_input', 'missing': missing}, guide);

  /// Desde el último mensaje que nombra [ticker]: un "todo" de antes
  /// ("¿cómo va todo?") no habla de esta venta.
  List<String> _sinceNamed(String ticker, List<String> texts) {
    final i = texts.lastIndexWhere(
      (t) => UserNamedTickers.isNamed(ticker, [t], ctx.symbolSearches),
    );
    return i < 0 ? const [] : texts.sublist(i);
  }

  /// Si viene hablando de practicar y no aclaró después que es de verdad.
  bool _practice(String ticker, List<String> texts) =>
      TradingTools.saysPractice([
        ...texts.skip(texts.length > 10 ? texts.length - 10 : 0),
        ..._sinceNamed(ticker, texts),
      ]);

  @override
  Future<Map<String, Object?>> run(Map<String, Object?> args) async {
    ctx.tradingDraft = null;
    final side = TradingSide.values.asNameMap()[args['side']];
    if (side == null) return ToolArgs.invalid();

    // Lo garantiza código, no el prompt: el pedido, el ticker y el monto salen
    // de lo que escribió el usuario. Un titular o una sugerencia que tocó no
    // cuentan.
    final texts = ctx.typedTexts;

    final ticker =
        ToolArgs.tickers(
          {
            't': [args['ticker']],
          },
          key: 't',
          max: 1,
        ).firstOrNull;
    final named =
        ticker != null &&
        UserNamedTickers.isNamed(ticker, texts, ctx.symbolSearches);

    // Un número de antes ("compré 500 de Tesla") no habla de este pedido.
    final about = named ? _sinceNamed(ticker, texts) : texts;
    if (!TradingTools.ordersNow(about)) {
      return AnswerGuide.attach({'status': 'failed'}, notAnOrderGuide);
    }

    double? said(String key) {
      final n = ToolArgs.number(args, key);
      return n != null && n > 0 && TradingTools.saysNumber(n, about) ? n : null;
    }

    final buy = side == TradingSide.buy;
    final amount = buy ? said('amount_usd') : null;
    final units = buy ? null : said('units');
    final all =
        !buy &&
        units == null &&
        args['all'] == true &&
        named &&
        TradingTools.saysAll(about);
    final hasQuantity = amount != null || units != null || all;
    if (!named || !hasQuantity) {
      // Dio acciones para comprar, o dólares para vender.
      final other = said(buy ? 'units' : 'amount_usd') != null;
      return _ask([
        if (!named) 'ticker',
        if (!hasQuantity) buy ? 'amount_usd' : 'units',
      ], named && other ? sharesGuide : askGuide);
    }

    ctx.tradingDraft = TradingOrderDraft(
      id: _uuid.v4(),
      side: side,
      ticker: ticker,
      amountUsd: amount,
      units: units,
      practice: _practice(ticker, texts),
    );
    return AnswerGuide.attach({
      'status': 'ok',
      'trade_order_request': {
        'side': side.name,
        'ticker': ticker,
        if (amount != null) 'amount_usd': amount,
        if (units != null) 'units': units,
        if (all) 'all': true,
      },
    }, okGuide);
  }
}
