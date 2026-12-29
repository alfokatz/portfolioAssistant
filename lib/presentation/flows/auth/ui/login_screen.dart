import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:portfolio_assistant/config/supabase/supabase_auth_service.dart';
import 'package:portfolio_assistant/features/assistant/services/porty_haptics_service.dart';
import 'package:portfolio_assistant/presentation/base/core/base_stateful_widget.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_images.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/flows/auth/providers/auth_provider.dart';
import 'package:portfolio_assistant/presentation/flows/auth/ui/widgets/apple_sign_in_button.dart';
import 'package:portfolio_assistant/presentation/flows/auth/ui/widgets/auth_check_email_panel.dart';
import 'package:portfolio_assistant/presentation/flows/auth/ui/widgets/auth_countdown.dart';
import 'package:portfolio_assistant/presentation/flows/auth/ui/widgets/auth_oauth_divider.dart';
import 'package:portfolio_assistant/presentation/flows/auth/ui/widgets/auth_password_requirements.dart';
import 'package:portfolio_assistant/presentation/flows/auth/ui/widgets/auth_password_strength_indicator.dart';
import 'package:portfolio_assistant/presentation/flows/auth/ui/widgets/auth_porty_header.dart';
import 'package:portfolio_assistant/presentation/flows/auth/ui/widgets/auth_primary_button.dart';
import 'package:portfolio_assistant/presentation/flows/auth/ui/widgets/auth_tab_switcher.dart';
import 'package:portfolio_assistant/presentation/flows/auth/ui/widgets/auth_terms_disclaimer.dart';
import 'package:portfolio_assistant/presentation/flows/auth/ui/widgets/auth_text_field.dart';
import 'package:portfolio_assistant/presentation/flows/auth/ui/widgets/social_sign_in_button.dart';
import 'package:portfolio_assistant/presentation/flows/auth/utils/auth_validators.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/motion_aware_size.dart';

class LoginScreen extends StatefulHookConsumerWidget {
  const LoginScreen({super.key});

  static const primaryButtonKey = ValueKey('auth_primary_button');
  static const formErrorKey = ValueKey('auth_form_error');
  static const forgotPasswordKey = ValueKey('auth_forgot_password');

  /// Cambios de layout de la pantalla: alto del formulario al cambiar de
  /// pestaña y compactado del bloque de Porty con el teclado.
  static const motionDuration = Duration(milliseconds: 220);

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends BaseStatefulWidget<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailFieldKey = GlobalKey();
  final _scrollController = ScrollController();
  final _fullNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _fullNameFocus = FocusNode();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();
  final _confirmPasswordFocus = FocusNode();

  @override
  void dispose() {
    _scrollController.dispose();
    _fullNameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _fullNameFocus.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    _confirmPasswordFocus.dispose();
    super.dispose();
  }

  PortyHapticsService get _haptics => ref.read(portyHapticsServiceProvider);

  /// Lleva a la vista el campo del email con su error: en el registro, el botón
  /// puede estar una pantalla más abajo. Espera un frame para contar con el
  /// alto del mensaje.
  void _revealEmailError() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final field = _emailFieldKey.currentContext;
      if (!mounted || field == null) return;
      final reduceMotion = MediaQuery.disableAnimationsOf(context);
      unawaited(
        Scrollable.ensureVisible(
          field,
          alignment: 0.3,
          duration:
              reduceMotion ? Duration.zero : const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }

  Future<void> _submitForm() async {
    final formState = _formKey.currentState;
    if (formState == null) return;

    if (!formState.validate()) {
      _haptics.authFailed();
      final reduceMotion = MediaQuery.disableAnimationsOf(context);
      if (_scrollController.hasClients) {
        await _scrollController.animateTo(
          0,
          duration:
              reduceMotion ? Duration.zero : const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
      return;
    }

    // Sin unfocus: cerrar el teclado acá re-expandiría el bloque de Porty en
    // medio del spinner. Al entrar, la pantalla se va con el fade; si falla,
    // el usuario sigue escribiendo donde estaba. (El AutofillGroup confirma
    // la contraseña para el llavero de iOS al desmontarse.)
    await ref.read(authControllerProvider.notifier).submitEmail(
          email: _emailController.text,
          password: _passwordController.text,
          fullName: ref.read(authControllerProvider).isSignUpMode
              ? _fullNameController.text.trim()
              : null,
        );
  }

  /// Diferir un frame evita que el primer tap solo cierre el teclado/foco
  /// sin ejecutar el envío cuando un campo sigue activo.
  void _onPrimaryButtonPressed() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _submitForm();
    });
  }

  void _onTabTap(VoidCallback select) {
    _haptics.selectionTap();
    select();
  }

  void _onFieldChanged(String _) =>
      ref.read(authControllerProvider.notifier).clearErrors();

  Widget _passwordVisibilityToggle({
    required bool obscure,
    required VoidCallback onToggle,
  }) {
    final colors = context.customColors;

    return IconButton(
      onPressed: onToggle,
      tooltip: obscure ? 'auth_show_password'.tr() : 'auth_hide_password'.tr(),
      icon: Icon(
        obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
        color: colors.textSecondary,
        size: AppDimens.iconMd,
      ),
    );
  }

  void _listenForFeedback() {
    // Un error nuevo (del servidor o del email al pedir el reset) vibra una
    // vez; los de validación vibran en _submitForm.
    ref.listen<(String?, String?)>(
      authControllerProvider.select((s) => (s.formError, s.emailError)),
      (previous, next) {
        final newForm = next.$1 != null && next.$1 != previous?.$1;
        final newEmail = next.$2 != null && next.$2 != previous?.$2;
        if (newForm || newEmail) _haptics.authFailed();
        if (newEmail) _revealEmailError();
      },
    );
    // Cualquier camino que termine en sesión (email, registro o la vuelta
    // de OAuth) confirma con un toque antes del fade a la app.
    ref.listen<AsyncValue<Object?>>(authSessionProvider, (previous, next) {
      if (previous?.valueOrNull == null && next.valueOrNull != null) {
        _haptics.authSucceeded();
      }
    });
  }

  @override
  Widget buildView(BuildContext context) {
    _listenForFeedback();
    final colors = context.customColors;
    final authState = ref.watch(authControllerProvider);
    final showApple = ref.watch(appleSignInAvailableProvider);
    final isLoading = authState.isLoading;
    final isSignUp = authState.isSignUpMode;
    final pendingEmail = authState.pendingConfirmationEmail;
    final authNotifier = ref.read(authControllerProvider.notifier);
    // Teclado abierto: Porty se compacta para que los campos y el botón
    // entren sin scroll en un iPhone SE. Se lee acá, arriba del Scaffold,
    // porque el Scaffold le saca el inset al body.
    final compact = MediaQuery.viewInsetsOf(context).bottom > 0;

    // Scaffold transparente (tema): el fondo con el halo lo pinta la ruta
    // (ver FadeThroughPage / RouteBackground), igual que el resto de la app.
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          controller: _scrollController,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(
            AppDimens.pageHorizontal,
            0,
            AppDimens.pageHorizontal,
            AppDimens.sp32,
          ),
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Gap(compact ? AppDimens.sp12 : AppDimens.sp32),
                AuthPortyHeader(isSignUpMode: isSignUp, compact: compact),
                // 28 y no 32: al abrir el teclado el campo enfocado se lleva a
                // la vista antes de que Porty se compacte, y con 32 quedaba
                // justo debajo del margen (scrolleaba 3 px en un SE).
                _Gap(compact ? AppDimens.sp16 : AppDimens.sp28),
                if (pendingEmail != null)
                  _FadeIn(
                    child: AuthCheckEmailPanel(
                      email: pendingEmail,
                      reason: authState.pendingConfirmationReason,
                      resendAvailableAt: authState.resendAvailableAt,
                      isResending: authState.activeAction == AuthAction.resend,
                      enabled: !isLoading,
                      onResend: authNotifier.resendConfirmation,
                      onBackToSignIn: () {
                        _passwordController.clear();
                        _confirmPasswordController.clear();
                        authNotifier.leavePendingConfirmation();
                      },
                    ),
                  )
                else
                Form(
                  key: _formKey,
                  child: MotionAwareSize(
                    duration: LoginScreen.motionDuration,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AuthTabSwitcher(
                          isSignUpMode: isSignUp,
                          signInLabel: 'auth_sign_in'.tr(),
                          signUpLabel: 'auth_sign_up_tab'.tr(),
                          enabled: !isLoading,
                          onSignInTap: () =>
                              _onTabTap(authNotifier.setSignInMode),
                          onSignUpTap: () =>
                              _onTabTap(authNotifier.setSignUpMode),
                        ),
                        _Gap(compact ? AppDimens.sp12 : AppDimens.sp24),
                        if (isSignUp) ...[
                          _FadeIn(
                            child: AuthTextField(
                              controller: _fullNameController,
                              focusNode: _fullNameFocus,
                              keyboardType: TextInputType.name,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.name],
                              autocorrect: false,
                              textCapitalization: TextCapitalization.words,
                              maxLength: AuthValidators.fullNameMaxLength,
                              hintText: 'auth_full_name_placeholder'.tr(),
                              prefixIcon: Icons.person_outline_rounded,
                              onChanged: _onFieldChanged,
                              onFieldSubmitted: (_) =>
                                  _emailFocus.requestFocus(),
                              validator: (value) =>
                                  AuthValidators.fullName(value)?.tr(),
                            ),
                          ),
                          const SizedBox(height: AppDimens.sp12),
                        ],
                        AuthTextField(
                          key: _emailFieldKey,
                          controller: _emailController,
                          focusNode: _emailFocus,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.email],
                          autocorrect: false,
                          enableSuggestions: false,
                          maxLength: AuthValidators.emailMaxLength,
                          hintText: isSignUp
                              ? 'auth_email_placeholder_sign_up'.tr()
                              : 'auth_email_placeholder'.tr(),
                          prefixIcon: Icons.mail_outline_rounded,
                          forceErrorText: authState.emailError,
                          onChanged: _onFieldChanged,
                          onFieldSubmitted: (_) =>
                              _passwordFocus.requestFocus(),
                          validator: (value) =>
                              AuthValidators.email(value)?.tr(),
                        ),
                        const SizedBox(height: AppDimens.sp12),
                        AuthTextField(
                          controller: _passwordController,
                          focusNode: _passwordFocus,
                          obscureText: authState.obscurePassword,
                          autocorrect: false,
                          enableSuggestions: false,
                          // Holgado: la validación (72 bytes) da el error
                          // claro; esto solo frena un pegado enorme.
                          maxLength: 128,
                          textInputAction: isSignUp
                              ? TextInputAction.next
                              : TextInputAction.done,
                          autofillHints: [
                            isSignUp
                                ? AutofillHints.newPassword
                                : AutofillHints.password,
                          ],
                          onChanged: _onFieldChanged,
                          onFieldSubmitted: isSignUp
                              ? (_) => _confirmPasswordFocus.requestFocus()
                              : (_) => _submitForm(),
                          hintText: isSignUp
                              ? 'auth_password_placeholder'.tr()
                              : '••••••••',
                          prefixIcon: Icons.lock_outline_rounded,
                          suffixIcon: _passwordVisibilityToggle(
                            obscure: authState.obscurePassword,
                            onToggle: authNotifier.toggleObscurePassword,
                          ),
                          validator: (value) => (isSignUp
                                  ? AuthValidators.newPassword(value)
                                  : AuthValidators.signInPassword(value))
                              ?.tr(
                                namedArgs: {
                                  'min': '${AuthValidators.passwordMinLength}',
                                },
                              ),
                        ),
                        if (isSignUp) ...[
                          ValueListenableBuilder<TextEditingValue>(
                            valueListenable: _passwordController,
                            builder: (context, value, _) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  AuthPasswordStrengthIndicator(
                                    password: value.text,
                                  ),
                                  AuthPasswordRequirements(
                                    password: value.text,
                                  ),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: AppDimens.sp12),
                          _FadeIn(
                            child: AuthTextField(
                              controller: _confirmPasswordController,
                              focusNode: _confirmPasswordFocus,
                              obscureText: authState.obscureConfirmPassword,
                              autocorrect: false,
                              enableSuggestions: false,
                              maxLength: 128,
                              textInputAction: TextInputAction.done,
                              autofillHints: const [
                                AutofillHints.newPassword,
                              ],
                              onChanged: _onFieldChanged,
                              onFieldSubmitted: (_) => _submitForm(),
                              hintText:
                                  'auth_confirm_password_placeholder'.tr(),
                              prefixIcon: Icons.lock_reset_rounded,
                              suffixIcon: _passwordVisibilityToggle(
                                obscure: authState.obscureConfirmPassword,
                                onToggle:
                                    authNotifier.toggleObscureConfirmPassword,
                              ),
                              validator: (value) =>
                                  AuthValidators.confirmPassword(
                                    value,
                                    _passwordController.text,
                                  )?.tr(),
                            ),
                          ),
                          const SizedBox(height: AppDimens.sp20),
                          const _FadeIn(child: AuthTermsDisclaimer()),
                          const SizedBox(height: AppDimens.sp24),
                        ],
                        if (!isSignUp) ...[
                          Align(
                            alignment: Alignment.centerRight,
                            child: AuthCountdown(
                              until: authState.passwordResetAvailableAt,
                              builder: (context, remaining) => TextButton(
                              key: LoginScreen.forgotPasswordKey,
                              onPressed: isLoading || remaining != null
                                  ? null
                                  : () async {
                                      await authNotifier.requestPasswordReset(
                                        email: _emailController.text,
                                      );
                                    },
                              style: TextButton.styleFrom(
                                foregroundColor: colors.accentBlue,
                                minimumSize: const Size(
                                  AppDimens.touchTarget,
                                  AppDimens.touchTarget,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppDimens.sp8,
                                ),
                              ),
                              child: Text(
                                remaining == null
                                    ? 'auth_forgot_password'.tr()
                                    : 'auth_reset_again_in'.tr(
                                        namedArgs: {
                                          'time':
                                              AuthCountdown.format(remaining),
                                        },
                                      ),
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: remaining == null
                                          ? colors.accentBlue
                                          : colors.textSecondary,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                              ),
                            ),
                            ),
                          ),
                          const SizedBox(height: AppDimens.sp8),
                        ],
                        AuthCountdown(
                          // El bloqueo por intentos solo aplica a entrar.
                          until: isSignUp ? null : authState.lockedUntil,
                          builder: (context, locked) => AuthPrimaryButton(
                            key: LoginScreen.primaryButtonKey,
                            label: locked != null
                                ? 'auth_locked_retry_in'.tr(
                                    namedArgs: {
                                      'time': AuthCountdown.format(locked),
                                    },
                                  )
                                : isSignUp
                                ? 'auth_sign_up'.tr()
                                : 'auth_sign_in'.tr(),
                            isLoading:
                                authState.activeAction == AuthAction.email,
                            onPressed: isLoading || locked != null
                                ? null
                                : _onPrimaryButtonPressed,
                          ),
                        ),
                        if (authState.formError case final error?)
                          _FadeIn(
                            key: ValueKey(error),
                            child: _FormError(message: error),
                          ),
                        const SizedBox(height: AppDimens.sp24),
                        AuthOauthDivider(label: 'auth_oauth_divider'.tr()),
                        const SizedBox(height: AppDimens.sp24),
                        // Apple arriba de Google en iOS (HIG); oculto en
                        // Android y mientras no esté configurado.
                        if (showApple) ...[
                          AppleSignInButton(
                            label: authState.activeAction == AuthAction.apple
                                ? 'auth_oauth_in_progress'.tr()
                                : 'auth_continue_apple'.tr(),
                            onPressed: isLoading
                                ? null
                                : authNotifier.submitAppleSignIn,
                          ),
                          const SizedBox(height: AppDimens.sp12),
                        ],
                        SocialSignInButton(
                          label: 'auth_continue_google'.tr(),
                          icon: AppImages.googleIcon(
                            width: AppDimens.iconMd,
                            height: AppDimens.iconMd,
                          ),
                          loading: authState.activeAction == AuthAction.google,
                          onPressed: isLoading
                              ? null
                              : authNotifier.submitGoogleSignIn,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Espacio vertical que se anima al compactar con el teclado.
class _Gap extends StatelessWidget {
  const _Gap(this.height);

  final double height;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : LoginScreen.motionDuration,
      curve: Curves.easeOutCubic,
      height: height,
    );
  }
}

/// Fade de entrada para lo que aparece al cambiar de pestaña (los campos de
/// registro, un error nuevo); el alto lo anima el [MotionAwareSize] de
/// afuera.
class _FadeIn extends StatelessWidget {
  const _FadeIn({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: LoginScreen.motionDuration,
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => Opacity(opacity: value, child: child),
      child: child,
    );
  }
}

/// Error del servidor debajo del botón: texto en loss, sin diálogo ni
/// snackbar. `liveRegion` para que VoiceOver lo lea al aparecer.
class _FormError extends StatelessWidget {
  const _FormError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    return Padding(
      padding: const EdgeInsets.only(top: AppDimens.sp12),
      child: Semantics(
        liveRegion: true,
        child: Text(
          message,
          key: LoginScreen.formErrorKey,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colors.loss,
                height: 1.4,
              ),
        ),
      ),
    );
  }
}
