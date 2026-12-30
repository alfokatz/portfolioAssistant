import 'package:portfolio_assistant/features/assistant/tools/answer_guide.dart';
import 'package:portfolio_assistant/features/assistant/tools/assistant_tool_context.dart';
import 'package:portfolio_assistant/features/assistant/tools/tool_args.dart';
import 'package:portfolio_assistant/features/assistant/utils/user_named_tickers.dart';
import 'package:portfolio_assistant/features/genui_core/tool_calling/data_tool.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_order.dart';
import 'package:uuid/uuid.dart';

/// Lo que el usuario pidió operar en práctica. Sin un solo dato de eToro: el
/// precio, el efectivo y sus compras los pide la tarjeta, y el modelo no los
/// ve.
class PracticeOrderDraft {
  const PracticeOrderDraft({
    required this.id,
    required this.side,
    required this.ticker,
    this.amountUsd,
    this.units,
  });

  /// El mismo en cada redibujado: la tarjeta nunca arma dos órdenes.
  final String id;
  final PracticeSide side;
  final String ticker;

  /// Compra.
  final double? amountUsd;

  /// Venta; `null` = toda la compra que elija.
  final double? units;
}

/// Operar en práctica desde el chat (cuenta demo de eToro, solo develop y con
/// el interruptor `practice_trading`). La tool SOLO prepara: la orden sale
/// con el botón de la tarjeta, nunca con un "sí" escrito.
abstract final class PracticeTools {
  static const proposeOrder = 'propose_practice_order';

  static List<DataTool> build(AssistantToolContext ctx) => [
    if (ctx.practiceEnabled) ProposePracticeOrderTool(ctx),
  ];

  static final _practiceWord = RegExp(
    r'(?<!\p{L})(pr[aá]cticas?|practicar|practicando|demo|virtual(es)?|'
    r'practice|practicing)(?!\p{L})',
    caseSensitive: false,
    unicode: true,
  );

  /// Si el usuario dijo que es de práctica.
  static bool saysPractice(Iterable<String> texts) =>
      texts.any(_practiceWord.hasMatch);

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

class ProposePracticeOrderTool implements DataTool {
  ProposePracticeOrderTool(this.ctx);

  final AssistantToolContext ctx;

  static const _uuid = Uuid();

  @override
  String get name => PracticeTools.proposeOrder;

  @override
  String get description =>
      'Prepares a buy or sell with VIRTUAL money in the user\'s eToro demo '
      'account, for them to confirm with a button. Use it when the user asks '
      'you to buy or sell NOW ("comprá 100 de Apple en práctica", "sell my '
      'demo Tesla"), even if they did not say practice: the result tells you '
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
      'NOTHING was sent. The app shows a card below with the price and the '
      'button that sends the order. One short sentence: you left the practice '
      'order ready, with virtual money, and they confirm it in the card. '
      'Never say it was bought, sold, sent or confirmed, do not state a '
      'price, and do not add any card. If they later write "yes" or '
      '"confirm", nothing is sent: tell them to use the button. No opinion '
      'about the trade.';

  static const modeGuide =
      'The user did not say it is practice. Ask with the meaning of: "Do I '
      'record a purchase you already made, or do we do it in practice, with '
      'virtual money?" (or sale). Porty cannot trade with real money.';

  static const askGuide =
      'Ask only for what is missing, in one short question, and have them '
      'write amounts as numbers. Never suggest a ticker, a figure or a range.';

  static const sharesGuide =
      'In practice, buys are in dollars and sales in shares. Ask for that '
      'number in one short question, without converting or suggesting one.';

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

  @override
  Future<Map<String, Object?>> run(Map<String, Object?> args) async {
    ctx.practiceDraft = null;
    final side = PracticeSide.values.asNameMap()[args['side']];
    if (side == null) return ToolArgs.invalid();

    // Lo garantiza código, no el prompt: qué es práctica, el ticker y el
    // monto salen de lo que escribió el usuario. Un titular o una
    // sugerencia que tocó no cuentan.
    final texts = ctx.typedTexts;
    if (!PracticeTools.saysPractice(texts)) return _ask(['mode'], modeGuide);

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

    double? said(String key) {
      final n = ToolArgs.number(args, key);
      return n != null && n > 0 && PracticeTools.saysNumber(n, texts)
          ? n
          : null;
    }

    final buy = side == PracticeSide.buy;
    final amount = buy ? said('amount_usd') : null;
    final units = buy ? null : said('units');
    final all =
        !buy &&
        units == null &&
        args['all'] == true &&
        named &&
        PracticeTools.saysAll(_sinceNamed(ticker, texts));
    final hasQuantity = amount != null || units != null || all;
    if (!named || !hasQuantity) {
      // Dio acciones para comprar, o dólares para vender.
      final other = said(buy ? 'units' : 'amount_usd') != null;
      return _ask([
        if (!named) 'ticker',
        if (!hasQuantity) buy ? 'amount_usd' : 'units',
      ], named && other ? sharesGuide : askGuide);
    }

    ctx.practiceDraft = PracticeOrderDraft(
      id: _uuid.v4(),
      side: side,
      ticker: ticker,
      amountUsd: amount,
      units: units,
    );
    return AnswerGuide.attach({
      'status': 'ok',
      'practice_order_request': {
        'side': side.name,
        'ticker': ticker,
        if (amount != null) 'amount_usd': amount,
        if (units != null) 'units': units,
        if (all) 'all': true,
      },
    }, okGuide);
  }
}
