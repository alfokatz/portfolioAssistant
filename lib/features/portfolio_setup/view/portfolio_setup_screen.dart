import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/domain/entities/position_valuation.dart';
import 'package:portfolio_assistant/domain/subscription/plan_matrix.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_identity.dart';
import 'package:portfolio_assistant/features/assistant/catalog/kit/qa_tokens.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_haptics_service.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/broker_connect/nav/connect_broker_router.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/nav/portfolio_diagnosis_router.dart';
import 'package:portfolio_assistant/features/portfolio_diagnosis/providers/portfolio_diagnosis_provider.dart';
import 'package:portfolio_assistant/features/portfolio_setup/domain/portfolio_way.dart';
import 'package:portfolio_assistant/features/portfolio_setup/providers/portfolio_setup_provider.dart';
import 'package:portfolio_assistant/features/product_events/data/product_events.dart';
import 'package:portfolio_assistant/features/statement_import/nav/statement_import_router.dart';
import 'package:portfolio_assistant/features/subscription/providers/subscription_provider.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/home/nav/home_router.dart';
import 'package:portfolio_assistant/presentation/flows/home/providers/home_provider.dart';
import 'package:portfolio_assistant/presentation/flows/position/nav/position_router.dart';
import 'package:portfolio_assistant/presentation/flows/position/ui/widgets/position_primary_button.dart';
import 'package:portfolio_assistant/presentation/shared/formatting/app_number_format.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_says.dart';

/// Porty acompaña a traer la cartera por una forma: cuenta los pasos, abre
/// el camino y espera del otro lado. Si volvió sin nada cargado, ofrece
/// probar de nuevo o una forma más simple; si cargó, pregunta si falta algo.
class PortfolioSetupScreen extends ConsumerStatefulWidget {
  const PortfolioSetupScreen({super.key, required this.way});

  final PortfolioWay way;

  @override
  ConsumerState<PortfolioSetupScreen> createState() =>
      _PortfolioSetupScreenState();
}

class _PortfolioSetupScreenState extends ConsumerState<PortfolioSetupScreen> {
  late PortfolioWay _way = widget.way;

  /// Ya entró al camino y volvió.
  bool _tried = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(portfolioSetupProvider.notifier).choose(_way);
      _log('opened');
    });
  }

  void _log(String step) => ref.read(productEventsProvider).log(
    ProductEvent.portfolioSetup,
    {'way': _way.name, 'step': step},
  );

  Future<void> _start(PortfolioWay way) async {
    PortyHapticsService.maybeOf(context)?.selectionTap();
    _log('started');
    await switch (way) {
      PortfolioWay.broker => context.pushNamed(ConnectBrokerRouter.routeName),
      PortfolioWay.file => context.pushNamed(StatementImportRouter.routeName),
      PortfolioWay.write => context.pushNamed(
        StatementImportRouter.routeName,
        queryParameters: {StatementImportRouter.writeParam: '1'},
      ),
      PortfolioWay.manual => context.pushNamed(PositionRouter.addRouteName),
    };
    if (!mounted) return;
    setState(() => _tried = true);
    _log(ref.read(portfolioSetupCountProvider) > 0 ? 'loaded' : 'stuck');
  }

  void _switchTo(PortfolioWay way) {
    PortyHapticsService.maybeOf(context)?.selectionTap();
    setState(() {
      _way = way;
      _tried = false;
    });
    ref.read(portfolioSetupProvider.notifier).choose(way);
    _log('opened');
  }

  /// "Esa es toda": no hace falta esperar a que deje de cargar, el primer
  /// diagnóstico se abre ahora.
  void _finish() {
    PortyHapticsService.maybeOf(context)?.selectionTap();
    _log('finished');
    final seen = ref.read(diagnosisSeenProvider);
    context.goNamed(HomeRouter.homeRouteName);
    if (!seen) context.pushNamed(PortfolioDiagnosisRouter.routeName);
  }

  void _chooseAnother() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.goNamed(HomeRouter.homeRouteName);
    }
  }

  @override
  Widget build(BuildContext context) {
    final valuations =
        ref.watch(homeProvider.select((s) => s.summary?.valuations)) ??
        const <PositionValuation>[];
    final tier = ref.watch(subscriptionProvider.select((s) => s.tier));
    final free = !PlanMatrix.allows(tier, PlanFeature.brokerSync);
    final limit = PlanMatrix.of(tier).positionLimit;
    final loaded = valuations.isNotEmpty;
    final canAdd = limit == null || valuations.length < limit;

    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppDimens.pageHorizontal,
                  0,
                  AppDimens.pageHorizontal,
                  AppDimens.sp24,
                ),
                children: [
                  _porty(valuations),
                  const SizedBox(height: AppDimens.sectionGap),
                  if (loaded)
                    _LoadedList(valuations: valuations)
                  else ...[
                    _Steps(way: _way),
                    if (_way == PortfolioWay.broker && free) ...[
                      const SizedBox(height: AppDimens.sp24),
                      _Note(text: 'portfolio_setup_broker_free_note'.tr()),
                    ],
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppDimens.pageHorizontal,
                AppDimens.sp8,
                AppDimens.pageHorizontal,
                AppDimens.sp8,
              ),
              child: Column(
                children: [
                  if (loaded) ...[
                    if (canAdd)
                      PositionPrimaryButton(
                        label: 'portfolio_setup_add_another'.tr(),
                        onPressed: () => _start(PortfolioWay.manual),
                      )
                    else
                      PositionPrimaryButton(
                        label: 'portfolio_setup_finish'.tr(),
                        onPressed: _finish,
                      ),
                    if (canAdd)
                      _QuietButton(
                        label: 'portfolio_setup_finish'.tr(),
                        onPressed: _finish,
                      ),
                  ] else ...[
                    PositionPrimaryButton(
                      label:
                          (_tried ? 'portfolio_setup_retry' : _way.ctaKey).tr(),
                      onPressed: () => _start(_way),
                    ),
                    if (_tried)
                      _QuietButton(
                        label: _way.fallback.switchKey.tr(),
                        onPressed: () => _switchTo(_way.fallback),
                      )
                    else
                      _QuietButton(
                        label: 'portfolio_setup_other_way'.tr(),
                        onPressed: _chooseAnother,
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _porty(List<PositionValuation> valuations) {
    if (valuations.isNotEmpty) {
      return PortySays(
        opensChat: false,
        messageKey: 'loaded:${valuations.length}',
        mood: PortyAvatarState.answered,
        message: Text(
          valuations.length == 1
              ? 'portfolio_setup_loaded_one'.tr(
                namedArgs: {'ticker': valuations.single.position.ticker},
              )
              : 'portfolio_setup_loaded_many'.tr(
                namedArgs: {'count': '${valuations.length}'},
              ),
        ),
        footnote: Text('portfolio_setup_loaded_body'.tr()),
      );
    }
    if (_tried) {
      return PortySays(
        opensChat: false,
        messageKey: 'stuck:${_way.name}',
        mood: PortyAvatarState.concerned,
        message: Text('portfolio_setup_stuck'.tr()),
        footnote: Text(_way.stuckKey.tr()),
      );
    }
    return PortySays(
      opensChat: false,
      messageKey: 'intro:${_way.name}',
      message: Text(_way.introKey.tr()),
    );
  }
}

/// Los pasos de una forma, unidos por una línea fina: lo que va a pasar,
/// antes de que pase.
class _Steps extends StatelessWidget {
  const _Steps({required this.way});
  final PortfolioWay way;

  static const _bubble = 28.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return Column(
      children: [
        for (var step = 1; step <= PortfolioWay.stepCount; step++)
          MergeSemantics(
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    // A la altura de los ojos de Porty: alineado al avatar.
                    width: PortySays.avatarSize,
                    child: Column(
                      children: [
                        Container(
                          width: _bubble,
                          height: _bubble,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: colors.chip,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            '$step',
                            style: tt.labelLarge?.copyWith(
                              color: colors.onChip,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (step < PortfolioWay.stepCount)
                          Expanded(
                            child: Container(width: 1, color: colors.border),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppDimens.sp12),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        top: 3,
                        bottom:
                            step < PortfolioWay.stepCount ? AppDimens.sp24 : 0,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            way.stepTitleKey(step).tr(),
                            style: tt.titleMedium?.copyWith(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: AppDimens.sp4),
                          Text(
                            way.stepBodyKey(step).tr(),
                            style: tt.bodyMedium?.copyWith(
                              color: colors.textSecondary,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Lo que ya cargó, para que vea que quedó.
class _LoadedList extends StatelessWidget {
  const _LoadedList({required this.valuations});
  final List<PositionValuation> valuations;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    // Los logos usan la paleta del kit de Porty.
    QaColors.resolve(Theme.of(context).brightness);
    return Column(
      children: [
        for (final (i, v) in valuations.indexed) ...[
          if (i > 0) Divider(height: 1, indent: 48, color: colors.border),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppDimens.sp12),
            child: Row(
              children: [
                QaTickerAvatar(ticker: v.position.ticker),
                const SizedBox(width: AppDimens.sp12),
                Expanded(
                  child: Text(
                    v.position.ticker,
                    style: tt.titleSmall?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  AppNumberFormat.shares(v.position.quantity),
                  style: tt.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: PortySays.avatarSize,
          child: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              Icons.info_outline_rounded,
              size: AppDimens.iconMd,
              color: colors.textSecondary,
            ),
          ),
        ),
        const SizedBox(width: AppDimens.sp12),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: colors.textSecondary,
              height: 1.45,
            ),
          ),
        ),
      ],
    );
  }
}

class _QuietButton extends StatelessWidget {
  const _QuietButton({required this.label, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppDimens.sp4),
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: context.customColors.textPrimary,
          minimumSize: const Size(AppDimens.touchTarget, AppDimens.touchTarget),
        ),
        child: Text(label, textAlign: TextAlign.center),
      ),
    );
  }
}
