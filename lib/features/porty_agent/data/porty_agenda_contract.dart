/// Nombres del contrato de la agenda de Porty (tablas, RPCs, errores). Un
/// solo lugar para ajustarlos si el backend los cambia. Fuente: spec
/// 2026-12-09-porty-agente-base.md, F4a (y el contrato de backend si ya
/// existe en `docs/superpowers/specs/2026-12-09-porty-agenda-contrato.md`).
abstract final class PortyAgendaContract {
  static const schedulesTable = 'porty_schedules';
  static const messagesTable = 'porty_messages';

  /// Columnas con grant de lectura para `authenticated` (no incluye `run_id`):
  /// un `select *` da 42501.
  static const messageColumns =
      'id,user_id,schedule_id,kind,title,body,detail,question_key,question,'
      'facts,chips,language,created_at,read_at,dismissed_at,feedback,expires_at,'
      'variant,headlines,ai_ordered';

  /// Insert y update directos están revocados: se escribe por RPC.
  static const createScheduleRpc = 'porty_schedule_create';
  static const updateScheduleRpc = 'porty_schedule_update';
  static const setStatusRpc = 'porty_schedule_set_status';

  /// `porty_message_mark(p_id uuid, p_action text)`.
  static const markMessageRpc = 'porty_message_mark';

  /// Errores de los triggers (texto del mensaje de Postgres).
  static const limitReachedError = 'porty_schedule_limit_reached';
  static const disabledError = 'porty_followups_disabled';
  static const planLockedError = 'porty_schedule_plan_locked';

  /// Estados de un pedido.
  static const statusActive = 'active';
  static const statusPaused = 'paused';
  static const statusDone = 'done';
  static const statusCancelled = 'cancelled';
  static const statusFailed = 'failed';

  /// Los que se listan en la pantalla (lo terminado o cancelado no).
  static const listedStatuses = [statusActive, statusPaused, statusFailed];

  /// Tope de tickers por pedido (`params.tickers`).
  static const maxTickers = 5;
  static const maxTitle = 80;
  static const maxNote = 280;

  /// F4b: "lo que Porty vigila". Lectura, alta, edición y borrado directos;
  /// `last_signal` y `params_key` no tienen grant (un `select()` a secas da
  /// 42501).
  static const watchTable = 'porty_watch_items';
  static const watchColumns =
      'id,user_id,check_kind,params,enabled,source,reason_key,reason_args,'
      'cooldown_days,last_checked_at,last_fired_at,created_at';

  /// Tope fijo de ítems por usuario (sin paywall).
  static const maxWatchItems = 20;

  static const heartbeatDisabledError = 'porty_heartbeat_disabled';
  static const watchLimitError = 'porty_watch_limit_reached';
  static const watchInvalidError = 'porty_watch_invalid';

  /// Violación de unicidad (mismo `check_kind` + `params`).
  static const uniqueViolationCode = '23505';
}
