import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:portfolio_assistant/features/porty_activity/data/porty_activity_repository.dart';
import 'package:portfolio_assistant/features/porty_activity/domain/porty_activity_item.dart';
import 'package:portfolio_assistant/features/porty_activity/nav/porty_activity_router.dart';
import 'package:portfolio_assistant/features/porty_activity/providers/porty_activity_provider.dart';
import 'package:portfolio_assistant/features/porty_agent/domain/porty_agent_settings.dart';
import 'package:portfolio_assistant/features/porty_memory/view/porty_dream_widgets.dart';
import 'package:portfolio_assistant/features/porty_agent/providers/porty_agent_settings_provider.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/porty_episode.dart';
import 'package:portfolio_assistant/features/porty_memory/providers/porty_episodes_provider.dart';
import 'package:portfolio_assistant/features/subscription/config/conversion_flags.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/confirm_sheet.dart';
import 'package:portfolio_assistant/features/assistant/view/widgets/porty_avatar.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/user_memory.dart';
import 'package:portfolio_assistant/features/porty_memory/providers/user_memory_provider.dart';
import 'package:portfolio_assistant/features/porty_memory/view/tell_porty_screen.dart';
import 'package:portfolio_assistant/presentation/base/alert/alert_provider.dart';
import 'package:portfolio_assistant/presentation/base/core/base_stateful_widget.dart';
import 'package:portfolio_assistant/presentation/base/theme/app_dimens.dart';
import 'package:portfolio_assistant/presentation/base/theme/theme_extension.dart';
import 'package:portfolio_assistant/presentation/shared/loading/porty_loader.dart';
import 'package:portfolio_assistant/presentation/shared/loading/loader_phrases.dart';
import 'package:portfolio_assistant/features/porty_memory/providers/porty_topics_provider.dart';
import 'package:portfolio_assistant/features/porty_memory/domain/porty_topic.dart';
import 'package:portfolio_assistant/presentation/shared/widgets/porty_chat_link.dart';

/// Ajustes → "Lo que Porty sabe de vos": todo lo que Porty anotó en el
/// chat (y lo que el usuario agregó a mano), agrupado por tema. Cada dato
/// se borra solo; también se puede borrar todo o contarle algo nuevo.
class PortyMemoryScreen extends StatefulHookConsumerWidget {
  const PortyMemoryScreen({super.key});

  @override
  ConsumerState<PortyMemoryScreen> createState() => _PortyMemoryScreenState();
}

class _PortyMemoryScreenState extends BaseStatefulWidget<PortyMemoryScreen> {
  // Se empuja por encima del shell, que ya escucha las alertas globales.
  @override
  bool get subscribesToGlobalEvents => false;

  @override
  void initState() {
    super.initState();
    runAfterPostFrameCallback(() {
      ref.read(userMemoryProvider.notifier).load();
      ref.read(portyTopicsProvider.notifier).load();
      ref.read(portyEpisodesProvider.notifier).load();
      ref.read(portyAgentSettingsProvider.notifier).load();
      ref.read(portyActivityProvider.notifier).load();
    });
  }

  /// "Deshacer" del ordenamiento. Al volver, la memoria se recarga.
  Future<void> _undoDream(PortyActivityItem run) async {
    final error = await ref.read(portyActivityProvider.notifier).undoDream(run);
    if (!mounted) return;
    final alerts = ref.read(alertProvider.notifier);
    switch (error) {
      case null:
        await ref.read(userMemoryProvider.notifier).load();
        alerts.showSuccess(message: 'porty_undo_done'.tr());
      case PortyDreamUndoError.notUndoable:
        alerts.showError(message: 'porty_dream_not_undoable'.tr());
      case PortyDreamUndoError.memoryLimitReached:
        alerts.showError(message: 'porty_dream_undo_full'.tr());
      case PortyDreamUndoError.unavailable:
      case PortyDreamUndoError.requestFailed:
        alerts.showError(message: 'porty_undo_failed'.tr());
    }
  }

  Future<void> _saveStyle({
    PortyAnswerLength? length,
    PortyAnswerLevel? level,
    PortyAnswerTone? tone,
    String? notes,
  }) async {
    try {
      await ref
          .read(portyAgentSettingsProvider.notifier)
          .setStyle(length: length, level: level, tone: tone, notes: notes);
    } catch (_) {
      if (mounted) {
        ref
            .read(alertProvider.notifier)
            .showError(message: 'porty_memory_error'.tr());
      }
    }
  }

  /// El interruptor "Recordar mis charlas". Al apagarlo, si ya hay
  /// resúmenes, pregunta si los borra también (revisión de compliance §4.1);
  /// cerrar la hoja sin elegir los conserva.
  Future<void> _toggleRemember(bool value) async {
    final settings = ref.read(portyAgentSettingsProvider.notifier);
    try {
      await settings.setRememberConversations(value);
      if (value) return;
      if (ref.read(portyEpisodesProvider).episodes.isEmpty || !mounted) return;
      final delete = await ConfirmSheet.show(
        context,
        title: 'remember_off_dialog_title'.tr(),
        body: 'remember_off_dialog_body'.tr(),
        confirmLabel: 'remember_off_dialog_delete'.tr(),
        cancelLabel: 'remember_off_dialog_keep'.tr(),
      );
      if (delete) await ref.read(portyEpisodesProvider.notifier).clear();
    } catch (_) {
      ref
          .read(alertProvider.notifier)
          .showError(message: 'porty_memory_error'.tr());
    }
  }

  Future<void> _deleteEpisode(PortyEpisode episode) async {
    try {
      await ref.read(portyEpisodesProvider.notifier).remove(episode.id);
    } catch (_) {
      ref
          .read(alertProvider.notifier)
          .showError(message: 'porty_memory_error'.tr());
    }
  }

  Future<void> _dismissLoop(PortyEpisode episode, PortyOpenLoop loop) async {
    try {
      await ref
          .read(portyEpisodesProvider.notifier)
          .dismissLoop(episode.id, loop.id);
    } catch (_) {
      ref
          .read(alertProvider.notifier)
          .showError(message: 'porty_memory_error'.tr());
    }
  }

  Future<void> _deleteAllEpisodes() async {
    final confirmed = await ConfirmSheet.show(
      context,
      title: 'remember_delete_all_title'.tr(),
      body: 'remember_delete_all_body'.tr(),
      confirmLabel: 'remember_delete_all'.tr(),
    );
    if (!confirmed) return;
    try {
      await ref.read(portyEpisodesProvider.notifier).clear();
    } catch (_) {
      ref
          .read(alertProvider.notifier)
          .showError(message: 'porty_memory_error'.tr());
    }
  }

  Future<void> _deleteTopic(PortyTopic topic) async {
    try {
      await ref.read(portyTopicsProvider.notifier).remove(topic.ticker);
    } catch (_) {
      ref
          .read(alertProvider.notifier)
          .showError(message: 'porty_memory_error'.tr());
    }
  }

  Future<void> _delete(UserMemory memory) async {
    try {
      await ref.read(userMemoryProvider.notifier).remove(memory.id);
    } catch (_) {
      ref
          .read(alertProvider.notifier)
          .showError(message: 'porty_memory_error'.tr());
    }
  }

  Future<void> _clearAll() async {
    final confirmed = await ConfirmSheet.show(
      context,
      title: 'porty_memory_clear_title'.tr(),
      body: 'porty_memory_clear_body'.tr(),
      confirmLabel: 'porty_memory_clear_confirm'.tr(),
    );
    if (!confirmed) return;
    try {
      await ref.read(userMemoryProvider.notifier).clear();
      await ref.read(portyTopicsProvider.notifier).clear();
    } catch (_) {
      ref
          .read(alertProvider.notifier)
          .showError(message: 'porty_memory_error'.tr());
    }
  }

  Future<void> _tell(TellPortyPrompt prompt) async {
    if (ref.read(userMemoryProvider).memories.length >= UserMemory.maxPerUser) {
      ref
          .read(alertProvider.notifier)
          .showError(message: 'porty_memory_full'.tr());
      return;
    }
    final added = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => TellPortyScreen(prompt: prompt)),
    );
    if (added == true) {
      ref
          .read(alertProvider.notifier)
          .showSuccess(message: 'porty_memory_added'.tr());
    }
  }

  @override
  Widget buildView(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final state = ref.watch(userMemoryProvider);
    final memories = state.memories;
    final topics = ref.watch(portyTopicsProvider).topics;
    final episodesState = ref.watch(portyEpisodesProvider);
    final episodes = episodesState.episodes;
    final activity = ref.watch(portyActivityProvider);
    final dreamRun = ref.read(portyActivityProvider.notifier).undoableDream;
    final settings = ref.watch(portyAgentSettingsProvider).settings;
    // El estilo se muestra con el flag prendido o si ya hay algo guardado
    // (que el usuario pueda verlo y sacarlo). La edición no depende del
    // contrato: son columnas propias con RLS.
    final showStyle =
        (ref.watch(portyDreamingEnabledProvider).valueOrNull ?? false) ||
        settings.hasStyle;
    final remember = ref.watch(
      portyAgentSettingsProvider.select(
        (s) => s.settings.rememberConversations,
      ),
    );
    // El interruptor aparece con el flag prendido o si ya hay resúmenes que
    // el usuario tiene que poder ver y borrar.
    final showRemember =
        (ref.watch(portyEpisodesEnabledProvider).valueOrNull ?? false) ||
        episodes.isNotEmpty;

    return Scaffold(
      appBar: AppBar(),
      body:
          !state.loaded
              ? Center(
                child: PortyLoader(messages: LoaderPhrases.portyMemory.lines()),
              )
              : ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppDimens.pageHorizontal,
                  0,
                  AppDimens.pageHorizontal,
                  AppDimens.sp32,
                ),
                children: [
                  Row(
                    children: [
                      PortyChatLink(
                        child: const ExcludeSemantics(
                          child: PortyAvatar(size: 56, animated: true),
                        ),
                      ),
                      const SizedBox(width: AppDimens.sp12),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            'porty_memory_title'.tr(),
                            style: tt.displaySmall?.copyWith(
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.5,
                              height: 1.2,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppDimens.sp12),
                  Text(
                    memories.isEmpty
                        ? 'porty_memory_empty'.tr()
                        : 'porty_memory_body'.tr(),
                    style: tt.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: AppDimens.sp20),
                  if (dreamRun != null) ...[
                    PortyDreamNotice(
                      run: dreamRun,
                      busy: activity.undoing.contains(dreamRun.id),
                      onUndo: () => _undoDream(dreamRun),
                    ),
                    const SizedBox(height: AppDimens.sp16),
                  ],
                  // Sin nada anotado, las preguntas de Porty son lo primero.
                  if (memories.isEmpty) ...[
                    TellPortyPromptCards(onSelected: _tell),
                    const SizedBox(height: AppDimens.sp24),
                  ],
                  for (final category in UserMemoryCategory.values)
                    if (memories.any((m) => m.category == category)) ...[
                      _CategoryCard(
                        category: category,
                        memories: [
                          for (final m in memories)
                            if (m.category == category) m,
                        ],
                        onDelete: _delete,
                      ),
                      const SizedBox(height: AppDimens.sp16),
                    ],
                  if (topics.isNotEmpty) ...[
                    _TopicsCard(topics: topics, onDelete: _deleteTopic),
                    const SizedBox(height: AppDimens.sp16),
                  ],
                  if (showStyle) ...[
                    PortyStyleSection(
                      settings: settings,
                      onChanged:
                          ({length, level, tone}) => _saveStyle(
                            length: length,
                            level: level,
                            tone: tone,
                            notes: settings.styleNotes,
                          ),
                      onReset: _saveStyle,
                    ),
                    const SizedBox(height: AppDimens.sp16),
                  ],
                  if (showRemember) ...[
                    _RememberSwitch(
                      value: remember,
                      onChanged: _toggleRemember,
                    ),
                    const SizedBox(height: AppDimens.sp16),
                  ],
                  if (episodes.isNotEmpty) ...[
                    _EpisodesSection(
                      episodes: episodes,
                      onDelete: _deleteEpisode,
                      onDismissLoop: _dismissLoop,
                      onDeleteAll: _deleteAllEpisodes,
                    ),
                    const SizedBox(height: AppDimens.sp16),
                  ],
                  // Si falló la carga y no hay nada que mostrar, se avisa con
                  // reintento en vez de esconder la sección.
                  if (episodes.isEmpty &&
                      episodesState.loadFailed &&
                      (ref.watch(portyEpisodesEnabledProvider).valueOrNull ??
                          false)) ...[
                    Row(
                      key: const Key('porty_memory_episodes_error'),
                      children: [
                        Expanded(
                          child: Text(
                            'porty_memory_episodes_error'.tr(),
                            style: tt.bodyMedium?.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed:
                              () =>
                                  ref
                                      .read(portyEpisodesProvider.notifier)
                                      .load(),
                          child: Text('retry'.tr()),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppDimens.sp16),
                  ],
                  if (memories.isNotEmpty) ...[
                    const SizedBox(height: AppDimens.sp8),
                    _SectionLabel('tell_porty_more'.tr()),
                    TellPortyPromptCards(onSelected: _tell),
                    const SizedBox(height: AppDimens.sp8),
                  ],
                  // Las respuestas que mandó al equipo (S12): siempre se
                  // pueden ver y borrar.
                  Center(
                    child: TextButton(
                      onPressed:
                          () => context.pushNamed(SentSamplesRouter.routeName),
                      child: Text(
                        'sent_samples_title'.tr(),
                        style: tt.bodyMedium?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                  if (memories.isNotEmpty || topics.isNotEmpty)
                    Center(
                      child: TextButton(
                        onPressed: _clearAll,
                        child: Text(
                          'porty_memory_clear'.tr(),
                          style: tt.bodyMedium?.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.category,
    required this.memories,
    required this.onDelete,
  });

  final UserMemoryCategory category;
  final List<UserMemory> memories;
  final ValueChanged<UserMemory> onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: AppDimens.sp4,
            bottom: AppDimens.sp8,
          ),
          child: Text(
            'porty_memory_category_${category.storageValue}'.tr(),
            style: tt.labelSmall?.copyWith(
              color: colors.textSecondary,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
            ),
          ),
        ),
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: colors.surfaceCard,
            borderRadius: BorderRadius.circular(AppDimens.radiusLg),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            children: [
              for (final (i, memory) in memories.indexed) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    thickness: 1,
                    indent: AppDimens.cardPadding,
                    endIndent: AppDimens.cardPadding,
                    color: colors.border,
                  ),
                Padding(
                  padding: const EdgeInsets.only(
                    left: AppDimens.cardPadding,
                    top: AppDimens.sp4,
                    bottom: AppDimens.sp4,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          memory.content,
                          style: tt.bodyMedium?.copyWith(
                            color: colors.textPrimary,
                            height: 1.4,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'porty_memory_delete'.tr(),
                        onPressed: () => onDelete(memory),
                        icon: Icon(
                          Icons.close_rounded,
                          size: AppDimens.iconMd,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// De qué acciones le habló a Porty (`porty_topics`): lo arma la app con
/// cada charla. Se ven los más recientes y se borran de a uno.
class _TopicsCard extends StatelessWidget {
  const _TopicsCard({required this.topics, required this.onDelete});

  final List<PortyTopic> topics;
  final ValueChanged<PortyTopic> onDelete;

  /// Cuántos se muestran: el resto sigue guardado (hasta 50).
  static const visible = 10;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final shown = topics.take(visible).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionLabel('porty_memory_topics'.tr()),
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: colors.surfaceCard,
            borderRadius: BorderRadius.circular(AppDimens.radiusLg),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            children: [
              for (final (i, topic) in shown.indexed) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    thickness: 1,
                    indent: AppDimens.cardPadding,
                    endIndent: AppDimens.cardPadding,
                    color: colors.border,
                  ),
                Padding(
                  padding: const EdgeInsets.only(
                    left: AppDimens.cardPadding,
                    top: AppDimens.sp8,
                    bottom: AppDimens.sp8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${topic.ticker} · ${DateFormat.MMMd(Localizations.localeOf(context).toLanguageTag()).format(topic.lastAskedAt.toLocal())}',
                              style: tt.bodyMedium?.copyWith(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              topic.question,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tt.bodySmall?.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'porty_memory_delete'.tr(),
                        onPressed: () => onDelete(topic),
                        icon: Icon(
                          Icons.close_rounded,
                          size: AppDimens.iconMd,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// "Recordar mis charlas" (revisión de compliance §4.1). Fila editorial,
/// sin card: título, explicación y el interruptor.
class _RememberSwitch extends StatelessWidget {
  const _RememberSwitch({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppDimens.sp8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'remember_switch_title'.tr(),
                    style: tt.titleSmall?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: AppDimens.sp4),
                  Text(
                    'remember_switch_subtitle'.tr(),
                    style: tt.bodySmall?.copyWith(
                      color: colors.textSecondary,
                      height: 1.4,
                    ),
                  ),
                  if (!value) ...[
                    const SizedBox(height: AppDimens.sp4),
                    Text(
                      'remember_switch_off_hint'.tr(),
                      style: tt.bodySmall?.copyWith(
                        color: colors.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: AppDimens.sp12),
          Switch.adaptive(
            value: value,
            onChanged: onChanged,
            activeTrackColor: colors.accentBlue,
            activeThumbColor: colors.surfaceCard,
          ),
        ],
      ),
    );
  }
}

/// "Charlas recientes": el resumen de cada charla y sus pendientes. Se
/// borran de a una o todas juntas.
class _EpisodesSection extends StatelessWidget {
  const _EpisodesSection({
    required this.episodes,
    required this.onDelete,
    required this.onDismissLoop,
    required this.onDeleteAll,
  });

  final List<PortyEpisode> episodes;
  final ValueChanged<PortyEpisode> onDelete;
  final void Function(PortyEpisode episode, PortyOpenLoop loop) onDismissLoop;
  final VoidCallback onDeleteAll;

  /// Cuántos se muestran: el resto sigue guardado (hasta 50).
  static const visible = 10;

  @override
  Widget build(BuildContext context) {
    final colors = context.customColors;
    final tt = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final shown = episodes.take(visible).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: AppDimens.sp4),
          child: Semantics(
            header: true,
            child: Text(
              'remember_episodes_title'.tr(),
              style: tt.titleSmall?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        Column(
          children: [
            for (final (i, episode) in shown.indexed) ...[
              if (i > 0) Divider(height: 1, thickness: 1, color: colors.border),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppDimens.sp12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            DateFormat.MMMd(
                              locale,
                            ).format(episode.endedAt.toLocal()),
                            style: tt.bodyMedium?.copyWith(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            episode.summary,
                            style: tt.bodySmall?.copyWith(
                              color: colors.textSecondary,
                              height: 1.4,
                            ),
                          ),
                          for (final loop in episode.activeLoops)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: AppDimens.sp8,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${'remember_loop_prefix'.tr()} ${loop.text}',
                                    style: tt.bodySmall?.copyWith(
                                      color: colors.textPrimary,
                                      height: 1.4,
                                    ),
                                  ),
                                  TextButton(
                                    onPressed:
                                        () => onDismissLoop(episode, loop),
                                    style: TextButton.styleFrom(
                                      foregroundColor: colors.textSecondary,
                                      padding: EdgeInsets.zero,
                                      alignment: Alignment.centerLeft,
                                      minimumSize: const Size(
                                        AppDimens.touchTarget,
                                        AppDimens.touchTarget,
                                      ),
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    child: Text('remember_loop_dismiss'.tr()),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'porty_memory_delete'.tr(),
                      onPressed: () => onDelete(episode),
                      icon: Icon(
                        Icons.close_rounded,
                        size: AppDimens.iconMd,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: onDeleteAll,
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            child: Text(
              'remember_delete_all'.tr(),
              style: tt.bodyMedium?.copyWith(color: colors.textSecondary),
            ),
          ),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: AppDimens.sp4, bottom: AppDimens.sp8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: context.customColors.textSecondary,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.0,
      ),
    ),
  );
}
