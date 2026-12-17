-- Porty agente, ola 1: endurecimiento tras la revisión de seguridad.
-- Corrige 4 hallazgos de las migraciones 20261209100000 a 20261209100300 sin
-- editarlas (todavía no se aplicaron en ninguna base, pero las migraciones
-- commiteadas no se tocan).
--
-- 1. La guarda `porty_agent_guard` vivía en `app_config`, que se lee sin
--    sesión (y el tope global compartido permitía que cuentas free abrieran el
--    cortacircuito para todos). Pasa a `porty_agent_config` (RLS sin políticas:
--    solo service_role) y el cortacircuito se separa por plan: el gasto de
--    free nunca apaga a Premium ni a Gold.
-- 2. (Inyección guardada: se resuelve en la edge function `porty-episode` y en
--    `_shared/porty_agent/compliance.ts`; no hay cambio de esquema.)
-- 3. El tope diario de episodios cuenta por `cost_usd > 0` y no por `status`
--    (las corridas que perdieron la carrera quedan `skipped` pero gastaron).
-- 4. El cliente no puede escribir fechas: triggers fuerzan `created_at`,
--    `consented_at`, `undo_until` y `remember_notice_at` en `porty_actions`,
--    `porty_eval_samples` y `porty_agent_settings`.
--
-- Idempotente: se puede volver a correr.

-- ---------------------------------------------------------------------------
-- 1. Guarda fuera de app_config
-- ---------------------------------------------------------------------------

create table if not exists public.porty_agent_config (
  key text primary key check (key ~ '^[a-z_]{2,40}$'),
  value jsonb not null,
  updated_at timestamptz not null default now()
);

alter table public.porty_agent_config enable row level security;
-- Sin políticas a propósito: anon y authenticated no leen ni escriben nada.
revoke all on public.porty_agent_config from public, anon, authenticated;
grant select, insert, update, delete on public.porty_agent_config to service_role;

drop trigger if exists porty_agent_config_set_updated_at on public.porty_agent_config;
create trigger porty_agent_config_set_updated_at
  before update on public.porty_agent_config
  for each row execute function public.set_updated_at();

-- Se conserva lo que hubiera en app_config (si alguien ya lo ajustó) y se
-- borra esa clave pública.
insert into public.porty_agent_config (key, value)
select 'guard', value from public.app_config where key = 'porty_agent_guard'
on conflict (key) do nothing;

insert into public.porty_agent_config (key, value) values ('guard', jsonb_build_object(
  'enabled', true, 'model_calls', true, 'push', true,
  'episodes', true, 'followups', true, 'heartbeat', true, 'dreaming', true, 'evals', false,
  'max_hourly_usd', 2.0, 'max_daily_usd', 20.0, 'model', 'gpt-6-luna'))
on conflict (key) do nothing;

delete from public.app_config where key = 'porty_agent_guard';

-- Guardas vigentes y cortacircuito POR PLAN.
--  - max_hourly_usd / max_daily_usd: tope global. Sobre el gasto de TODOS los
--    planes corta a free; sobre el gasto de Premium+Gold corta a los pagos.
--  - tier_caps: tope propio de cada plan (hora y día). Free es el más bajo y
--    corta primero.
--  - breakers: {free, premium, gold} -> si el cortacircuito de ese plan está
--    abierto. El gasto de free no suma al de los planes pagos.
--  - breaker_open: el tope global sobre el gasto total (informativo).
create or replace function public.agent_guard()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_defaults constant jsonb := jsonb_build_object(
    'enabled', true, 'model_calls', true, 'push', true,
    'episodes', true, 'followups', true, 'heartbeat', true, 'dreaming', true, 'evals', false,
    'max_hourly_usd', 2.0, 'max_daily_usd', 20.0, 'model', 'gpt-6-luna');
  v_tier_defaults constant jsonb := jsonb_build_object(
    'free', jsonb_build_object('hourly', 0.5, 'daily', 5.0),
    'premium', jsonb_build_object('hourly', 1.0, 'daily', 10.0),
    'gold', jsonb_build_object('hourly', 1.0, 'daily', 10.0));
  v_row jsonb;
  v_guard jsonb;
  v_caps jsonb := '{}'::jsonb;
  v_cfg_caps jsonb;
  v_spent jsonb := '{}'::jsonb;
  v_breakers jsonb;
  v_hour numeric;
  v_day numeric;
  v_max_hour numeric;
  v_max_day numeric;
  v_paid_hour numeric;
  v_paid_day numeric;
  v_global_open boolean;
  v_paid_open boolean;
  t text;
  v_h numeric;
  v_d numeric;
begin
  select value into v_row from public.porty_agent_config where key = 'guard';
  -- Un valor que no es objeto se ignora (quedan los defaults).
  v_guard := v_defaults || case when jsonb_typeof(v_row) = 'object' then v_row else '{}'::jsonb end;

  -- Cada campo con el tipo equivocado vuelve a su default: un typo no puede
  -- dejar el tope sin efecto.
  if jsonb_typeof(v_guard -> 'max_hourly_usd') <> 'number' then
    v_guard := jsonb_set(v_guard, '{max_hourly_usd}', v_defaults -> 'max_hourly_usd');
  end if;
  if jsonb_typeof(v_guard -> 'max_daily_usd') <> 'number' then
    v_guard := jsonb_set(v_guard, '{max_daily_usd}', v_defaults -> 'max_daily_usd');
  end if;
  if jsonb_typeof(v_guard -> 'model') <> 'string' or coalesce(v_guard ->> 'model', '') = '' then
    v_guard := jsonb_set(v_guard, '{model}', v_defaults -> 'model');
  end if;
  if exists (
    select 1 from unnest(array['enabled', 'model_calls', 'push', 'episodes', 'followups',
                               'heartbeat', 'dreaming', 'evals']) k
    where jsonb_typeof(v_guard -> k) <> 'boolean'
  ) then
    select v_guard || coalesce(jsonb_object_agg(k, v_defaults -> k), '{}'::jsonb) into v_guard
    from unnest(array['enabled', 'model_calls', 'push', 'episodes', 'followups',
                      'heartbeat', 'dreaming', 'evals']) k
    where jsonb_typeof(v_guard -> k) <> 'boolean';
  end if;

  v_max_hour := (v_guard ->> 'max_hourly_usd')::numeric;
  v_max_day := (v_guard ->> 'max_daily_usd')::numeric;

  -- Topes por plan, cada número inválido vuelve a su default.
  v_cfg_caps := case when jsonb_typeof(v_guard -> 'tier_caps') = 'object'
                     then v_guard -> 'tier_caps' else '{}'::jsonb end;
  foreach t in array array['free', 'premium', 'gold'] loop
    v_caps := v_caps || jsonb_build_object(t, jsonb_build_object(
      'hourly', case when jsonb_typeof(v_cfg_caps -> t -> 'hourly') = 'number'
                     then v_cfg_caps -> t -> 'hourly' else v_tier_defaults -> t -> 'hourly' end,
      'daily', case when jsonb_typeof(v_cfg_caps -> t -> 'daily') = 'number'
                    then v_cfg_caps -> t -> 'daily' else v_tier_defaults -> t -> 'daily' end));
  end loop;
  v_guard := jsonb_set(v_guard, '{tier_caps}', v_caps);

  -- Gasto de las últimas 24 h por plan actual del usuario (un plan que no es
  -- premium ni gold cuenta como free).
  with per_user as (
    select user_id,
           coalesce(sum(cost_usd) filter (where created_at > now() - interval '1 hour'), 0) as h,
           coalesce(sum(cost_usd), 0) as d
    from public.porty_runs
    where created_at > now() - interval '24 hours' and cost_usd > 0
    group by user_id
  ), tiered as (
    select h, d,
           case when public._effective_tier(user_id) in ('premium', 'gold')
                then public._effective_tier(user_id) else 'free' end as tier
    from per_user
  )
  select coalesce(jsonb_object_agg(tier, jsonb_build_object('hour', h, 'day', d)), '{}'::jsonb)
    into v_spent
  from (select tier, sum(h) as h, sum(d) as d from tiered group by tier) s;

  v_hour := 0; v_day := 0; v_paid_hour := 0; v_paid_day := 0;
  foreach t in array array['free', 'premium', 'gold'] loop
    v_h := coalesce((v_spent -> t ->> 'hour')::numeric, 0);
    v_d := coalesce((v_spent -> t ->> 'day')::numeric, 0);
    v_spent := v_spent || jsonb_build_object(t, jsonb_build_object('hour', v_h, 'day', v_d));
    v_hour := v_hour + v_h;
    v_day := v_day + v_d;
    if t <> 'free' then
      v_paid_hour := v_paid_hour + v_h;
      v_paid_day := v_paid_day + v_d;
    end if;
  end loop;

  v_global_open := (v_hour > v_max_hour or v_day > v_max_day);
  v_paid_open := (v_paid_hour > v_max_hour or v_paid_day > v_max_day);

  v_breakers := '{}'::jsonb;
  foreach t in array array['free', 'premium', 'gold'] loop
    v_breakers := v_breakers || jsonb_build_object(t,
      (case when t = 'free' then v_global_open else v_paid_open end)
      or (v_spent -> t ->> 'hour')::numeric > (v_caps -> t ->> 'hourly')::numeric
      or (v_spent -> t ->> 'day')::numeric > (v_caps -> t ->> 'daily')::numeric);
  end loop;

  return v_guard || jsonb_build_object(
    'spent_hour_usd', v_hour,
    'spent_day_usd', v_day,
    'spent_by_tier', v_spent,
    'breakers', v_breakers,
    'breaker_open', v_global_open);
end;
$$;

revoke all on function public.agent_guard() from public, anon, authenticated;
grant execute on function public.agent_guard() to service_role;

-- ---------------------------------------------------------------------------
-- 3. Tope diario de episodios: por costo, no por status
-- ---------------------------------------------------------------------------

-- Igual que en 20261209100300, salvo `runs_today`: cuenta toda corrida de
-- episodio que gastó modelo hoy (`cost_usd > 0`), también las `skipped` de
-- pedidos en paralelo que perdieron la carrera.
create or replace function public.porty_episode_gate(p_user_id uuid, p_conversation_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_remember boolean;
  v_version int;
  v_notice_at timestamptz;
  v_runs int;
  v_turns int;
begin
  if p_user_id is null then
    raise exception 'user_required';
  end if;
  select remember_conversations, remember_notice_version, remember_notice_at
    into v_remember, v_version, v_notice_at
  from public.porty_agent_settings where user_id = p_user_id;

  select count(*)::int into v_runs
  from public.porty_runs
  where user_id = p_user_id and kind = 'episode'
    and cost_usd > 0
    and created_at >= date_trunc('day', now() at time zone 'utc') at time zone 'utc';

  select turn_count into v_turns
  from public.porty_episodes
  where user_id = p_user_id and conversation_id = p_conversation_id;

  return jsonb_build_object(
    'rollout', public._rollout_on('porty_episodes', p_user_id),
    'remember', coalesce(v_remember, true),
    'notice_version', v_version,
    'notice_at', v_notice_at,
    'runs_today', v_runs,
    'existing_turn_count', v_turns);
end;
$$;

revoke all on function public.porty_episode_gate(uuid, uuid) from public, anon, authenticated;
grant execute on function public.porty_episode_gate(uuid, uuid) to service_role;

-- ---------------------------------------------------------------------------
-- 4. Fechas que el cliente no puede escribir
-- ---------------------------------------------------------------------------

-- Los triggers solo corrigen a los roles de cliente (anon/authenticated). La
-- service role y las RPC security definer (current_user = dueño) escriben lo
-- que necesiten (migraciones, retención, pruebas de purga).

-- porty_actions: created_at = now(); undo_until lo calcula el servidor (7 días
-- si hay con qué deshacer, null si no). En update no se pueden mover.
create or replace function public.porty_actions_server_dates()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if current_user not in ('anon', 'authenticated') then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.created_at := now();
    new.undo_until := case when new.undo is null then null else now() + interval '7 days' end;
  else
    new.created_at := old.created_at;
    new.undo_until := old.undo_until;
  end if;
  return new;
end;
$$;

drop trigger if exists porty_actions_server_dates on public.porty_actions;
create trigger porty_actions_server_dates
  before insert or update on public.porty_actions
  for each row execute function public.porty_actions_server_dates();

-- porty_eval_samples: created_at y consented_at = now() (la muestra se manda
-- en el momento en que el usuario la acepta). En update no se mueven.
create or replace function public.porty_eval_samples_server_dates()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if current_user not in ('anon', 'authenticated') then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.created_at := now();
    new.consented_at := case when new.consented_at is null then null else now() end;
  else
    new.created_at := old.created_at;
    new.consented_at := old.consented_at;
  end if;
  return new;
end;
$$;

drop trigger if exists porty_eval_samples_server_dates on public.porty_eval_samples;
create trigger porty_eval_samples_server_dates
  before insert or update on public.porty_eval_samples
  for each row execute function public.porty_eval_samples_server_dates();

-- porty_agent_settings: updated_at = now(); remember_notice_at lo fija el
-- servidor cuando cambia remember_notice_version (y se conserva si no cambia).
create or replace function public.porty_agent_settings_server_dates()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if current_user not in ('anon', 'authenticated') then
    return new;
  end if;
  new.updated_at := now();
  if tg_op = 'INSERT' then
    new.remember_notice_at := case when new.remember_notice_version is null then null else now() end;
  elsif new.remember_notice_version is distinct from old.remember_notice_version then
    new.remember_notice_at := case when new.remember_notice_version is null then null else now() end;
  else
    new.remember_notice_at := old.remember_notice_at;
  end if;
  return new;
end;
$$;

drop trigger if exists porty_agent_settings_server_dates on public.porty_agent_settings;
create trigger porty_agent_settings_server_dates
  before insert or update on public.porty_agent_settings
  for each row execute function public.porty_agent_settings_server_dates();
