import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_haptics_service.dart';
import 'package:portfolio_assistant/features/statement_import/domain/import_pricing.dart';
import 'package:portfolio_assistant/features/statement_import/domain/import_question.dart';
import 'package:portfolio_assistant/features/statement_import/domain/import_row.dart';
import 'package:portfolio_assistant/features/statement_import/providers/statement_import_provider.dart';
import 'package:portfolio_assistant/features/statement_import/view/import_row_edit_sheet.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/loading/button_spinner.dart';

/// Un monto en la moneda en que lo dijo.
String importAmount(ImportRow row, double amount) =>
    row.hasForeignCurrency
        ? '${AppNumberFormat.shares(amount)} ${row.currency}'
        : AppNumberFormat.wholeMoney(amount);

/// Lo que Porty necesita saber antes de importar, de a una pregunta y con
/// las respuestas para tocar. Mientras calcula lo que cambió con la
/// respuesta, queda la última pregunta apagada: la lista no salta.
class ImportQuestionCard extends ConsumerStatefulWidget {
  const ImportQuestionCard({
    super.key,
    required this.state,
    required this.onEdit,
  });

  final StatementImportState state;

  /// Abre la corrección de una fila.
  final ValueChanged<ImportRow> onEdit;

  @override
  ConsumerState<ImportQuestionCard> createState() => _ImportQuestionCardState();
}

class _ImportQuestionCardState extends ConsumerState<ImportQuestionCard> {
  ImportQuestion? _shown;
  int _count = 0;

  StatementImportNotifier get _notifier =>
      ref.read(statementImportProvider.notifier);

  Future<DateTime?> _askDate(ImportRow row) => showImportDatePicker(
    context,
    initial: row.dateHint?.middle ?? DateTime.now(),
  );

  static String _day(DateTime date) => DateFormat.yMMMd().format(date);

  static String _tickers(List<ImportRow> rows) {
    final all = {for (final r in rows) r.ticker}.toList();
    return all.length <= 4
        ? all.join(', ')
        : '${all.take(3).join(', ')} +${all.length - 3}';
  }

  static String _dateText(ImportRow row) {
    final hint = row.dateHint;
    if (hint == null) {
      return 'import_ask_date'.tr(namedArgs: {'ticker': row.ticker});
    }
    if (hint.isOneMonth || hint.isWholeYear) {
      return 'import_ask_date_year'.tr(
        namedArgs: {
          'ticker': row.ticker,
          'period':
              hint.isOneMonth
                  ? DateFormat.yMMMM().format(hint.from)
                  : '${hint.from.year}',
        },
      );
    }
    return 'import_ask_date_range'.tr(
      namedArgs: {
        'ticker': row.ticker,
        'from': _day(hint.from),
        'to': _day(hint.to),
      },
    );
  }

  String _text(ImportQuestion q) {
    final row = q.row;
    final ticker = row.ticker;
    final number =
        row.amount != null && row.usesAmount
            ? importAmount(row, row.amount!)
            : AppNumberFormat.shares(row.unclearNumber ?? row.quantity);
    switch (q.kind) {
      case ImportQuestionKind.dateOrder:
        return 'import_ask_date_order'.tr(
          namedArgs: {
            'ticker': ticker,
            'a': _day(row.purchaseDate!),
            'b': _day(row.altDate!),
          },
        );
      case ImportQuestionKind.dates:
        return 'import_ask_dates'.tr(namedArgs: {'tickers': _tickers(q.rows)});
      case ImportQuestionKind.date:
        return _dateText(row);
      case ImportQuestionKind.ticker:
        return 'import_ask_ticker'.tr(namedArgs: {'ticker': ticker});
      case ImportQuestionKind.unit:
        return 'import_ask_unit'.tr(
          namedArgs: {'ticker': ticker, 'number': number},
        );
      case ImportQuestionKind.amountKind:
        return 'import_ask_amount_kind'.tr(
          namedArgs: {'ticker': ticker, 'amount': number},
        );
      case ImportQuestionKind.quantity:
        return 'import_ask_quantity'.tr(namedArgs: {'ticker': ticker});
      case ImportQuestionKind.quantityUnsure:
        return 'import_ask_unsure'.tr(
          namedArgs: {'ticker': ticker, 'number': number},
        );
      case ImportQuestionKind.split:
        final ratio = row.splitFactor;
        final whole = ratio > 1 && ratio == ratio.roundToDouble();
        return (whole ? 'import_ask_split' : 'import_ask_split_unknown').tr(
          namedArgs: {
            'ticker': ticker,
            'ratio': AppNumberFormat.shares(ratio),
            'number': AppNumberFormat.shares(row.quantity),
          },
        );
      case ImportQuestionKind.price:
        return 'import_ask_price'.tr(namedArgs: {'ticker': ticker});
      case ImportQuestionKind.priceOdd:
        return 'import_ask_price_odd'.tr(
          namedArgs: {
            'date': _day(row.purchaseDate!),
            'ticker': ticker,
            'close': AppNumberFormat.money(row.closeOnDate ?? 0),
            'price': AppNumberFormat.money(row.purchasePrice!),
          },
        );
    }
  }

  List<(String, VoidCallback)> _answers(ImportQuestion q) {
    final row = q.row;
    void change(ImportRow Function(ImportRow r) f) =>
        _notifier.updateRow(row.id, f);
    void edit() => widget.onEdit(row);
    switch (q.kind) {
      case ImportQuestionKind.dateOrder:
        return [
          (
            _day(row.purchaseDate!),
            () => _notifier.answerDateOrder(swap: false),
          ),
          (_day(row.altDate!), () => _notifier.answerDateOrder(swap: true)),
        ];
      case ImportQuestionKind.dates:
        return [
          (
            'import_ask_same_date'.tr(),
            () async {
              final date = await _askDate(row);
              if (date != null) await _notifier.setMissingDates(date);
            },
          ),
          ('import_ask_one_by_one'.tr(), _notifier.askDatesOneByOne),
          (
            'import_ask_forgot'.tr(),
            () => _notifier.forgotDate([for (final r in q.rows) r.id]),
          ),
        ];
      case ImportQuestionKind.date:
        final hint = row.dateHint;
        return [
          (
            'import_ask_pick_date'.tr(),
            () async {
              final date = await _askDate(row);
              if (date != null) change((r) => r.withDate(date));
            },
          ),
          (
            hint == null
                ? 'import_ask_forgot'.tr()
                : 'import_ask_forgot_hint'.tr(
                  namedArgs: {'date': _day(hint.middle)},
                ),
            () => _notifier.forgotDate([row.id]),
          ),
        ];
      case ImportQuestionKind.ticker:
        return [
          ('import_ask_fix'.tr(), edit),
          ('import_ask_leave_out'.tr(), () => _notifier.toggle(row.id)),
        ];
      case ImportQuestionKind.unit:
        final n = row.unclearNumber!;
        return [
          ('import_ask_shares'.tr(), () => change((r) => r.withQuantity(n))),
          (
            'import_ask_dollars'.tr(),
            () => change(
              (r) => r.copyWith(
                amount: n,
                // Con una fecha de compra, es lo que puso ese día.
                amountKind:
                    r.isPurchase || r.purchaseDate != null || r.dateHint != null
                        ? AmountKind.invested
                        : null,
                quantityFromAmount: true,
                unclearNumber: null,
              ),
            ),
          ),
        ];
      case ImportQuestionKind.amountKind:
        return [
          (
            'import_ask_invested'.tr(),
            () => change((r) => r.copyWith(amountKind: AmountKind.invested)),
          ),
          (
            'import_ask_now'.tr(),
            () =>
                change((r) => r.copyWith(amountKind: AmountKind.currentValue)),
          ),
        ];
      case ImportQuestionKind.quantity:
        return [
          ('import_ask_complete'.tr(), edit),
          ('import_ask_leave_out'.tr(), () => _notifier.toggle(row.id)),
        ];
      case ImportQuestionKind.quantityUnsure:
        return [
          (
            'import_ask_ok'.tr(),
            () => change((r) => r.copyWith(quantityUnsure: false)),
          ),
          ('import_ask_change'.tr(), edit),
        ];
      case ImportQuestionKind.split:
        return [
          ('import_ask_bought'.tr(), () => change(ImportPricing.applySplit)),
          (
            'import_ask_have'.tr(),
            () => change((r) => r.copyWith(splitConfirmed: true)),
          ),
        ];
      case ImportQuestionKind.price:
        return [
          ('import_ask_type_price'.tr(), edit),
          ('import_ask_leave_out'.tr(), () => _notifier.toggle(row.id)),
        ];
      case ImportQuestionKind.priceOdd:
        final close = row.closeOnDate;
        return [
          if (close != null)
            (
              'import_ask_use_close'.tr(
                namedArgs: {'price': AppNumberFormat.money(close)},
              ),
              () => change((r) => r.withPriceOfDate()),
            )
          else
            ('import_ask_change'.tr(), edit),
          (
            'import_ask_keep_price'.tr(
              namedArgs: {'price': AppNumberFormat.money(row.purchasePrice!)},
            ),
            () => change((r) => r.copyWith(priceConfirmed: true)),
          ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final importing = state.phase == ImportPhase.importing;
    final busy = state.checkingQuotes;
    if (!busy) {
      final questions = state.questions;
      _shown = questions.firstOrNull;
      _count = questions.length;
    }
    final q = _shown;
    if (q == null) return const SizedBox.shrink();
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppDimens.sp16),
      child: AnimatedSwitcher(
        duration:
            MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 200),
        child: Container(
          key: ValueKey('question-${q.key}'),
          width: double.infinity,
          padding: const EdgeInsets.all(AppDimens.sp16),
          decoration: BoxDecoration(
            color: colors.surfaceCard,
            borderRadius: BorderRadius.circular(AppDimens.radiusLg),
            border: Border.all(color: colors.accentBlue),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _count == 1
                          ? 'import_ask_title'.tr()
                          : 'import_ask_title_many'.tr(
                            namedArgs: {'count': '$_count'},
                          ),
                      style: tt.bodySmall?.copyWith(
                        color: colors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (busy) ButtonSpinner.small(color: colors.textSecondary),
                ],
              ),
              const SizedBox(height: AppDimens.sp4),
              Semantics(
                liveRegion: true,
                child: Text(
                  _text(q),
                  style: tt.titleSmall?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w600,
                    height: 1.4,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: AppDimens.sp12),
              Wrap(
                spacing: AppDimens.sp8,
                runSpacing: AppDimens.sp8,
                children: [
                  for (final (label, onTap) in _answers(q))
                    _Answer(
                      label: label,
                      onTap:
                          busy || importing
                              ? null
                              : () {
                                PortyHapticsService.maybeOf(
                                  context,
                                )?.selectionTap();
                                onTap();
                              },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Answer extends StatelessWidget {
  const _Answer({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.textPrimary,
        disabledForegroundColor: colors.textSecondary,
        minimumSize: const Size(0, AppDimens.touchTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimens.sp16,
          vertical: AppDimens.sp8,
        ),
        shape: const StadiumBorder(),
        side: BorderSide(color: colors.border),
        textStyle: Theme.of(
          context,
        ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
      child: Text(label, textAlign: TextAlign.center),
    );
  }
}
