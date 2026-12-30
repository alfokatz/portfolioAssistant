import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_order.dart';
import 'package:portfolio_assistant/features/practice_trading/domain/practice_portfolio.dart';
import 'package:portfolio_assistant/features/practice_trading/view/practice_messages.dart';
import 'package:portfolio_assistant/features/practice_trading/view/widgets/practice_label.dart';
import 'package:portfolio_assistant/features/practice_trading/view/widgets/practice_order_view.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/position/ui/widgets/position_primary_button.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/ticker_search_sheet.dart';
import 'package:uuid/uuid.dart';

/// Armar una orden de práctica a mano: qué y cuánto, y después la tarjeta
/// con el precio. [position] = vender esa compra; sin ella, comprar.
class PracticeTradeSheet extends StatefulWidget {
  const PracticeTradeSheet({super.key, this.position});

  final PracticePosition? position;

  static Future<void> show(
    BuildContext context, {
    PracticePosition? position,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => PracticeTradeSheet(position: position),
  );

  @override
  State<PracticeTradeSheet> createState() => _PracticeTradeSheetState();
}

class _PracticeTradeSheetState extends State<PracticeTradeSheet> {
  late final _amount = TextEditingController(
    text:
        widget.position == null
            ? ''
            : AppNumberFormat.shares(
              widget.position!.units,
              maxDecimals: 6,
            ).replaceAll(',', ''),
  );
  String? _ticker;
  String? _error;
  PracticeRequest? _request;

  bool get _buying => widget.position == null;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickTicker() async {
    final picked = await TickerSearchSheet.show(
      context,
      title: 'practice_pick_ticker'.tr(),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _ticker = picked.toUpperCase();
      _error = null;
    });
  }

  void _continue() {
    final value = double.tryParse(_amount.text.trim().replaceAll(',', '.'));
    final position = widget.position;
    final id = const Uuid().v4();
    if (position != null) {
      if (value == null || value <= 0 || value > position.units + 1e-6) {
        setState(
          () =>
              _error = 'practice_error_units'.tr(
                namedArgs: {
                  'max': AppNumberFormat.shares(position.units, maxDecimals: 6),
                },
              ),
        );
        return;
      }
      setState(
        () =>
            _request = PracticeSellRequest(
              id: id,
              origin: PracticeOrigin.screen,
              positionId: position.positionId,
              units: value >= position.units - 1e-6 ? null : value,
            ),
      );
      return;
    }
    final ticker = _ticker;
    if (ticker == null) {
      setState(() => _error = 'practice_pick_ticker'.tr());
      return;
    }
    if (value == null ||
        value < PracticeMessages.minAmountUsd ||
        value > PracticeMessages.maxAmountUsd) {
      setState(() => _error = 'practice_error_amount'.tr());
      return;
    }
    setState(
      () =>
          _request = PracticeBuyRequest(
            id: id,
            origin: PracticeOrigin.screen,
            ticker: ticker,
            amountUsd: value,
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final request = _request;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppDimens.pageHorizontal,
          AppDimens.sp8,
          AppDimens.pageHorizontal,
          AppDimens.sp24,
        ),
        child:
            request == null
                ? _form(context)
                : PracticeOrderView(
                  request: request,
                  onDone: () => Navigator.of(context).pop(),
                ),
      ),
    );
  }

  Widget _form(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const PracticeLabel(),
        const SizedBox(height: AppDimens.sp12),
        Semantics(
          header: true,
          child: Text(
            _buying
                ? 'practice_buy_title'.tr()
                : 'practice_sell_title'.tr(
                  namedArgs: {'ticker': widget.position!.ticker},
                ),
            style: tt.titleLarge?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: AppDimens.sp16),
        if (_buying) ...[
          Semantics(
            button: true,
            child: InkWell(
              onTap: _pickTicker,
              borderRadius: BorderRadius.circular(AppDimens.radiusLg),
              child: InputDecorator(
                isEmpty: _ticker == null,
                decoration: InputDecoration(
                  labelText: 'practice_pick_ticker'.tr(),
                  suffixIcon: const Icon(Icons.search_rounded),
                ),
                child: Text(
                  _ticker ?? '',
                  style: tt.titleMedium?.copyWith(color: colors.textPrimary),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppDimens.sp12),
        ],
        TextField(
          key: const Key('practice_amount'),
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
          ],
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          style: tt.titleMedium?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          decoration: InputDecoration(
            labelText:
                (_buying ? 'practice_amount_label' : 'practice_units_label')
                    .tr(),
            prefixText: _buying ? '\$ ' : null,
            errorText: _error,
            errorMaxLines: 3,
          ),
        ),
        const SizedBox(height: AppDimens.sp16),
        PositionPrimaryButton(
          label: 'practice_see_price'.tr(),
          onPressed: _continue,
        ),
      ],
    );
  }
}
