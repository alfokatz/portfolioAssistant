import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/entities/subscription_tier.dart';
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_haptics_service.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/notifications/domain/price_alert.dart';
import 'package:portfolio_assistant/features/notifications/domain/price_alert_form.dart';
import 'package:portfolio_assistant/features/notifications/providers/price_alerts_provider.dart';
import 'package:portfolio_assistant/features/notifications/view/push_permission_sheet.dart';
import 'package:portfolio_assistant/features/subscription/config/paywall_source.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/features/subscription/ui/subscription_paywall_sheet.dart';
import 'package:portfolio_assistant/infraestructure/repositories/quote_repository_impl.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/position/ui/widgets/position_primary_button.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_says.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/segmented_choice.dart';

/// "Avisame si VOO sube a / baja a / se mueve X%". Se abre desde el detalle
/// de una posición y desde la lista de alertas.
class CreatePriceAlertSheet extends ConsumerStatefulWidget {
  const CreatePriceAlertSheet({
    super.key,
    required this.symbol,
    this.currentPrice,
  });

  final String symbol;
  final double? currentPrice;

  /// Abre la hoja; si se creó la alerta, ofrece el permiso de
  /// notificaciones (el momento de más intención, plan §6). Devuelve la
  /// alerta creada o null.
  static Future<PriceAlert?> show(
    BuildContext context,
    WidgetRef ref, {
    required String symbol,
    double? currentPrice,
  }) async {
    final created = await showModalBottomSheet<PriceAlert>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder:
          (_) => CreatePriceAlertSheet(
            symbol: symbol.toUpperCase(),
            currentPrice: currentPrice,
          ),
    );
    if (created == null || !context.mounted) return created;
    ref
        .read(alertProvider.notifier)
        .showSuccess(message: 'price_alert_created'.tr());
    await PushPermissionSheet.maybeShow(
      context,
      ref,
      reason: PushPromptReason.priceAlert,
    );
    return created;
  }

  @override
  ConsumerState<CreatePriceAlertSheet> createState() =>
      _CreatePriceAlertSheetState();
}

class _CreatePriceAlertSheetState extends ConsumerState<CreatePriceAlertSheet> {
  final _controller = TextEditingController();
  PriceAlertMode _mode = PriceAlertMode.above;
  bool _percentUp = false;
  bool _repeatDaily = false;
  double? _price;
  bool _loadingPrice = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _price = widget.currentPrice;
    if (_price == null) {
      _loadPrice();
    } else {
      _applySuggestion(5);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadPrice() async {
    setState(() => _loadingPrice = true);
    final result = await ref
        .read(quoteRepositoryProvider)
        .getCurrentPrice(widget.symbol);
    if (!mounted) return;
    setState(() {
      _loadingPrice = false;
      _price = result.fold((_) => null, (p) => p > 0 ? p : null);
    });
    if (_price != null && _controller.text.isEmpty) _applySuggestion(5);
  }

  void _applySuggestion(double pct) {
    final price = _price;
    setState(() {
      _error = null;
      if (_mode == PriceAlertMode.percent) {
        _controller.text = pct.abs().toStringAsFixed(0);
      } else if (price != null) {
        final signed = _mode == PriceAlertMode.above ? pct.abs() : -pct.abs();
        _controller.text = suggestedTarget(price, signed).toStringAsFixed(2);
      }
    });
  }

  void _setMode(PriceAlertMode mode) {
    if (mode == _mode) return;
    setState(() => _mode = mode);
    _applySuggestion(5);
  }

  Future<void> _save() async {
    final built = buildPriceAlertDraft(
      symbol: widget.symbol,
      mode: _mode,
      input: _controller.text,
      percentUp: _percentUp,
      repeatDaily: _repeatDaily,
      currentPrice: _price,
    );
    if (built.error != null) {
      setState(() => _error = built.error!.key.tr());
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final alert = await ref
          .read(priceAlertsProvider.notifier)
          .create(built.draft!);
      if (!mounted) return;
      PortyHapticsService.maybeOf(context)?.selectionTap();
      Navigator.of(context).pop(alert);
    } on PriceAlertLimitReached catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      final tier = ref.read(subscriptionProvider).tier;
      if (tier == SubscriptionTier.gold) {
        setState(
          () =>
              _error = 'price_alert_error_limit'.tr(
                namedArgs: {
                  'count': '${e.limit ?? PlanMatrix.of(tier).priceAlertLimit}',
                },
              ),
        );
        return;
      }
      PortyHapticsService.maybeOf(context)?.lockedTap();
      await SubscriptionPaywallSheet.show(
        context,
        ref,
        reason: PaywallReason.priceAlerts,
        source: PaywallSource.priceAlertLimit,
      );
    } on PriceAlertFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error =
            (e is PriceAlertInvalid
                    ? 'price_alert_error_invalid'
                    : 'price_alert_error_network')
                .tr();
      });
    }
  }

  /// Lo que Porty va a vigilar, dicho por él con lo que hay en el campo:
  /// "Te aviso si MA sube a $672,00". Sin un número válido, pide uno.
  String _portyLine() {
    final value = parseUserNumber(_controller.text);
    final symbol = widget.symbol;
    if (value == null || value <= 0) {
      return 'price_alert_porty_ask'.tr(namedArgs: {'ticker': symbol});
    }
    return switch (_mode) {
      PriceAlertMode.above => 'price_alert_porty_above'.tr(
        namedArgs: {'ticker': symbol, 'price': AppNumberFormat.money(value)},
      ),
      PriceAlertMode.below => 'price_alert_porty_below'.tr(
        namedArgs: {'ticker': symbol, 'price': AppNumberFormat.money(value)},
      ),
      PriceAlertMode.percent => (_percentUp
              ? 'price_alert_porty_pct_up'
              : 'price_alert_porty_pct_down')
          .tr(
            namedArgs: {
              'ticker': symbol,
              'pct': AppNumberFormat.percent(value, decimals: 0, signed: false),
            },
          ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final text = Theme.of(context).textTheme;
    final price = _price;
    final suggestions = switch (_mode) {
      PriceAlertMode.percent => const [5.0, 10.0, 20.0],
      _ => const [5.0, 10.0],
    };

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
              // Porty dice lo que va a vigilar mientras lo armás: la frase
              // sigue al campo y al modo, y abajo, el precio de ahora.
              PortySays(
                key: const Key('price_alert_porty'),
                messageKey: _mode,
                mood:
                    _loadingPrice
                        ? PortyAvatarState.thinking
                        : PortyAvatarState.idle,
                message: Semantics(header: true, child: Text(_portyLine())),
                footnote: Text(
                  _loadingPrice
                      ? 'price_alert_loading_price'.tr()
                      : price == null
                      ? 'price_alert_no_price'.tr()
                      : 'price_alert_current_price'.tr(
                        namedArgs: {
                          'ticker': widget.symbol,
                          'price': AppNumberFormat.money(price),
                        },
                      ),
                  style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: AppDimens.sp20),
              SegmentedChoice<PriceAlertMode>(
                options: [
                  (
                    value: PriceAlertMode.above,
                    label: 'price_alert_mode_above'.tr(),
                  ),
                  (
                    value: PriceAlertMode.below,
                    label: 'price_alert_mode_below'.tr(),
                  ),
                  (
                    value: PriceAlertMode.percent,
                    label: 'price_alert_mode_percent'.tr(),
                  ),
                ],
                selected: _mode,
                onChanged: _setMode,
              ),
              const SizedBox(height: AppDimens.sp12),
              if (_mode == PriceAlertMode.percent) ...[
                SegmentedChoice<bool>(
                  options: [
                    (value: false, label: 'price_alert_percent_down'.tr()),
                    (value: true, label: 'price_alert_percent_up'.tr()),
                  ],
                  selected: _percentUp,
                  onChanged:
                      (v) => setState(() {
                        _percentUp = v;
                        _error = null;
                      }),
                ),
                const SizedBox(height: AppDimens.sp12),
              ],
              const SizedBox(height: AppDimens.sp4),
              TextField(
                key: const Key('price_alert_input'),
                controller: _controller,
                autofocus: false,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                // La frase de Porty sigue a lo que escribís.
                onChanged: (_) => setState(() => _error = null),
                style: text.titleMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                decoration: InputDecoration(
                  labelText:
                      (_mode == PriceAlertMode.percent
                              ? 'price_alert_percent_label'
                              : 'price_alert_price_label')
                          .tr(),
                  prefixText: _mode == PriceAlertMode.percent ? null : '\$ ',
                  suffixText: _mode == PriceAlertMode.percent ? '%' : null,
                  errorText: _error,
                  errorMaxLines: 3,
                ),
              ),
              if (price != null) ...[
                const SizedBox(height: AppDimens.sp12),
                Wrap(
                  spacing: AppDimens.sp8,
                  runSpacing: AppDimens.sp8,
                  children: [
                    for (final pct in suggestions)
                      _SuggestionPill(
                        label:
                            _mode == PriceAlertMode.percent
                                ? AppNumberFormat.percent(
                                  pct,
                                  decimals: 0,
                                  signed: false,
                                )
                                : AppNumberFormat.percent(
                                  _mode == PriceAlertMode.above ? pct : -pct,
                                  decimals: 0,
                                ),
                        onTap: () => _applySuggestion(pct),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: AppDimens.sp20),
              Divider(height: 1, thickness: 1, color: colors.border),
              const SizedBox(height: AppDimens.sp12),
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: colors.chip,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.repeat_rounded,
                      size: 18,
                      color: colors.onChip,
                    ),
                  ),
                  const SizedBox(width: AppDimens.sp12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'price_alert_repeat'.tr(),
                          style: text.bodyLarge?.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        Text(
                          'price_alert_repeat_desc'.tr(),
                          style: text.bodySmall?.copyWith(
                            color: colors.textSecondary,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch.adaptive(
                    key: const Key('price_alert_repeat'),
                    value: _repeatDaily,
                    onChanged: (v) => setState(() => _repeatDaily = v),
                    activeTrackColor: colors.accentBlue,
                    activeThumbColor: colors.surfaceCard,
                  ),
                ],
              ),
              const SizedBox(height: AppDimens.sp12),
              Divider(height: 1, thickness: 1, color: colors.border),
              const SizedBox(height: AppDimens.sp12),
              Text(
                'price_alert_delay_note'.tr(),
                style: text.bodySmall?.copyWith(
                  color: colors.textSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: AppDimens.sp20),
              PositionPrimaryButton(
                label: 'price_alert_create_cta'.tr(),
                loading: _saving,
                onPressed: _loadingPrice ? null : _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "+5 %", "+10 %": una píldora de contorno que completa el campo.
class _SuggestionPill extends StatelessWidget {
  const _SuggestionPill({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: () {
          PortyHapticsService.maybeOf(context)?.selectionTap();
          onTap();
        },
        borderRadius: BorderRadius.circular(AppDimens.radiusPill),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppDimens.touchTarget,
            minWidth: 64,
          ),
          child: Center(
            widthFactor: 1,
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: AppDimens.sp16),
              decoration: BoxDecoration(
                border: Border.all(color: colors.border),
                borderRadius: BorderRadius.circular(AppDimens.radiusPill),
              ),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
