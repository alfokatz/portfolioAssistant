import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/statement_import/domain/import_row.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/position/ui/widgets/position_primary_button.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_says.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/segmented_choice.dart';
import 'package:portfolio_assistant/shared/utils/user_number.dart';

/// Corregir una fila de la vista previa: ticker, cantidad (o monto), fecha y
/// precio. Al cambiar la fecha, el precio pasa a ser el de ese día.
class ImportRowEditSheet extends StatefulWidget {
  const ImportRowEditSheet({super.key, required this.row, this.quote});

  final ImportRow row;

  /// Cómo queda la fila con su ticker y su fecha: el precio de ese día y las
  /// acciones que compraba el monto.
  final Future<ImportRow> Function(ImportRow draft)? quote;

  static Future<void> show(
    BuildContext context, {
    required ImportRow row,
    required ValueChanged<ImportRow> onSave,
    Future<ImportRow> Function(ImportRow draft)? quote,
  }) async {
    final edited = await showModalBottomSheet<ImportRow>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => ImportRowEditSheet(row: row, quote: quote),
    );
    if (edited != null) onSave(edited);
  }

  @override
  State<ImportRowEditSheet> createState() => _ImportRowEditSheetState();
}

class _ImportRowEditSheetState extends State<ImportRowEditSheet> {
  /// La fila con lo que ya se confirmó (fecha, precio de ese día). Lo que se
  /// está escribiendo vive en los campos hasta guardar.
  late ImportRow _row = widget.row;
  late bool _byAmount = _row.usesAmount;
  late final _ticker = TextEditingController(text: _row.ticker);
  late final _quantity = TextEditingController(
    text: _plain(
      _byAmount ? _row.amount! : _row.unclearNumber ?? _row.quantity,
    ),
  );
  late final _price = TextEditingController(text: _plain(_row.purchasePrice));
  final _tickerFocus = FocusNode();

  bool _typedQuantity = false;

  /// Escribió el precio acá: no se lo pisa al cambiar la fecha.
  bool _typedPrice = false;
  bool _loading = false;
  int _request = 0;
  String? _error;

  static String _plain(double? v) {
    if (v == null || v <= 0) return '';
    final s = v.toStringAsFixed(8);
    return s.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  @override
  void initState() {
    super.initState();
    _tickerFocus.addListener(() {
      final next = _ticker.text.trim().toUpperCase();
      if (_tickerFocus.hasFocus || next.isEmpty || next == _row.ticker) return;
      _refresh(_row.withTicker(next));
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    _quantity.dispose();
    _price.dispose();
    _tickerFocus.dispose();
    super.dispose();
  }

  AmountKind get _kind => _row.amountKind ?? AmountKind.invested;

  /// Busca el precio que corresponde a [next].
  Future<void> _refresh(ImportRow next) async {
    final id = ++_request;
    setState(() {
      _row = next;
      _error = null;
      _loading = widget.quote != null;
      if (!_typedPrice) _price.text = _plain(next.purchasePrice);
    });
    final quote = widget.quote;
    if (quote == null) return;
    var settled = next;
    try {
      settled = await quote(next);
    } catch (_) {
      // Sin precio: el campo queda para escribirlo.
    }
    if (!mounted || id != _request) return;
    setState(() {
      _row = settled;
      _loading = false;
      if (!_typedPrice) _price.text = _plain(settled.purchasePrice);
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showImportDatePicker(
      context,
      initial: _row.purchaseDate ?? _row.dateHint?.middle ?? now,
    );
    if (picked != null && mounted) await _refresh(_row.withDate(picked));
  }

  void _setMode(bool byAmount) {
    if (byAmount == _byAmount) return;
    // Cambiar de modo deja el número: suele ser el mismo mal leído.
    setState(() {
      _byAmount = byAmount;
      _typedQuantity = true;
      _error = null;
    });
  }

  void _usePriceOfDate() => setState(() {
    _typedPrice = false;
    _row = _row.withPriceOfDate();
    _price.text = _plain(_row.purchasePrice);
  });

  /// Las acciones que salen del monto escrito, o `null` si falta algo.
  double? get _sharesOfAmount {
    final amount = parseUserNumber(_quantity.text);
    if (amount == null || amount <= 0) return null;
    if (_kind == AmountKind.currentValue || _row.hasForeignCurrency) {
      // El precio de hoy (y el cambio) ya están en la cuenta anterior.
      final before = _row.amount;
      return before == null || before <= 0 || !(_row.quantity > 0)
          ? null
          : _row.quantity * amount / before;
    }
    final price = parseUserNumber(_price.text);
    return price == null || price <= 0 ? null : amount / price;
  }

  void _save() {
    final ticker = _ticker.text.trim().toUpperCase();
    final number = parseUserNumber(_quantity.text);
    final price = parseUserNumber(_price.text);
    final hasPrice = _price.text.trim().isNotEmpty;
    final error =
        ticker.isEmpty
            ? 'import_edit_error_ticker'
            : number == null || number <= 0
            ? (_byAmount
                ? 'import_edit_error_amount'
                : 'import_edit_error_quantity')
            : hasPrice && (price == null || price <= 0)
            ? 'import_edit_error_price'
            : null;
    if (error != null) {
      setState(() => _error = error.tr());
      return;
    }
    var r = _row.withTicker(ticker);
    if (_byAmount) {
      if (_typedQuantity || !r.usesAmount) r = r.withAmount(number!, _kind);
    } else if (_typedQuantity || r.unclearNumber != null || r.usesAmount) {
      r = r.withQuantity(number!);
    }
    if (_typedPrice) r = hasPrice ? r.withPrice(price!) : r.withPriceOfDate();
    // Lo miró y lo guardó: ya no hay que preguntarlo.
    Navigator.of(context).pop(
      r.copyWith(
        quantityUnsure: false,
        altDate: null,
        amountKind: r.usesAmount ? _kind : null,
        priceConfirmed: r.priceConfirmed || (r.priceOdd && !r.priceFromDate),
      ),
    );
  }

  bool get _needsFix =>
      _row.quote == QuoteCheck.notFound ||
      _row.purchaseDate == null ||
      (_row.purchasePrice == null && !_loading);

  String get _portyMessage {
    if (_row.quote == QuoteCheck.notFound) {
      return 'import_edit_porty_ticker'.tr(namedArgs: {'ticker': _row.ticker});
    }
    if (_row.purchaseDate == null) return 'import_edit_porty_date'.tr();
    if (_row.purchasePrice == null && !_loading && !_typedPrice) {
      return 'import_edit_porty_price'.tr();
    }
    return 'import_edit_porty_review'.tr();
  }

  /// De dónde sale el precio que se ve.
  String? get _priceHelp {
    if (_loading) return 'import_edit_price_loading'.tr();
    final date = _row.purchaseDate;
    if (_typedPrice || date == null) return null;
    if (_row.purchasePrice == null) return 'import_edit_price_unknown'.tr();
    if (!_row.priceFromDate) return null;
    return DateUtils.isSameDay(date, DateTime.now())
        ? 'import_edit_price_today'.tr()
        : 'import_edit_price_close'.tr(
          namedArgs: {'date': DateFormat.yMMMd().format(date)},
        );
  }

  /// El precio de la fecha, si el que está puesto es otro.
  double? get _otherPrice {
    final close = _row.closeOnDate;
    if (_loading || close == null) return null;
    final shown = parseUserNumber(_price.text);
    return shown != null && (shown - close).abs() < 0.005 ? null : close;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final numberFormatters = [
      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppDimens.pageHorizontal,
            0,
            AppDimens.pageHorizontal,
            AppDimens.sp16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Porty dice qué no pudo leer de esta fila (o que revise lo
              // que leyó); debajo, de qué posición se trata.
              PortySays(
                messageKey: 'edit',
                mood:
                    _needsFix
                        ? PortyAvatarState.concerned
                        : PortyAvatarState.idle,
                message: Semantics(header: true, child: Text(_portyMessage)),
                footnote: Text(
                  _row.name == null
                      ? _row.ticker
                      : '${_row.ticker} · ${_row.name}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: AppDimens.sp20),
              TextField(
                controller: _ticker,
                focusNode: _tickerFocus,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: 'import_edit_ticker'.tr(),
                  helperText: 'import_edit_ticker_help'.tr(),
                  helperMaxLines: 2,
                ),
              ),
              const SizedBox(height: AppDimens.sp20),
              SegmentedChoice<bool>(
                options: [
                  (value: false, label: 'import_edit_shares'.tr()),
                  (
                    value: true,
                    label:
                        _row.hasForeignCurrency
                            ? _row.currency!
                            : 'import_edit_money'.tr(),
                  ),
                ],
                selected: _byAmount,
                onChanged: _setMode,
              ),
              const SizedBox(height: AppDimens.sp12),
              TextField(
                controller: _quantity,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: numberFormatters,
                onChanged: (_) => setState(() => _typedQuantity = true),
                decoration: InputDecoration(
                  labelText:
                      !_byAmount
                          ? 'import_edit_quantity'.tr()
                          : _kind == AmountKind.invested
                          ? 'import_edit_amount'.tr()
                          : 'import_edit_amount_now'.tr(),
                  prefixText:
                      _byAmount && !_row.hasForeignCurrency ? '\$ ' : null,
                  helperText:
                      !_byAmount
                          ? null
                          : switch (_sharesOfAmount) {
                            final n? => 'import_edit_amount_result'.tr(
                              namedArgs: {
                                'quantity': AppNumberFormat.shares(n),
                              },
                            ),
                            null when _row.purchaseDate == null =>
                              'import_edit_amount_pending'.tr(),
                            _ => null,
                          },
                  helperMaxLines: 2,
                ),
              ),
              const SizedBox(height: AppDimens.sp12),
              InkWell(
                onTap: _pickDate,
                borderRadius: BorderRadius.circular(AppDimens.radiusMd),
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: 'import_edit_date'.tr(),
                    suffixIcon: const Icon(Icons.calendar_today_outlined),
                  ),
                  child: Text(
                    _row.purchaseDate == null
                        ? 'import_edit_date_missing'.tr()
                        : DateFormat.yMMMd().format(_row.purchaseDate!),
                  ),
                ),
              ),
              const SizedBox(height: AppDimens.sp12),
              TextField(
                controller: _price,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: numberFormatters,
                onChanged: (_) => setState(() => _typedPrice = true),
                decoration: InputDecoration(
                  labelText: 'import_edit_price'.tr(),
                  prefixText: '\$ ',
                  helperText: _priceHelp,
                  helperMaxLines: 2,
                ),
              ),
              if (_otherPrice case final close?)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: _usePriceOfDate,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, AppDimens.touchTarget),
                    ),
                    child: Text(
                      'import_edit_price_use'.tr(
                        namedArgs: {'price': AppNumberFormat.money(close)},
                      ),
                    ),
                  ),
                ),
              if (_error != null) ...[
                const SizedBox(height: AppDimens.sp12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: tt.bodySmall?.copyWith(color: colors.loss),
                  ),
                ),
              ],
              const SizedBox(height: AppDimens.sp20),
              PositionPrimaryButton(
                label: 'import_edit_save'.tr(),
                onPressed: _loading ? null : _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// El día de una compra: nunca después de hoy.
Future<DateTime?> showImportDatePicker(
  BuildContext context, {
  required DateTime initial,
}) {
  final now = DateTime.now();
  return showDatePicker(
    context: context,
    initialDate: initial.isAfter(now) ? now : initial,
    firstDate: DateTime(1990),
    lastDate: now,
  );
}
