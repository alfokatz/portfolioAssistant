import 'dart:async';
import 'dart:typed_data';

import 'package:dartz/dartz.dart';
import 'package:file_picker/file_picker.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/networking/error/http_error.dart';
import 'package:portfolio_assistant/domain/repositories/fx_rates.dart';
import 'package:portfolio_assistant/domain/subscription/subscription_policy.dart';
import 'package:portfolio_assistant/domain/use_cases/add_position_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/close_position_use_case.dart';
import 'package:portfolio_assistant/domain/use_cases/get_current_price_use_case.dart';
import 'package:portfolio_assistant/domain/utils/portfolio_calculator.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/features/statement_import/data/first_import_repository.dart';
import 'package:portfolio_assistant/features/statement_import/data/screenshot_shrinker.dart';
import 'package:portfolio_assistant/features/statement_import/data/statement_import_client.dart';
import 'package:portfolio_assistant/features/statement_import/domain/holding_change.dart';
import 'package:portfolio_assistant/features/statement_import/domain/import_pricing.dart';
import 'package:portfolio_assistant/features/statement_import/domain/import_question.dart';
import 'package:portfolio_assistant/features/statement_import/domain/import_row.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/infraestructure/data_sources/yahoo_quote_remote_data_source.dart';
import 'package:portfolio_assistant/infraestructure/repositories/quote_repository_impl.dart';
import 'package:portfolio_assistant/presentation/flows/home/providers/home_provider.dart';
import 'package:uuid/uuid.dart';

/// Un archivo elegido por el usuario.
class PickedStatement {
  const PickedStatement({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

/// Abre el selector de archivos del sistema. `null` si el usuario canceló.
typedef StatementPicker = Future<PickedStatement?> Function();

/// O7: el archivo elegido no se queda en el almacenamiento temporal del
/// teléfono (file_picker lo copia ahí). Ya tenemos los bytes en memoria.
Future<void> _clearPickerTemp() async {
  try {
    await FilePicker.platform.clearTemporaryFiles();
  } catch (_) {
    // Web y escritorio no tienen carpeta temporal del selector.
  }
}

Future<PickedStatement?> _pickWithSystem() async {
  final result = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['csv', 'pdf', 'txt', 'tsv', 'xlsx'],
    withData: true,
  );
  final file = result?.files.singleOrNull;
  final bytes = file?.bytes;
  await _clearPickerTemp();
  if (file == null || bytes == null) return null;
  return PickedStatement(name: file.name, bytes: bytes);
}

final statementPickerProvider = Provider<StatementPicker>(
  (ref) => _pickWithSystem,
);

/// Una captura de la app del bróker (de la galería). Se achica antes de
/// mandarla (ver [ScreenshotShrinker]).
Future<PickedStatement?> _pickImageWithSystem() async {
  final result = await FilePicker.platform.pickFiles(
    type: FileType.image,
    withData: true,
  );
  final file = result?.files.singleOrNull;
  final bytes = file?.bytes;
  await _clearPickerTemp();
  if (file == null || bytes == null) return null;
  return PickedStatement(
    name: file.name,
    bytes: await ScreenshotShrinker.shrink(bytes),
  );
}

final screenshotPickerProvider = Provider<StatementPicker>(
  (ref) => _pickImageWithSystem,
);

/// Cómo trajo la cartera: un archivo, una captura o escribiéndola.
enum ImportOrigin {
  file,
  screenshot,
  note;

  /// El `method` de `portfolio_loaded`.
  String get loadMethod => switch (this) {
    ImportOrigin.file => PortfolioLoadMethod.file,
    ImportOrigin.screenshot => PortfolioLoadMethod.screenshot,
    ImportOrigin.note => PortfolioLoadMethod.note,
  };
}

enum ImportPhase { intro, reading, preview, importing, done }

class StatementImportState {
  const StatementImportState({
    this.phase = ImportPhase.intro,
    this.rows = const [],
    this.source = ImportSource.csv,
    this.warnings = const [],
    this.errorType,
    this.currentPrices = const {},
    this.held = const {},
    this.sellMissing = const {},
    this.positionLimit,
    this.firstImportAvailable = false,
    this.importId = '',
    this.claimFailed = false,
    this.importedCount = 0,
    this.failedTickers = const [],
    this.origin = ImportOrigin.file,
    this.pricing = false,
    this.datesOneByOne = false,
  });

  final ImportPhase phase;
  final List<ImportRow> rows;
  final ImportSource source;
  final List<ImportWarning> warnings;

  /// El último error (`StatementImportException.type`), para mostrarlo en
  /// la pantalla de inicio. `null` si no hubo.
  final String? errorType;

  /// Precio de hoy de cada ticker con cotización (del chequeo de tickers).
  final Map<String, double> currentPrices;

  /// Lo que el usuario ya tiene en la cartera, por ticker.
  final Map<String, HeldHolding> held;

  /// Tickers que tiene y no están en el archivo, marcados para registrarlos
  /// como vendidos.
  final Set<String> sellMissing;

  /// Tickers que el usuario ya tiene en la cartera.
  Set<String> get heldTickers => held.keys.toSet();

  /// Tope de posiciones (distintos tickers) del plan; `null` = sin tope.
  final int? positionLimit;

  /// Free con el cupo de la primera importación completa sin gastar: si
  /// pasa el tope, entra entera (una sola vez).
  final bool firstImportAvailable;

  /// Uno por vista previa: con él se pide el cupo (un reintento es el mismo).
  final String importId;

  /// No se pudo pedir el cupo (sin red): no se importó nada.
  final bool claimFailed;

  final int importedCount;
  final List<String> failedTickers;
  final ImportOrigin origin;

  /// Buscando el precio de cada fecha.
  final bool pricing;

  /// El usuario prefirió contestar las fechas de a una.
  final bool datesOneByOne;

  List<ImportRow> get included => [
    for (final r in rows)
      if (r.included) r,
  ];

  /// Qué hace la importación con [row], comparada con la cartera.
  ImportPlan planFor(ImportRow row) => HoldingDiff.planInGroup(
    row,
    [
      for (final r in rows)
        if (r.ticker == row.ticker && !r.isPurchase && r.included) r,
    ],
    held[row.ticker],
    currentPrices[row.ticker],
  );

  /// Lista para aplicar: una nueva con todos sus datos, o una diferencia
  /// con ticker conocido y precio.
  bool isRowReady(ImportRow row) {
    final plan = planFor(row);
    return plan.action != ImportAction.unchanged &&
        issuesOf(row).isEmpty &&
        (plan.action == ImportAction.add ||
            (row.quote == QuoteCheck.found && plan.price != null));
  }

  /// Lo que falta o hay que confirmar de [row] según lo que se va a hacer con
  /// ella: en una diferencia con la cartera no cuentan la fecha ni el precio
  /// del archivo.
  Set<ImportIssue> issuesOf(ImportRow row) {
    final issues = row.issues;
    if (planFor(row).action == ImportAction.add) return issues;
    return issues.intersection(const {
      ImportIssue.unknownTicker,
      ImportIssue.unit,
      ImportIssue.amountKind,
      ImportIssue.quantity,
      ImportIssue.quantityUnsure,
    });
  }

  /// Lo que Porty tiene que preguntar antes de importar. Vacío mientras
  /// todavía busca precios.
  List<ImportQuestion> get questions =>
      checkingQuotes
          ? const []
          : ImportQuestion.of([
            for (final r in included)
              if (issuesOf(r) case final issues when issues.isNotEmpty)
                (r, issues),
          ], oneByOne: datesOneByOne);

  /// Las que se pueden importar ya.
  List<ImportRow> get ready => [
    for (final r in included)
      if (isRowReady(r)) r,
  ];

  /// Las incluidas a las que les falta algo (las iguales no cuentan).
  int get needsAttention =>
      included
          .where(
            (r) =>
                issuesOf(r).isNotEmpty ||
                (planFor(r).action != ImportAction.unchanged && !isRowReady(r)),
          )
          .length;

  /// Las del archivo que ya coinciden con la cartera.
  int get unchangedCount =>
      rows.where((r) => planFor(r).action == ImportAction.unchanged).length;

  /// Las que cambian una posición que ya tiene (comprar o vender la
  /// diferencia).
  int get changedCount =>
      rows.where((r) {
        final a = planFor(r).action;
        return a == ImportAction.buyMore || a == ImportAction.sell;
      }).length;

  /// Tickers que tiene (en manuales y con precio de hoy) y no aparecen en
  /// el archivo. Solo con un archivo: una captura o lo que escribe pueden
  /// ser solo una parte.
  List<String> get missing {
    if (origin != ImportOrigin.file) return const [];
    final inFile = {for (final r in rows) r.ticker};
    return [
      for (final e in held.entries)
        if (e.value.quantity > 1e-9 &&
            e.value.currentPrice != null &&
            !inFile.contains(e.key))
          e.key,
    ]..sort();
  }

  /// Solo agrega posiciones nuevas (los textos de antes alcanzan).
  bool get onlyAdds =>
      sellMissing.isEmpty &&
      ready.every((r) => planFor(r).action == ImportAction.add);

  /// Movimientos que se van a aplicar.
  int get changesToApply => ready.length + sellMissing.length;

  bool get checkingQuotes =>
      pricing || rows.any((r) => r.included && r.quote == QuoteCheck.pending);

  /// Tickers nuevos (que no tiene) entre las que se van a importar.
  Set<String> get newTickers => {
    for (final r in ready)
      if (!heldTickers.contains(r.ticker)) r.ticker,
  };

  /// Las posiciones que quedarían en la cartera pasan el tope del plan,
  /// tenga o no el cupo de la primera importación. Solo cuenta si suma
  /// tickers nuevos: quien quedó arriba del tope por la primera importación
  /// puede seguir actualizando o vendiendo lo que ya tiene.
  bool get overLimit =>
      positionLimit != null &&
      newTickers.isNotEmpty &&
      heldTickers.length + newTickers.length > positionLimit!;

  /// Importarlas pasaría el tope de posiciones del plan y no hay cupo de
  /// primera importación que lo levante.
  bool get exceedsLimit => overLimit && !firstImportAvailable;

  /// La importación pasa el tope pero entra entera por ser la primera.
  bool get usesFirstImport => overLimit && firstImportAvailable;

  bool get canImport =>
      phase == ImportPhase.preview &&
      changesToApply > 0 &&
      !checkingQuotes &&
      !exceedsLimit;

  StatementImportState copyWith({
    ImportPhase? phase,
    List<ImportRow>? rows,
    ImportSource? source,
    List<ImportWarning>? warnings,
    String? errorType,
    bool clearError = false,
    Map<String, double>? currentPrices,
    Map<String, HeldHolding>? held,
    Set<String>? sellMissing,
    int? positionLimit,
    bool? firstImportAvailable,
    bool? claimFailed,
    int? importedCount,
    List<String>? failedTickers,
    ImportOrigin? origin,
    bool? pricing,
    bool? datesOneByOne,
  }) {
    return StatementImportState(
      phase: phase ?? this.phase,
      rows: rows ?? this.rows,
      source: source ?? this.source,
      warnings: warnings ?? this.warnings,
      errorType: clearError ? null : (errorType ?? this.errorType),
      currentPrices: currentPrices ?? this.currentPrices,
      held: held ?? this.held,
      sellMissing: sellMissing ?? this.sellMissing,
      positionLimit: positionLimit ?? this.positionLimit,
      firstImportAvailable: firstImportAvailable ?? this.firstImportAvailable,
      importId: importId,
      claimFailed: claimFailed ?? this.claimFailed,
      importedCount: importedCount ?? this.importedCount,
      failedTickers: failedTickers ?? this.failedTickers,
      origin: origin ?? this.origin,
      pricing: pricing ?? this.pricing,
      datesOneByOne: datesOneByOne ?? this.datesOneByOne,
    );
  }
}

/// Los cierres y splits de un ticker. Lo que no se consigue queda vacío.
typedef TickerHistoryLoader = Future<TickerHistory> Function(String ticker);

Future<TickerHistory> _noHistory(String ticker) async => const TickerHistory();

/// Importar posiciones desde un CSV o PDF: elegir el archivo, leerlo en el
/// servidor, compararlo con la cartera, corregir la vista previa y aplicar
/// las diferencias como movimientos manuales (compras nuevas, la
/// diferencia comprada o vendida, y lo que ya no está).
class StatementImportNotifier extends StateNotifier<StatementImportState> {
  StatementImportNotifier({
    required StatementImportClient client,
    required StatementPicker pick,
    StatementPicker? pickScreenshot,
    required GetCurrentPriceUseCase getCurrentPrice,
    required AddPositionUseCase addPosition,
    required ClosePositionUseCase closePosition,
    required Map<String, HeldHolding> Function() held,
    required int? Function() positionLimit,
    FirstImportStore? firstImport,
    String Function()? newImportId,
    Future<void> Function(ImportOrigin origin)? onImported,
    DateTime Function()? now,
    FxRates fx = const NoFxRates(),
    TickerHistoryLoader history = _noHistory,
  }) : _client = client,
       _pick = pick,
       _pickScreenshot = pickScreenshot,
       _getCurrentPrice = getCurrentPrice,
       _addPosition = addPosition,
       _closePosition = closePosition,
       _held = held,
       _positionLimit = positionLimit,
       _firstImport = firstImport,
       _newImportId = newImportId ?? (() => const Uuid().v4()),
       _onImported = onImported,
       _now = now ?? DateTime.now,
       _fx = fx,
       _history = history,
       super(const StatementImportState());

  final StatementImportClient _client;
  final StatementPicker _pick;
  final StatementPicker? _pickScreenshot;
  final GetCurrentPriceUseCase _getCurrentPrice;
  final AddPositionUseCase _addPosition;
  final ClosePositionUseCase _closePosition;
  final Map<String, HeldHolding> Function() _held;
  final int? Function() _positionLimit;
  final FirstImportStore? _firstImport;
  final String Function() _newImportId;
  final Future<void> Function(ImportOrigin origin)? _onImported;
  final DateTime Function() _now;
  final FxRates _fx;
  final TickerHistoryLoader _history;

  /// Elige un archivo y lo lee. Si el usuario cancela, no cambia nada.
  Future<void> pickAndRead() => _pickAndRead(_pick, ImportOrigin.file);

  /// Elige una captura de la galería y la lee (con IA).
  Future<void> pickScreenshotAndRead() =>
      _pickAndRead(_pickScreenshot ?? _pick, ImportOrigin.screenshot);

  Future<void> _pickAndRead(StatementPicker pick, ImportOrigin origin) async {
    if (state.phase == ImportPhase.reading) return;
    final PickedStatement? file;
    try {
      file = await pick();
    } catch (_) {
      if (mounted) state = state.copyWith(errorType: 'picker_failed');
      return;
    }
    if (file == null || !mounted) return;
    await read(file, origin: origin);
  }

  Future<void> read(
    PickedStatement file, {
    ImportOrigin origin = ImportOrigin.file,
  }) =>
      _read(() => _client.read(filename: file.name, bytes: file.bytes), origin);

  /// Lo que escribió el usuario ("10 VOO, 2000 dólares en QQQ…"): lo lee la
  /// IA y sale la misma vista previa para revisar.
  Future<void> readNote(String text) {
    if (state.phase == ImportPhase.reading || text.trim().isEmpty) {
      return Future.value();
    }
    return _read(() => _client.readNote(text.trim()), ImportOrigin.note);
  }

  Future<void> _read(
    Future<StatementReadResult> Function() fetch,
    ImportOrigin origin,
  ) async {
    state = state.copyWith(
      phase: ImportPhase.reading,
      clearError: true,
      origin: origin,
    );
    try {
      final result = await fetch();
      if (!mounted) return;
      final held = _held();
      final limit = _positionLimit();
      final firstAvailable = await _firstImportAvailable(limit);
      if (!mounted) return;
      state = StatementImportState(
        phase: ImportPhase.preview,
        // Lo que ya llega de un bróker conectado arranca afuera: el archivo
        // suele ser de ese mismo bróker y se duplicaría.
        rows: [
          for (final r in result.rows)
            r.copyWith(
              included: held[r.ticker]?.broker == null,
              // La plata que se ve en una captura es lo que vale hoy.
              amountKind:
                  origin == ImportOrigin.screenshot && r.amount != null
                      ? r.amountKind ?? AmountKind.currentValue
                      : r.amountKind,
            ),
        ],
        source: result.source,
        warnings: result.warnings,
        held: held,
        positionLimit: limit,
        firstImportAvailable: firstAvailable,
        importId: _newImportId(),
        origin: origin,
      );
      unawaited(checkQuotes());
    } on StatementImportException catch (e) {
      if (!mounted) return;
      state = state.copyWith(phase: ImportPhase.intro, errorType: e.type);
    }
  }

  /// Solo un plan con tope necesita saber si le queda la primera importación
  /// completa. Si no se puede saber, rige el tope (falla cerrado).
  Future<bool> _firstImportAvailable(int? limit) async {
    final store = _firstImport;
    if (limit == null || store == null) return false;
    try {
      return await store.isAvailable();
    } on FirstImportUnavailable {
      return false;
    }
  }

  /// Filas que el usuario pasó a mano de `AAPL.BA` a `AAPL`: es lo que él
  /// dice, no se vuelven a cambiar.
  final _notCedears = <int>{};

  /// En Argentina, una acción de EE. UU. comprada en pesos es un CEDEAR: una
  /// fracción de la acción, que cotiza en Buenos Aires con el mismo símbolo.
  /// Si existe (`AAPL.BA`), la fila pasa a ese ticker; contarla como `AAPL`
  /// la valuaría muchas veces de más.
  Future<void> _resolveCedears() async {
    final candidates = {
      for (final r in state.rows)
        if (r.quote == QuoteCheck.pending &&
            r.currency == 'ARS' &&
            !_notCedears.contains(r.id) &&
            RegExp(r'^[A-Z0-9]{1,6}$').hasMatch(r.ticker))
          r.ticker,
    };
    if (candidates.isEmpty) return;
    final found = <String, double>{};
    await Future.wait([
      for (final t in candidates)
        () async {
          final price = await _priceOf('$t.BA');
          if (price != null) found[t] = price;
        }(),
    ]);
    if (!mounted || found.isEmpty) return;
    state = state.copyWith(
      rows: [
        for (final r in state.rows)
          r.currency == 'ARS' &&
                  r.quote == QuoteCheck.pending &&
                  !_notCedears.contains(r.id) &&
                  found.containsKey(r.ticker)
              ? r.copyWith(ticker: '${r.ticker}.BA')
              : r,
      ],
    );
  }

  /// Pasa a dólares los precios que el archivo trae en otra moneda, con el
  /// cambio del día de la compra (sin fecha, el de hoy: se rehace cuando la
  /// ponga). Sin tipo de cambio, el precio queda por completar.
  Future<void> _convertPrices() async {
    final out = <int, (ImportRow, ImportRow)>{};
    await Future.wait([
      for (final r in state.rows)
        if (r.filePrice != null)
          () async {
            out[r.id] = (r, await _converted(r));
          }(),
    ]);
    if (!mounted || out.isEmpty) return;
    state = state.copyWith(
      rows: [
        for (final r in state.rows)
          // Si mientras tanto la corrigió a mano, manda lo suyo.
          if (out[r.id] case (
            final before,
            final after,
          ) when _sameFacts(before, r))
            after.copyWith(included: r.included)
          else
            r,
      ],
    );
  }

  Future<ImportRow> _converted(ImportRow r) async {
    final currency = r.currency ?? await _fx.currencyOf(r.ticker);
    if (currency == null || r.filePrice == null) return r;
    var paid = r.filePrice!;
    final rate = await _fx.unitsPerUsd(currency, on: r.purchaseDate ?? _now());
    // En Londres cotizan en peniques y el archivo no dijo si el precio está en
    // peniques o en libras: vale lo que se parezca al precio de hoy.
    if (r.currency == null &&
        rate != null &&
        const {'GBP', 'ZAR', 'ILS'}.contains(currency)) {
      final today = await _priceOf(r.ticker);
      if (today != null && paid / rate > today * 10) paid /= 100;
    }
    return r.copyWith(
      purchasePrice:
          rate == null || rate <= 0
              ? null
              : (paid / rate * 1e8).roundToDouble() / 1e8,
      currency: currency,
    );
  }

  /// Busca la cotización de cada ticker pendiente (de a pocos a la vez) y
  /// pasa a dólares lo que haga falta.
  Future<void> checkQuotes() async {
    final run = ++_run;
    state = state.copyWith(pricing: true);
    try {
      await _checkQuotes();
      if (mounted) await _settle();
    } finally {
      // Si mientras tanto empezó otra búsqueda, termina ella.
      if (mounted && run == _run) state = state.copyWith(pricing: false);
    }
  }

  int _run = 0;

  Future<void> _checkQuotes() async {
    await _resolveCedears();
    if (!mounted) return;
    await _convertPrices();
    if (!mounted) return;
    final pending =
        {
          for (final r in state.rows)
            if (r.quote == QuoteCheck.pending) r.ticker,
        }.toList();
    const batch = 6;
    for (var i = 0; i < pending.length; i += batch) {
      final slice = pending.skip(i).take(batch).toList();
      final prices = await Future.wait(slice.map(_priceOf));
      if (!mounted) return;
      final found = <String, double>{};
      final missing = <String>{};
      for (var j = 0; j < slice.length; j++) {
        final p = prices[j];
        if (p != null) {
          found[slice[j]] = p;
        } else {
          missing.add(slice[j]);
        }
      }
      state = state.copyWith(
        currentPrices: {...state.currentPrices, ...found},
        rows: [
          for (final r in state.rows)
            if (r.quote != QuoteCheck.pending)
              r
            else if (found.containsKey(r.ticker))
              r.copyWith(quote: QuoteCheck.found)
            else if (missing.contains(r.ticker))
              r.copyWith(quote: QuoteCheck.notFound)
            else
              r,
        ],
      );
    }
  }

  /// Pone a cada fila lo que sale de su fecha (ver [ImportPricing]).
  Future<void> _settle() async {
    final rows = [
      for (final r in state.rows)
        if (r.quote == QuoteCheck.found) r,
    ];
    final done = <int, (ImportRow, ImportRow)>{};
    await Future.wait([
      for (final r in rows)
        () async {
          done[r.id] = (r, await _settled(r));
        }(),
    ]);
    if (!mounted) return;
    state = state.copyWith(
      rows: [
        for (final r in state.rows)
          // Si mientras tanto la corrigió, la búsqueda que arrancó con esa
          // corrección pone lo suyo.
          if (done[r.id] case (
            final before,
            final after,
          ) when _sameFacts(before, r))
            after.copyWith(included: r.included)
          else
            r,
      ],
    );
  }

  /// La fila no cambió en nada de lo que se usó para calcular (tildarla o
  /// destildarla no cuenta).
  static bool _sameFacts(ImportRow a, ImportRow b) =>
      identical(a, b) ||
      (a.ticker == b.ticker &&
          a.quantity == b.quantity &&
          a.purchasePrice == b.purchasePrice &&
          a.purchaseDate == b.purchaseDate &&
          a.currency == b.currency &&
          a.filePrice == b.filePrice &&
          a.amount == b.amount &&
          a.amountKind == b.amountKind &&
          a.priceFromDate == b.priceFromDate &&
          a.priceConfirmed == b.priceConfirmed &&
          a.splitConfirmed == b.splitConfirmed &&
          a.dateApprox == b.dateApprox &&
          a.altDate == b.altDate &&
          a.unclearNumber == b.unclearNumber &&
          a.quantityUnsure == b.quantityUnsure &&
          a.quote == b.quote);

  Future<ImportRow> _settled(ImportRow r) async {
    TickerHistory history;
    try {
      history = await _history(r.ticker);
    } catch (_) {
      history = const TickerHistory();
    }
    double? rate = 1;
    if (r.usesAmount && r.hasForeignCurrency) {
      rate = await _fx.unitsPerUsd(
        r.currency!,
        on: r.amountKind == AmountKind.invested ? r.purchaseDate : null,
      );
    }
    return ImportPricing.settle(
      r,
      TickerHistory(
        candles: history.candles,
        splits: history.splits,
        today: state.currentPrices[r.ticker] ?? await _priceOf(r.ticker),
      ),
      today: _now(),
      amountRate: rate,
      asksSplits: state.origin == ImportOrigin.note,
    );
  }

  Future<double?> _priceOf(String ticker) async {
    try {
      final result = await _getCurrentPrice(
        params: PortfolioCalculator.toYahooFinanceSymbol(ticker),
      );
      return result.fold<double?>((_) => null, (p) => p > 0 ? p : null);
    } catch (_) {
      return null;
    }
  }

  void toggle(int id) {
    _replace(id, (r) => r.copyWith(included: !r.included));
  }

  /// Cambia una fila (una corrección o la respuesta a una pregunta) y vuelve
  /// a calcular lo que dependía de lo que cambió: el precio de esa fecha, el
  /// tipo de cambio, la cantidad de un monto.
  Future<void> updateRow(int id, ImportRow Function(ImportRow row) change) {
    _replace(id, change);
    return checkQuotes();
  }

  /// Guarda lo corregido en la hoja de una fila.
  Future<void> saveRow(ImportRow row) {
    final before = state.rows.where((r) => r.id == row.id).firstOrNull;
    if (before != null && before.ticker == '${row.ticker}.BA') {
      _notCedears.add(row.id);
    }
    return updateRow(row.id, (_) => row);
  }

  /// Cómo quedaría [draft] con su fecha y su ticker, sin guardarla: la hoja
  /// de corrección muestra el precio de la fecha apenas la elige.
  Future<ImportRow> preview(ImportRow draft) async {
    var r = draft;
    if (r.quote != QuoteCheck.found) {
      final known =
          state.currentPrices.containsKey(r.ticker) ||
          await _priceOf(r.ticker) != null;
      r = r.copyWith(quote: known ? QuoteCheck.found : QuoteCheck.notFound);
      if (!known) return r;
    }
    if (r.filePrice != null) r = await _converted(r);
    return _settled(r);
  }

  // --- Respuestas a las preguntas ------------------------------------------

  /// [swap]: la otra lectura (mes/día) es la correcta, en todas.
  Future<void> answerDateOrder({required bool swap}) {
    state = state.copyWith(
      rows: [
        for (final r in state.rows)
          if (r.altDate case final alt?)
            swap ? r.withDate(alt) : r.copyWith(altDate: null)
          else
            r,
      ],
    );
    return checkQuotes();
  }

  /// La misma fecha para todas las que no la tienen.
  Future<void> setMissingDates(DateTime date) {
    state = state.copyWith(
      rows: [
        for (final r in state.rows)
          r.purchaseDate == null && r.dateHint == null ? r.withDate(date) : r,
      ],
    );
    return checkQuotes();
  }

  void askDatesOneByOne() => state = state.copyWith(datesOneByOne: true);

  /// No se acuerda: se cuentan desde hoy (o desde el medio del período que
  /// dijo). Lo eligió el usuario; la fila lo aclara.
  Future<void> forgotDate(Iterable<int> ids) {
    final now = _now();
    final today = DateTime(now.year, now.month, now.day);
    state = state.copyWith(
      rows: [
        for (final r in state.rows)
          ids.contains(r.id) && r.purchaseDate == null
              ? r.withDate(r.dateHint?.middle ?? today, approx: true)
              : r,
      ],
    );
    return checkQuotes();
  }

  /// Marca o desmarca un ticker que no está en el archivo para
  /// registrarlo como vendido.
  void toggleMissing(String ticker) {
    final next = {...state.sellMissing};
    if (!next.remove(ticker)) next.add(ticker);
    state = state.copyWith(sellMissing: next);
  }

  /// Aplica lo listo como movimientos manuales, uno por uno: las nuevas se
  /// agregan, las diferencias se compran o venden (FIFO, como el resto de
  /// la app) con fecha de hoy, y lo marcado que ya no está se vende entero
  /// al precio de hoy. Lo que falla queda en
  /// [StatementImportState.failedTickers].
  Future<void> importReady() async {
    if (!state.canImport) return;
    final snapshot = state;
    // La fase cambia antes de pedir el cupo: un segundo toque mientras
    // espera la red no vuelve a importar.
    state = state.copyWith(phase: ImportPhase.importing);
    if (snapshot.usesFirstImport && !await _claimFirstImport()) {
      if (mounted) state = state.copyWith(phase: ImportPhase.preview);
      return;
    }
    final now = _now();
    final today = DateTime(now.year, now.month, now.day);
    var imported = 0;
    final failed = <String>[];
    for (final r in snapshot.ready) {
      final plan = snapshot.planFor(r);
      final Either<HttpError, Object> result = switch (plan.action) {
        ImportAction.add || ImportAction.unchanged => await _addPosition(
          params: AddPositionParams(
            ticker: r.ticker,
            quantity: r.quantity,
            purchasePrice: r.purchasePrice!,
            purchaseDate: r.purchaseDate!,
          ),
        ),
        ImportAction.buyMore => await _addPosition(
          params: AddPositionParams(
            ticker: r.ticker,
            quantity: plan.quantity,
            purchasePrice: plan.price!,
            purchaseDate: today,
          ),
        ),
        ImportAction.sell => await _sell(
          r.ticker,
          plan.quantity,
          plan.price!,
          today,
        ),
      };
      result.fold((_) => failed.add(r.ticker), (_) => imported++);
    }
    for (final ticker in snapshot.sellMissing) {
      final h = snapshot.held[ticker];
      if (h == null || h.currentPrice == null) continue;
      final result = await _sell(ticker, h.quantity, h.currentPrice!, today);
      result.fold((_) => failed.add(ticker), (_) => imported++);
    }
    if (imported > 0) await _onImported?.call(state.origin);
    if (!mounted) return;
    state = state.copyWith(
      phase: ImportPhase.done,
      importedCount: imported,
      failedTickers: failed,
    );
  }

  /// Pide el cupo de la primera importación antes de escribir nada. `false`
  /// si no hay que importar: el cupo ya se gastó (vuelve el tope) o no hubo
  /// red (falla cerrado, se puede reintentar).
  Future<bool> _claimFirstImport() async {
    final store = _firstImport;
    final current = state;
    state = current.copyWith(claimFailed: false);
    try {
      final claim = await store!.claim(
        importId: current.importId,
        origin: current.origin.name,
        positions: current.heldTickers.length + current.newTickers.length,
      );
      if (!mounted) return false;
      if (claim == FirstImportClaim.granted) return true;
      state = state.copyWith(firstImportAvailable: false);
    } on FirstImportUnavailable {
      if (mounted) state = state.copyWith(claimFailed: true);
    }
    return false;
  }

  /// Vuelve al inicio (elegir otro archivo).
  void reset() {
    state = const StatementImportState();
  }

  /// Con el ticker (no un lote) el repositorio vende FIFO entre las
  /// compras manuales.
  Future<Either<HttpError, Object>> _sell(
    String ticker,
    double quantity,
    double price,
    DateTime date,
  ) => _closePosition(
    params: ClosePositionParams(
      positionId: ticker,
      quantity: quantity,
      closePrice: price,
      closeDate: date,
    ),
  );

  void _replace(int id, ImportRow Function(ImportRow) change) {
    state = state.copyWith(
      rows: [for (final r in state.rows) r.id == id ? change(r) : r],
    );
  }
}

final statementImportProvider = StateNotifierProvider.autoDispose<
  StatementImportNotifier,
  StatementImportState
>(
  (ref) => StatementImportNotifier(
    client: ref.watch(statementImportClientProvider),
    pick: ref.watch(statementPickerProvider),
    pickScreenshot: ref.watch(screenshotPickerProvider),
    getCurrentPrice: ref.watch(getCurrentPriceUseCaseProvider),
    addPosition: ref.watch(addPositionUseCaseProvider),
    closePosition: ref.watch(closePositionUseCaseProvider),
    held:
        () => HeldHolding.fromLots(
          ref.read(homeProvider).summary?.lots ?? const [],
        ),
    positionLimit:
        () => SubscriptionPolicy.positionLimit(
          ref.read(subscriptionProvider).tier,
        ),
    firstImport: ref.watch(firstImportRepositoryProvider),
    fx: ref.watch(fxRatesProvider),
    history: (ticker) async {
      final candles = await ref
          .read(quoteRepositoryProvider)
          .getHistoricalDaily(ticker);
      return TickerHistory(
        candles: candles.getOrElse(() => const []),
        splits:
            await ref.read(stockSplitsProvider)?.splitsOf(ticker) ?? const [],
      );
    },
    onImported: (origin) {
      // Si era la primera carga, la Home la registra con el camino (archivo,
      // captura o escrita).
      ref.read(portfolioLoadMethodProvider.notifier).state = origin.loadMethod;
      return ref.read(homeProvider.notifier).refresh(silent: true);
    },
  ),
);
