-- Porty agente, F7a: núcleo de gobierno.
-- Spec: docs/superpowers/specs/2026-12-09-porty-agente-base.md (F7a + adenda de
-- compliance S1/S6). Revisión: docs/legal/reviews/2026-12-09-porty-agente.md.
--
-- - `porty_runs`: libro de todo trabajo del modelo fuera del chat (costo,
--   decisión y motivo). La app lee solo columnas "públicas"; lo interno
--   (costo, modelo, tokens, leases, undo) es de la service role.
-- - `porty_agent_settings`: preferencias del agente, una fila por usuario.
--   S1: el aviso de "Recordar mis charlas" queda registrado (versión + fecha)
--   y los avisos proactivos arrancan APAGADOS (opt-in explícito).
-- - Topes por plan en `plan_limits`, precio estándar de gpt-6-luna, flags de
--   rollout (todos en 0 %) y el objeto de guardas `porty_agent_guard`.
-- - RPCs de la service role: agent_guard, agent_budget_status, agent_record_run.
-- - Retención (S6): porty_runs vacía `looked_at`/`outcome` a los 90 días y
--   borra la fila a los 13 meses.
--
-- Idempotente: se puede volver a correr.

-- ---------------------------------------------------------------------------
-- porty_runs
-- ---------------------------------------------------------------------------

create table if not exists public.porty_runs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  kind text not null check (kind in ('episode', 'followup', 'heartbeat', 'dream', 'eval')),
  source_id uuid,                 -- schedule_id / episode_id / null
  due_at timestamptz,             -- ocurrencia agendada (idempotencia)
  status text not null default 'running' check (status in
    ('running', 'silent', 'delivered', 'done', 'degraded', 'skipped', 'failed')),
  reason text check (reason ~ '^[a-z_]{2,40}$'),
  -- no_signal | cooldown | budget | push_budget | plan | kill_switch | breaker_open
  -- | compliance_block | numbers_block | fallback_template | too_short | daily_cap
  -- | no_notice | error
  attempts int not null default 0,
  locked_until timestamptz,
  model text,
  prompt_tokens int not null default 0,
  cached_tokens int not null default 0,
  completion_tokens int not null default 0,
  cost_usd numeric(12, 6) not null default 0,
  looked_at jsonb not null default '{}'::jsonb check (pg_column_size(looked_at) <= 4096),
  message_id uuid,                -- porty_messages (F4)
  outcome jsonb not null default '{}'::jsonb check (pg_column_size(outcome) <= 2048),
  undo jsonb check (undo is null or pg_column_size(undo) <= 16384),  -- F6
  visible boolean not null default true,
  created_at timestamptz not null default now(),
  finished_at timestamptz,
  unique (kind, source_id, due_at)
);

create index if not exists porty_runs_user_created_idx
  on public.porty_runs (user_id, created_at desc);
create index if not exists porty_runs_cost_idx
  on public.porty_runs (created_at) where cost_usd > 0;

alter table public.porty_runs enable row level security;

drop policy if exists "porty_runs select own" on public.porty_runs;
create policy "porty_runs select own" on public.porty_runs
  for select to authenticated using (user_id = auth.uid());

-- La app no escribe nunca, y solo lee columnas "visibles" (sin costo, modelo,
-- tokens, intentos, leases ni undo). Los default privileges de Supabase le
-- dan todo a anon/authenticated en tablas nuevas: se revoca y se suma lo justo.
revoke all on public.porty_runs from public, anon, authenticated;
grant select (id, user_id, kind, source_id, due_at, status, reason, looked_at,
              message_id, outcome, visible, created_at, finished_at)
  on public.porty_runs to authenticated;
grant select, insert, update, delete on public.porty_runs to service_role;

-- ---------------------------------------------------------------------------
-- porty_agent_settings
-- ---------------------------------------------------------------------------

create table if not exists public.porty_agent_settings (
  user_id uuid primary key default auth.uid() references auth.users (id) on delete cascade,
  -- Efectivo solo con el aviso reconocido (remember_notice_at no nulo y con la
  -- versión vigente): el servidor lo exige (S1/S2).
  remember_conversations boolean not null default true,
  remember_notice_version int check (remember_notice_version is null or remember_notice_version >= 1),
  remember_notice_at timestamptz,        -- null = no vio el aviso
  heartbeat_enabled boolean not null default false,   -- opt-in; efectivo si el plan lo incluye
  proactive_push boolean not null default false,      -- opt-in
  timezone text not null default 'America/Argentina/Buenos_Aires'
    -- _valid_timezone devuelve la zona si es válida o 'UTC' si no.
    check (public._valid_timezone(timezone) = timezone),  -- la app la actualiza al abrir
  answer_length text check (answer_length in ('short', 'medium', 'long')),           -- F6
  answer_level text check (answer_level in ('basic', 'intermediate', 'advanced')),   -- F6
  answer_tone text check (answer_tone in ('casual', 'neutral')),                     -- F6
  style_notes text check (char_length(style_notes) <= 140),                          -- F6
  style_source text check (style_source in ('dream', 'user')),                       -- F6
  style_updated_at timestamptz,
  updated_at timestamptz not null default now(),
  -- Versión y fecha del aviso van juntas.
  check ((remember_notice_version is null) = (remember_notice_at is null))
);

drop trigger if exists porty_agent_settings_set_updated_at on public.porty_agent_settings;
create trigger porty_agent_settings_set_updated_at
  before update on public.porty_agent_settings
  for each row execute function public.set_updated_at();

alter table public.porty_agent_settings enable row level security;

drop policy if exists "porty_agent_settings select own" on public.porty_agent_settings;
create policy "porty_agent_settings select own" on public.porty_agent_settings
  for select to authenticated using (user_id = auth.uid());

drop policy if exists "porty_agent_settings insert own" on public.porty_agent_settings;
create policy "porty_agent_settings insert own" on public.porty_agent_settings
  for insert to authenticated with check (user_id = auth.uid());

drop policy if exists "porty_agent_settings update own" on public.porty_agent_settings;
create policy "porty_agent_settings update own" on public.porty_agent_settings
  for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

revoke all on public.porty_agent_settings from public, anon, authenticated;
grant select, insert, update on public.porty_agent_settings to authenticated;
grant select, insert, update, delete on public.porty_agent_settings to service_role;

-- ---------------------------------------------------------------------------
-- Límites por plan (valores aprobados por el usuario)
-- ---------------------------------------------------------------------------

alter table public.plan_limits
  add column if not exists agent_monthly_usd numeric(8, 4) not null default 0.03,
  add column if not exists agent_schedules int not null default 1,
  add column if not exists heartbeat_cadence text not null default 'none'
    check (heartbeat_cadence in ('none', 'weekly', 'daily')),
  add column if not exists agent_proactive_push_per_week int not null default 1,
  add column if not exists agent_followup_push_per_day int not null default 3;

-- free 0.03/1/none/1/3 · premium 0.10/10/weekly/2/3 · gold 0.25/30/daily/3/3
update public.plan_limits set
  agent_monthly_usd = 0.03, agent_schedules = 1, heartbeat_cadence = 'none',
  agent_proactive_push_per_week = 1, agent_followup_push_per_day = 3
where tier = 'free';
update public.plan_limits set
  agent_monthly_usd = 0.10, agent_schedules = 10, heartbeat_cadence = 'weekly',
  agent_proactive_push_per_week = 2, agent_followup_push_per_day = 3
where tier = 'premium';
update public.plan_limits set
  agent_monthly_usd = 0.25, agent_schedules = 30, heartbeat_cadence = 'daily',
  agent_proactive_push_per_week = 3, agent_followup_push_per_day = 3
where tier = 'gold';

-- ---------------------------------------------------------------------------
-- Precio del modelo de fondo (tarifa estándar, sin service_tier fast)
-- ---------------------------------------------------------------------------

-- allowed = false: el proxy ai-chat no acepta esta clave como modelo. Es solo
-- la tarifa con la que `porty_agent` calcula el costo de lo que corre en fondo.
insert into public.model_prices (model, input_per_mtok, cached_input_per_mtok, output_per_mtok, allowed)
values ('gpt-6-luna:standard', 0.10, 0.01, 0.50, false)
on conflict (model) do nothing;

-- ---------------------------------------------------------------------------
-- Flags de rollout y guardas
-- ---------------------------------------------------------------------------

insert into public.app_config (key, value) values
  ('porty_episodes',        '{"percent": 0, "users": []}'::jsonb),
  ('porty_action_batch',    '{"percent": 0, "users": []}'::jsonb),
  ('porty_answer_feedback', '{"percent": 0, "users": []}'::jsonb),
  ('porty_opening',         '{"percent": 0, "users": []}'::jsonb),
  ('porty_followups',       '{"percent": 0, "users": []}'::jsonb),
  ('porty_heartbeat',       '{"percent": 0, "users": []}'::jsonb),
  ('porty_dreaming',        '{"percent": 0, "users": []}'::jsonb),
  ('porty_agent_guard', jsonb_build_object(
    'enabled', true,
    'model_calls', true,
    'push', true,
    'episodes', true, 'followups', true, 'heartbeat', true, 'dreaming', true, 'evals', false,
    'max_hourly_usd', 2.0,
    'max_daily_usd', 20.0,
    'model', 'gpt-6-luna'))
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- RPCs de la service role
-- ---------------------------------------------------------------------------

-- Guardas vigentes (con los valores por defecto donde falte algo) y el
-- cortacircuito calculado: se abre si lo gastado en la última hora o en el
-- día (UTC móvil de 24 h) supera el tope.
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
  v_row jsonb;
  v_guard jsonb;
  v_hour numeric;
  v_day numeric;
  v_max_hour numeric;
  v_max_day numeric;
begin
  select value into v_row from public.app_config where key = 'porty_agent_guard';
  -- Un valor que no es objeto se ignora (quedan los defaults).
  v_guard := v_defaults || case when jsonb_typeof(v_row) = 'object' then v_row else '{}'::jsonb end;

  -- Cada campo con el tipo equivocado vuelve a su default: un typo en
  -- app_config no puede dejar el tope sin efecto.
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
    -- Un booleano mal escrito: se toma el default de ese campo.
    select v_guard || coalesce(jsonb_object_agg(k, v_defaults -> k), '{}'::jsonb) into v_guard
    from unnest(array['enabled', 'model_calls', 'push', 'episodes', 'followups',
                      'heartbeat', 'dreaming', 'evals']) k
    where jsonb_typeof(v_guard -> k) <> 'boolean';
  end if;

  v_max_hour := (v_guard ->> 'max_hourly_usd')::numeric;
  v_max_day := (v_guard ->> 'max_daily_usd')::numeric;

  select coalesce(sum(cost_usd) filter (where created_at > now() - interval '1 hour'), 0),
         coalesce(sum(cost_usd), 0)
    into v_hour, v_day
  from public.porty_runs
  where created_at > now() - interval '24 hours' and cost_usd > 0;

  return v_guard || jsonb_build_object(
    'spent_hour_usd', v_hour,
    'spent_day_usd', v_day,
    'breaker_open', (v_hour > v_max_hour or v_day > v_max_day));
end;
$$;

-- Gasto del mes calendario UTC del usuario contra el tope de su plan.
-- El plan se lee de nuevo en cada llamada (un Gold vencido cuenta como Free).
create or replace function public.agent_budget_status(p_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_tier text;
  v_cap numeric;
  v_spent numeric;
  v_month_start timestamptz := date_trunc('month', now() at time zone 'utc') at time zone 'utc';
begin
  if p_user_id is null then
    raise exception 'user_required';
  end if;
  v_tier := coalesce(public._effective_tier(p_user_id), 'free');
  select agent_monthly_usd into v_cap from public.plan_limits where tier = v_tier;
  v_cap := coalesce(v_cap, (select agent_monthly_usd from public.plan_limits where tier = 'free'), 0);
  select coalesce(sum(cost_usd), 0) into v_spent
  from public.porty_runs
  where user_id = p_user_id and created_at >= v_month_start;
  return jsonb_build_object(
    'spent_month_usd', v_spent,
    'cap_usd', v_cap,
    'ok', v_spent < v_cap,
    'tier', v_tier);
end;
$$;

-- Registra una corrida ya terminada (episodios, dreaming). Valida lo mínimo;
-- los check de la tabla hacen el resto. Devuelve el id.
create or replace function public.agent_record_run(p jsonb)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_status text := coalesce(p ->> 'status', 'done');
  v_id uuid;
begin
  if p is null or jsonb_typeof(p) <> 'object' then
    raise exception 'invalid_run';
  end if;
  if (p ->> 'user_id') is null or (p ->> 'kind') is null then
    raise exception 'invalid_run';
  end if;

  insert into public.porty_runs (
    user_id, kind, source_id, due_at, status, reason, attempts, model,
    prompt_tokens, cached_tokens, completion_tokens, cost_usd,
    looked_at, message_id, outcome, undo, visible, finished_at
  ) values (
    (p ->> 'user_id')::uuid,
    p ->> 'kind',
    nullif(p ->> 'source_id', '')::uuid,
    nullif(p ->> 'due_at', '')::timestamptz,
    v_status,
    nullif(p ->> 'reason', ''),
    coalesce((p ->> 'attempts')::int, 0),
    nullif(p ->> 'model', ''),
    greatest(coalesce((p ->> 'prompt_tokens')::int, 0), 0),
    greatest(coalesce((p ->> 'cached_tokens')::int, 0), 0),
    greatest(coalesce((p ->> 'completion_tokens')::int, 0), 0),
    greatest(coalesce((p ->> 'cost_usd')::numeric, 0), 0),
    coalesce(p -> 'looked_at', '{}'::jsonb),
    nullif(p ->> 'message_id', '')::uuid,
    coalesce(p -> 'outcome', '{}'::jsonb),
    case when jsonb_typeof(p -> 'undo') = 'object' then p -> 'undo' else null end,
    coalesce((p ->> 'visible')::boolean, true),
    case when v_status = 'running' then null else now() end
  )
  returning id into v_id;
  return v_id;
end;
$$;

revoke all on function public.agent_guard() from public, anon, authenticated;
revoke all on function public.agent_budget_status(uuid) from public, anon, authenticated;
revoke all on function public.agent_record_run(jsonb) from public, anon, authenticated;
grant execute on function public.agent_guard() to service_role;
grant execute on function public.agent_budget_status(uuid) to service_role;
grant execute on function public.agent_record_run(jsonb) to service_role;

-- ---------------------------------------------------------------------------
-- Retención de porty_runs (S6): 90 días el detalle, 13 meses la fila (el
-- costo se conserva para contabilidad hasta entonces).
-- ---------------------------------------------------------------------------

create or replace function public.porty_runs_purge()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_cleared int;
  v_deleted int;
begin
  -- Primero se borra lo viejo y después se vacía el resto (así lo que se
  -- borra no se cuenta dos veces).
  delete from public.porty_runs where created_at < now() - interval '13 months';
  get diagnostics v_deleted = row_count;

  update public.porty_runs
  set looked_at = '{}'::jsonb, outcome = '{}'::jsonb
  where created_at < now() - interval '90 days'
    and (looked_at <> '{}'::jsonb or outcome <> '{}'::jsonb);
  get diagnostics v_cleared = row_count;

  return v_cleared + v_deleted;
end;
$$;

revoke all on function public.porty_runs_purge() from public, anon, authenticated;
grant execute on function public.porty_runs_purge() to service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('porty-runs-retention', '29 6 * * *', $c$select public.porty_runs_purge()$c$);
  end if;
end $$;
