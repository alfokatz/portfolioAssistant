-- Prende para todos los interruptores que seguían apagados (decisión del
-- usuario del 24/12/2026). Conserva `users` y las demás claves de cada uno.
--
-- Al llegar a producción prende también ahí. Pendientes de compliance antes de
-- eso: docs/legal/reviews/2026-12-09-porty-agente.md y docs/runbooks/porty-agent.md.
--
-- Para apagar uno:
--   update public.app_config set value = jsonb_set(value, '{percent}', '0'),
--     updated_at = now() where key = '<clave>';
--
-- No se toca `porty_agent_config.guard.evals`: corre evals pagas y no cambia
-- nada para el usuario.

update public.app_config
   set value = jsonb_set(value, '{percent}', '100'), updated_at = now()
 where key in (
   'daily_brief',
   'paywall_annual_first',
   'porty_action_batch',
   'porty_answer_feedback',
   'porty_chat_import',
   'porty_dividends',
   'porty_dreaming',
   'porty_episodes',
   'porty_followups',
   'porty_goal_contributions',
   'porty_heartbeat',
   'porty_lean_prompt',
   'porty_opening',
   'porty_price_performance',
   'porty_simulate',
   'porty_streaming',
   'porty_why_moved',
   'porty_xray',
   'widget_teasers_android',
   'widget_teasers_ios'
 )
   and value -> 'percent' is distinct from '100'::jsonb;

-- Notificaciones: usa `enabled` en vez de porcentaje.
update public.app_config
   set value = jsonb_set(value, '{enabled}', 'true'), updated_at = now()
 where key = 'push' and value -> 'enabled' is distinct from 'true'::jsonb;
