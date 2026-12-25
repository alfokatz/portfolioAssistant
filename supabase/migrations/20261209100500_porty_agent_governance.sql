-- Porty agente, F7b-2: gobierno de avisos (presupuesto de push de fondo).
-- Spec: docs/superpowers/specs/2026-12-09-porty-agente-base.md (F7b + adenda de
-- compliance S5/S11). Revisión: docs/legal/reviews/2026-12-09-porty-agente.md (H15).
--
-- - Topes por plan de los avisos de Porty (`plan_limits`): proactivos por
--   semana (heartbeat) y de pedidos del usuario por día. Ya los creó
--   20261209100000_porty_agent_core.sql; acá se reafirman los valores que
--   aprobó el usuario (Free 1/3 · Premium 2/3 · Gold 3/3) por si alguien los tocó.
-- - Preferencias de push de Porty, separadas (H15): `porty_followup` (default
--   true: el usuario lo pidió) y `porty_heartbeat` (default false: opt-in).
-- - Kinds nuevos del outbox: `porty_followup` y `porty_heartbeat`.
-- - `agent_push_budget` y `agent_followup_push_status`: cuántos avisos lleva el
--   usuario en la ventana y si le queda cupo (solo service role).
-- - `push_dispatch_context` redefinida: suma `porty_heartbeat_7d` y
--   `porty_heartbeat_cap` para que `notify-dispatch` vuelva a mirar el tope
--   semanal (`skip weekly_budget`).
--
-- Idempotente: se puede volver a correr.

-- ---------------------------------------------------------------------------
-- Topes por plan
-- ---------------------------------------------------------------------------

alter table public.plan_limits
  add column if not exists agent_proactive_push_per_week int not null default 1,
  add column if not exists agent_followup_push_per_day int not null default 3;

update public.plan_limits set agent_proactive_push_per_week = 1, agent_followup_push_per_day = 3
where tier = 'free'
  and (agent_proactive_push_per_week, agent_followup_push_per_day) is distinct from (1, 3);
update public.plan_limits set agent_proactive_push_per_week = 2, agent_followup_push_per_day = 3
where tier = 'premium'
  and (agent_proactive_push_per_week, agent_followup_push_per_day) is distinct from (2, 3);
update public.plan_limits set agent_proactive_push_per_week = 3, agent_followup_push_per_day = 3
where tier = 'gold'
  and (agent_proactive_push_per_week, agent_followup_push_per_day) is distinct from (3, 3);

-- ---------------------------------------------------------------------------
-- Preferencias de push de Porty (H15)
-- ---------------------------------------------------------------------------

alter table public.notification_preferences
  add column if not exists porty_followup boolean not null default true,
  add column if not exists porty_heartbeat boolean not null default false;

-- ---------------------------------------------------------------------------
-- Kinds del outbox
-- ---------------------------------------------------------------------------

-- Lista vigente: 20261121100000_daily_brief.sql, más los dos de Porty.
alter table public.notification_outbox
  drop constraint if exists notification_outbox_kind_check;
alter table public.notification_outbox
  add constraint notification_outbox_kind_check check (kind in (
    'test', 'price_alert', 'big_move', 'big_move_digest', 'portfolio_move',
    'weekly_report', 'etoro_reconnect', 'earnings_tomorrow', 'earnings_result',
    'allocation_drift', 'watchlist_move', 'morning_brief',
    'contribution_reminder', 'daily_brief',
    'porty_followup', 'porty_heartbeat'
  ));

-- ---------------------------------------------------------------------------
-- Presupuestos de push (solo service role)
-- ---------------------------------------------------------------------------

-- Avisos proactivos (heartbeat) enviados o pendientes en 7 días móviles contra
-- el tope semanal del plan. Un pendiente sin log todavía cuenta (así dos
-- corridas seguidas no pasan el tope antes de que salga el primero).
create or replace function public.agent_push_budget(p_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_tier text;
  v_cap int;
  v_used int;
begin
  if p_user_id is null then
    raise exception 'user_required';
  end if;
  v_tier := coalesce(public._effective_tier(p_user_id), 'free');
  select agent_proactive_push_per_week into v_cap from public.plan_limits where tier = v_tier;
  v_cap := coalesce(v_cap,
    (select agent_proactive_push_per_week from public.plan_limits where tier = 'free'), 0);

  select
    (select count(*) from public.notification_log l
      where l.user_id = p_user_id and l.kind = 'porty_heartbeat'
        and l.sent_at > now() - interval '7 days')
    +
    (select count(*) from public.notification_outbox o
      where o.user_id = p_user_id and o.kind = 'porty_heartbeat'
        and o.status in ('pending', 'sending')
        and o.created_at > now() - interval '7 days'
        and not exists (select 1 from public.notification_log l where l.outbox_id = o.id))
  into v_used;

  return jsonb_build_object('used_7d', v_used, 'cap', v_cap, 'ok', v_used < v_cap, 'tier', v_tier);
end;
$$;

-- Push de pedidos del usuario (porty_followup) en 24 h móviles contra el tope
-- diario. Lo que pasa el tope va solo a la bandeja.
create or replace function public.agent_followup_push_status(p_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_tier text;
  v_cap int;
  v_used int;
begin
  if p_user_id is null then
    raise exception 'user_required';
  end if;
  v_tier := coalesce(public._effective_tier(p_user_id), 'free');
  select agent_followup_push_per_day into v_cap from public.plan_limits where tier = v_tier;
  v_cap := coalesce(v_cap,
    (select agent_followup_push_per_day from public.plan_limits where tier = 'free'), 0);

  select
    (select count(*) from public.notification_log l
      where l.user_id = p_user_id and l.kind = 'porty_followup'
        and l.sent_at > now() - interval '24 hours')
    +
    (select count(*) from public.notification_outbox o
      where o.user_id = p_user_id and o.kind = 'porty_followup'
        and o.status in ('pending', 'sending')
        and o.created_at > now() - interval '24 hours'
        and not exists (select 1 from public.notification_log l where l.outbox_id = o.id))
  into v_used;

  return jsonb_build_object('used_24h', v_used, 'cap', v_cap, 'ok', v_used < v_cap, 'tier', v_tier);
end;
$$;

revoke all on function public.agent_push_budget(uuid) from public, anon, authenticated;
revoke all on function public.agent_followup_push_status(uuid) from public, anon, authenticated;
grant execute on function public.agent_push_budget(uuid) to service_role;
grant execute on function public.agent_followup_push_status(uuid) to service_role;

-- ---------------------------------------------------------------------------
-- push_dispatch_context
-- ---------------------------------------------------------------------------

-- Cuerpo vigente: 20261121100000_daily_brief.sql, más:
--   - defaults de `porty_followup` / `porty_heartbeat` si no hay fila de preferencias,
--   - `porty_heartbeat` en el conteo de automáticas de 24 h,
--   - `porty_heartbeat_7d` (enviados en 7 días) y `porty_heartbeat_cap` (tope del plan).
-- Cambia el tipo de retorno: hay que borrarla antes (create or replace no deja).
drop function if exists public.push_dispatch_context(uuid[]);

create function public.push_dispatch_context(p_user_ids uuid[])
returns table (
  user_id uuid,
  tier text,
  prefs jsonb,
  devices jsonb,
  automatic_last_24h int,
  porty_heartbeat_7d int,
  porty_heartbeat_cap int
)
language sql
stable
security definer
set search_path = public
as $$
  select
    u.id,
    coalesce(public._effective_tier(u.id), 'free'),
    coalesce(
      (select to_jsonb(p) - 'user_id' - 'updated_at'
         from public.notification_preferences p where p.user_id = u.id),
      jsonb_build_object(
        'enabled', true, 'price_alerts', true, 'big_moves', true,
        'portfolio_moves', true, 'weekly_report', true, 'earnings', true,
        'service', true, 'morning_brief', true,
        'porty_followup', true, 'porty_heartbeat', false,
        'big_move_sensitivity', 'normal',
        'quiet_start', '22:00:00', 'quiet_end', '08:00:00',
        'show_amounts', false)
    ),
    coalesce(
      (select jsonb_agg(jsonb_build_object(
                'id', d.id, 'token', d.token, 'platform', d.platform,
                'locale', d.locale, 'timezone', d.timezone)
              order by d.last_seen_at desc)
         from public.push_devices d where d.user_id = u.id),
      '[]'::jsonb
    ),
    (select count(*)::int from public.notification_log l
      where l.user_id = u.id
        and l.sent_at > now() - interval '24 hours'
        and l.kind in ('big_move', 'big_move_digest', 'portfolio_move',
                       'weekly_report', 'earnings_tomorrow', 'earnings_result',
                       'allocation_drift', 'watchlist_move',
                       'morning_brief', 'daily_brief', 'porty_heartbeat')),
    (select count(*)::int from public.notification_log l
      where l.user_id = u.id
        and l.kind = 'porty_heartbeat'
        and l.sent_at > now() - interval '7 days'),
    coalesce(
      (select pl.agent_proactive_push_per_week from public.plan_limits pl
        where pl.tier = coalesce(public._effective_tier(u.id), 'free')),
      (select pl.agent_proactive_push_per_week from public.plan_limits pl where pl.tier = 'free'),
      0)
  from auth.users u
  where u.id = any (p_user_ids);
$$;

revoke all on function public.push_dispatch_context(uuid[]) from public, anon, authenticated;
grant execute on function public.push_dispatch_context(uuid[]) to service_role;
