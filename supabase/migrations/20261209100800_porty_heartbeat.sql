-- Porty agente, F4b: heartbeat y "lo que Porty vigila".
-- Spec: docs/superpowers/specs/2026-12-09-porty-agente-base.md (F4b) y
-- docs/superpowers/specs/2026-12-09-porty-agenda-contrato.md (secciones 9-11).
--
-- - `porty_watch_items`: lo que Porty mira por el usuario (RLS propia, tope 20,
--   `params` validado y normalizado por `check_kind`).
-- - `porty_watch_seed(user)`: siembra los ítems `default` (solo service role).
-- - `agent_claim_heartbeat`: reclama la ventana de heartbeat de cada usuario
--   (Premium semanal lunes 09:00 local, Gold diaria lunes a viernes 08:30
--   local). Idempotente por ventana: `unique (kind, source_id, due_at)` con
--   `source_id = user_id`. Solo con `_rollout_on('porty_heartbeat')`,
--   `heartbeat_enabled` y un plan con cadencia.
-- - `agent_heartbeat_context(user)`: lo que el runner necesita para evaluar.
-- - `agent_run_spend`, `agent_deliver`, `agent_finish_run` (copias de
--   20261209100600) ahora aceptan corridas `heartbeat`: el mensaje sale con
--   `kind = 'heartbeat'` y el push del outbox con `porty_heartbeat`; al cerrar
--   anota `last_checked_at` / `last_fired_at` / `last_signal` de los ítems.
-- - cron `porty-agent-heartbeat` (cada 30 min, solo con el flag prendido).
--
-- Idempotente.

-- ---------------------------------------------------------------------------
-- porty_watch_items
-- ---------------------------------------------------------------------------

create table if not exists public.porty_watch_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  check_kind text not null check (check_kind in
    ('concentration', 'goal_pace', 'alert_near', 'topic_move', 'plan_drift', 'earnings_soon', 'big_move')),
  params jsonb not null default '{}'::jsonb check (pg_column_size(params) <= 512),
  params_key text generated always as (md5(params::text)) stored,
  enabled boolean not null default true,
  source text not null default 'default' check (source in ('default', 'porty', 'user')),
  reason_key text check (reason_key ~ '^[a-z0-9_]{3,80}$'),
  reason_args jsonb not null default '{}'::jsonb check (pg_column_size(reason_args) <= 512),
  cooldown_days int not null default 7 check (cooldown_days between 1 and 30),
  last_checked_at timestamptz,
  last_fired_at timestamptz,
  last_signal text check (last_signal is null or char_length(last_signal) <= 120),
  created_at timestamptz not null default now(),
  unique (user_id, check_kind, params_key)
);

create index if not exists porty_watch_items_user_idx on public.porty_watch_items (user_id);

alter table public.porty_watch_items enable row level security;

drop policy if exists "porty_watch_items select own" on public.porty_watch_items;
create policy "porty_watch_items select own" on public.porty_watch_items
  for select to authenticated using (user_id = auth.uid());

drop policy if exists "porty_watch_items insert own" on public.porty_watch_items;
create policy "porty_watch_items insert own" on public.porty_watch_items
  for insert to authenticated
  with check (user_id = auth.uid() and source in ('user', 'porty'));

drop policy if exists "porty_watch_items update own" on public.porty_watch_items;
create policy "porty_watch_items update own" on public.porty_watch_items
  for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists "porty_watch_items delete own" on public.porty_watch_items;
create policy "porty_watch_items delete own" on public.porty_watch_items
  for delete to authenticated using (user_id = auth.uid());

-- La app lee todo menos `last_signal` y `params_key` (internas), da de alta
-- con lo suyo y edita solo `enabled` y `cooldown_days`.
revoke all on public.porty_watch_items from public, anon, authenticated;
grant select (id, user_id, check_kind, params, enabled, source, reason_key, reason_args, cooldown_days,
              last_checked_at, last_fired_at, created_at)
  on public.porty_watch_items to authenticated;
grant insert (check_kind, params, enabled, source, reason_key, reason_args, cooldown_days)
  on public.porty_watch_items to authenticated;
grant update (enabled, cooldown_days) on public.porty_watch_items to authenticated;
grant delete on public.porty_watch_items to authenticated;
grant select, insert, update, delete on public.porty_watch_items to service_role;

create or replace function public._porty_watch_invalid(p_reason text)
returns void
language plpgsql
immutable
as $$
begin
  raise exception 'porty_watch_invalid' using errcode = 'P0001', hint = p_reason;
end;
$$;

-- Valida y normaliza `params` por `check_kind`; tope de 20 ítems por usuario;
-- flag apagado = no se da de alta (igual que los pedidos).
create or replace function public._porty_watch_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  p jsonb := coalesce(new.params, '{}'::jsonb);
  v_ticker text;
  v_thr numeric;
  v_goal uuid;
  v_out jsonb := '{}'::jsonb;
begin
  if jsonb_typeof(p) <> 'object' then
    perform public._porty_watch_invalid('invalid_params');
  end if;
  if not public._rollout_on('porty_heartbeat', new.user_id) then
    raise exception 'porty_heartbeat_disabled' using errcode = 'P0001';
  end if;

  -- Ticker (opcional u obligatorio según el chequeo).
  if p ? 'ticker' and jsonb_typeof(p -> 'ticker') <> 'null' then
    if jsonb_typeof(p -> 'ticker') <> 'string' then
      perform public._porty_watch_invalid('invalid_ticker');
    end if;
    v_ticker := upper(btrim(p ->> 'ticker'));
    if v_ticker !~ '^[A-Z0-9.\-]{1,15}$' then
      perform public._porty_watch_invalid('invalid_ticker');
    end if;
  end if;

  -- Umbral (solo los chequeos que lo usan).
  if p ? 'threshold' and jsonb_typeof(p -> 'threshold') <> 'null' then
    if jsonb_typeof(p -> 'threshold') <> 'number' then
      perform public._porty_watch_invalid('invalid_threshold');
    end if;
    v_thr := (p ->> 'threshold')::numeric;
  end if;

  case new.check_kind
    when 'concentration' then
      v_thr := coalesce(v_thr, 40);
      if v_thr < 10 or v_thr > 90 then perform public._porty_watch_invalid('invalid_threshold'); end if;
      v_out := jsonb_build_object('threshold', v_thr);
    when 'big_move' then
      v_thr := coalesce(v_thr, 5);
      if v_thr < 2 or v_thr > 30 then perform public._porty_watch_invalid('invalid_threshold'); end if;
      v_out := jsonb_build_object('threshold', v_thr);
      if v_ticker is not null then v_out := v_out || jsonb_build_object('ticker', v_ticker); end if;
    when 'topic_move' then
      if v_ticker is null then perform public._porty_watch_invalid('ticker_required'); end if;
      v_thr := coalesce(v_thr, 5);
      if v_thr < 2 or v_thr > 30 then perform public._porty_watch_invalid('invalid_threshold'); end if;
      v_out := jsonb_build_object('threshold', v_thr, 'ticker', v_ticker);
    when 'goal_pace' then
      if not (p ? 'goal_id') or jsonb_typeof(p -> 'goal_id') <> 'string' then
        perform public._porty_watch_invalid('goal_required');
      end if;
      begin
        v_goal := (p ->> 'goal_id')::uuid;
      exception when invalid_text_representation then
        perform public._porty_watch_invalid('goal_required');
      end;
      if not exists (select 1 from public.user_goals g
                     where g.id = v_goal and g.user_id = new.user_id and g.status = 'active') then
        perform public._porty_watch_invalid('goal_not_found');
      end if;
      v_out := jsonb_build_object('goal_id', v_goal);
    when 'alert_near', 'earnings_soon' then
      if v_ticker is not null then v_out := jsonb_build_object('ticker', v_ticker); end if;
    when 'plan_drift' then
      v_out := '{}'::jsonb;
    else
      null;   -- lo rechaza el check de la tabla (23514)
  end case;
  new.params := v_out;

  -- Los `default` (los siembra el servidor, a lo sumo 7) no cuentan contra el
  -- tope: un usuario lleno no puede trabar el claim del heartbeat.
  if tg_op = 'INSERT' and new.source <> 'default' then
    perform pg_advisory_xact_lock(hashtext('porty_watch:' || new.user_id::text));
    if (select count(*) from public.porty_watch_items where user_id = new.user_id) >= 20 then
      raise exception 'porty_watch_limit_reached' using errcode = 'P0001',
        detail = json_build_object('limit', 20)::text;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists porty_watch_guard on public.porty_watch_items;
create trigger porty_watch_guard
  before insert on public.porty_watch_items
  for each row execute function public._porty_watch_guard();

-- Siembra los ítems `default` (la primera vez que el usuario entra al
-- heartbeat). Idempotente: lo que ya existe no se duplica.
create or replace function public.porty_watch_seed(p_user_id uuid)
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  v_n int := 0;
  v_k int;
  v_goal uuid;
begin
  if p_user_id is null then
    raise exception 'user_required';
  end if;
  insert into public.porty_watch_items (user_id, check_kind, params, source, reason_key)
  values (p_user_id, 'concentration', '{"threshold": 40}', 'default', 'default_concentration')
  on conflict (user_id, check_kind, params_key) do nothing;
  get diagnostics v_k = row_count; v_n := v_n + v_k;

  for v_goal in
    select id from public.user_goals where user_id = p_user_id and status = 'active'
    order by created_at limit 5
  loop
    insert into public.porty_watch_items (user_id, check_kind, params, source, reason_key)
    values (p_user_id, 'goal_pace', jsonb_build_object('goal_id', v_goal), 'default', 'default_goal_pace')
    on conflict (user_id, check_kind, params_key) do nothing;
    get diagnostics v_k = row_count; v_n := v_n + v_k;
  end loop;

  if exists (select 1 from public.allocation_plans where user_id = p_user_id) then
    insert into public.porty_watch_items (user_id, check_kind, params, source, reason_key)
    values (p_user_id, 'plan_drift', '{}', 'default', 'default_plan_drift')
    on conflict (user_id, check_kind, params_key) do nothing;
    get diagnostics v_k = row_count; v_n := v_n + v_k;
  end if;

  if exists (select 1 from public.price_alerts where user_id = p_user_id and status = 'active') then
    insert into public.porty_watch_items (user_id, check_kind, params, source, reason_key)
    values (p_user_id, 'alert_near', '{}', 'default', 'default_alert_near')
    on conflict (user_id, check_kind, params_key) do nothing;
    get diagnostics v_k = row_count; v_n := v_n + v_k;
  end if;
  return v_n;
end;
$$;

-- ---------------------------------------------------------------------------
-- Reclamo del heartbeat
-- ---------------------------------------------------------------------------

create or replace function public._porty_heartbeat_item(
  p_run_id uuid, p_user_id uuid, p_due timestamptz, p_attempt int, p_tz text, p_cadence text
)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'run_id', p_run_id,
    'user_id', p_user_id,
    'kind', 'heartbeat',
    'due_at', p_due,
    'attempt', p_attempt,
    'tier', coalesce(public._effective_tier(p_user_id), 'free'),
    'timezone', p_tz,
    'cadence', p_cadence,
    'locale', case when coalesce((select d.locale from public.push_devices d
                                  where d.user_id = p_user_id order by d.last_seen_at desc limit 1), 'es')
                        ilike 'en%' then 'en' else 'es' end,
    'show_amounts', coalesce((select np.show_amounts from public.notification_preferences np
                               where np.user_id = p_user_id), false),
    'proactive_push', coalesce((select s.proactive_push from public.porty_agent_settings s
                                 where s.user_id = p_user_id), false)
  );
$$;

-- Toma la ventana de heartbeat vencida de cada usuario habilitado. Una ventana
-- que no se alcanzó en 12 h se saltea. Siembra los ítems `default` la primera
-- vez (si el usuario nunca tuvo una corrida de heartbeat).
create or replace function public.agent_claim_heartbeat(
  p_limit int default 50, p_lease_seconds int default 300, p_now timestamptz default now()
)
returns setof jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_now timestamptz := coalesce(p_now, now());   -- `p_now` solo lo usan los tests
  v_limit int := least(greatest(coalesce(p_limit, 50), 1), 200);
  v_lease int := least(greatest(coalesce(p_lease_seconds, 300), 30), 3600);
  v_u record;
  v_run record;
  v_run_id uuid;
  v_local timestamp;
  v_d date;
  v_time time;
  v_due timestamptz;
  v_i int;
  v_count int := 0;
  v_first boolean;
begin
  -- 0. Agotaron los 3 intentos con el lease vencido: fallaron.
  update public.porty_runs set status = 'failed', reason = 'error', finished_at = v_now
   where kind = 'heartbeat' and status = 'running' and attempts >= 3 and locked_until < v_now;

  -- 1. Ventanas vencidas.
  for v_u in
    select s.user_id, s.timezone, pl.heartbeat_cadence as cadence
    from public.porty_agent_settings s
    join public.plan_limits pl on pl.tier = coalesce(public._effective_tier(s.user_id), 'free')
    where s.heartbeat_enabled and pl.heartbeat_cadence in ('weekly', 'daily')
      and public._rollout_on('porty_heartbeat', s.user_id)
    order by s.user_id
  loop
    exit when v_count >= v_limit;
    v_local := v_now at time zone v_u.timezone;
    v_time := case v_u.cadence when 'daily' then time '08:30' else time '09:00' end;
    v_d := v_local::date;
    v_due := null;
    for v_i in 0..7 loop
      if ((v_u.cadence = 'daily' and extract(dow from v_d) between 1 and 5)
          or (v_u.cadence = 'weekly' and extract(dow from v_d) = 1))
         and (v_d + v_time) <= v_local then
        v_due := (v_d + v_time) at time zone v_u.timezone;
        exit;
      end if;
      v_d := v_d - 1;
    end loop;
    if v_due is null or v_due < v_now - interval '12 hours' then
      continue;
    end if;

    v_first := not exists (select 1 from public.porty_runs r where r.user_id = v_u.user_id and r.kind = 'heartbeat');
    v_run_id := null;
    insert into public.porty_runs (user_id, kind, source_id, due_at, status, attempts, locked_until)
    values (v_u.user_id, 'heartbeat', v_u.user_id, v_due, 'running', 1, v_now + make_interval(secs => v_lease))
    on conflict (kind, source_id, due_at) do nothing
    returning id into v_run_id;
    if v_run_id is not null then
      if v_first then
        perform public.porty_watch_seed(v_u.user_id);
      end if;
      v_count := v_count + 1;
      return next public._porty_heartbeat_item(v_run_id, v_u.user_id, v_due, 1, v_u.timezone, v_u.cadence);
    end if;
  end loop;

  -- 2. Reintentos: lease vencido y espera exponencial (lease x 3^(intento-1)).
  for v_run in
    select r.*, s.timezone as tz, pl.heartbeat_cadence as cadence
    from public.porty_runs r
    join public.porty_agent_settings s on s.user_id = r.user_id and s.heartbeat_enabled
    join public.plan_limits pl on pl.tier = coalesce(public._effective_tier(r.user_id), 'free')
    where r.kind = 'heartbeat' and r.status = 'running' and r.attempts < 3
      and r.locked_until + make_interval(secs => v_lease * power(3, r.attempts - 1)::int) < v_now
    order by r.locked_until
    limit v_limit
    for update of r skip locked
  loop
    update public.porty_runs
       set attempts = attempts + 1, locked_until = v_now + make_interval(secs => v_lease)
     where id = v_run.id;
    return next public._porty_heartbeat_item(v_run.id, v_run.user_id, v_run.due_at, v_run.attempts + 1,
                                             v_run.tz, v_run.cadence);
  end loop;
  return;
end;
$$;

-- ---------------------------------------------------------------------------
-- Contexto de evaluación
-- ---------------------------------------------------------------------------

-- Todo lo que `porty-agent` necesita para evaluar los chequeos de UN usuario:
-- ítems habilitados, cartera, plan, metas activas y alertas de precio activas.
create or replace function public.agent_heartbeat_context(p_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if p_user_id is null then
    raise exception 'user_required';
  end if;
  return public.agent_user_facts(p_user_id, '{"holdings": true, "plan": true, "known_tickers": true}'::jsonb)
    || jsonb_build_object(
      'items', coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', i.id, 'check_kind', i.check_kind, 'params', i.params,
          'cooldown_days', i.cooldown_days, 'last_fired_at', i.last_fired_at,
          'last_signal', i.last_signal) order by i.created_at, i.id)
        from public.porty_watch_items i where i.user_id = p_user_id and i.enabled), '[]'::jsonb),
      'goals', coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', g.id, 'target_amount', g.target_amount, 'target_date', g.target_date,
          'created_on', (g.created_at at time zone 'utc')::date, 'currency', g.currency,
          'external_savings', g.external_savings, 'linked_tickers', to_jsonb(g.linked_tickers)))
        from public.user_goals g where g.user_id = p_user_id and g.status = 'active'), '[]'::jsonb),
      'alerts', coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', a.id, 'symbol', upper(a.symbol), 'condition', a.condition, 'target', a.target,
          'reference_price', a.reference_price))
        from (select * from public.price_alerts where user_id = p_user_id and status = 'active'
              order by created_at limit 50) a), '[]'::jsonb));
end;
$$;

-- ---------------------------------------------------------------------------
-- Entrega y cierre (corridas `followup` y `heartbeat`)
-- ---------------------------------------------------------------------------

create or replace function public.agent_run_spend(
  p_run_id uuid, p_model text, p_prompt int, p_cached int, p_completion int, p_cost numeric
)
returns void
language sql
security definer
set search_path = public
as $$
  update public.porty_runs set
    model = coalesce(nullif(p_model, ''), model),
    prompt_tokens = prompt_tokens + greatest(coalesce(p_prompt, 0), 0),
    cached_tokens = cached_tokens + greatest(coalesce(p_cached, 0), 0),
    completion_tokens = completion_tokens + greatest(coalesce(p_completion, 0), 0),
    cost_usd = cost_usd + greatest(coalesce(p_cost, 0), 0)
  where id = p_run_id and kind in ('followup', 'heartbeat');
$$;

create or replace function public.agent_deliver(p_run_id uuid, p_message jsonb, p_push jsonb default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_run public.porty_runs;
  v_msg_id uuid;
  v_pushed boolean := false;
  v_n int;
begin
  select * into v_run from public.porty_runs
   where id = p_run_id and kind in ('followup', 'heartbeat') for update;
  if not found then
    raise exception 'run_not_found';
  end if;
  if p_message is null or jsonb_typeof(p_message) <> 'object' then
    raise exception 'invalid_message';
  end if;

  select id into v_msg_id from public.porty_messages where run_id = p_run_id;
  if v_msg_id is null then
    insert into public.porty_messages (
      user_id, run_id, schedule_id, kind, title, body, detail, question_key, question,
      facts, chips, language
    ) values (
      v_run.user_id, p_run_id,
      case when v_run.kind = 'followup'
        then (select s.id from public.porty_schedules s where s.id = v_run.source_id) end,
      v_run.kind,
      p_message ->> 'title',
      p_message ->> 'body',
      nullif(p_message ->> 'detail', ''),
      nullif(p_message ->> 'question_key', ''),
      nullif(p_message ->> 'question', ''),
      coalesce(p_message -> 'facts', '[]'::jsonb),
      '[]'::jsonb,
      coalesce(nullif(p_message ->> 'language', ''), 'es')
    ) returning id into v_msg_id;
  end if;

  if p_push is not null and jsonb_typeof(p_push) = 'object' then
    insert into public.notification_outbox (user_id, kind, dedupe_key, data)
    values (
      v_run.user_id,
      case v_run.kind when 'heartbeat' then 'porty_heartbeat' else 'porty_followup' end,
      'porty:' || p_run_id::text,
      jsonb_build_object(
        'message_id', v_msg_id,
        'run_id', p_run_id,
        'template', p_push -> 'template',
        'title', p_push -> 'title',
        'body', p_push -> 'body',
        'lang', p_push -> 'lang',
        'facts', coalesce(p_push -> 'facts', '[]'::jsonb),
        'tickers', coalesce(p_push -> 'tickers', '[]'::jsonb))
    )
    on conflict (user_id, dedupe_key) do nothing;
    get diagnostics v_n = row_count;
    v_pushed := v_n > 0;
  end if;

  update public.porty_runs set message_id = v_msg_id where id = p_run_id;
  return jsonb_build_object('message_id', v_msg_id, 'push_enqueued', v_pushed);
end;
$$;

-- [p_result]: {status, reason?, looked_at?, outcome?, watch?}. Heartbeat:
-- `watch = {"checked": [<item id>...], "fired": {"id": <item id>, "signal": "<firma>"}}`
-- anota `last_checked_at` y, del que avisó, `last_fired_at` / `last_signal`
-- (solo ítems del dueño de la corrida).
create or replace function public.agent_finish_run(p_run_id uuid, p_result jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_run public.porty_runs;
  v_status text := coalesce(p_result ->> 'status', 'done');
  v_reason text := nullif(p_result ->> 'reason', '');
  v_watch jsonb;
  v_checked uuid[];
  v_fired uuid;
begin
  if p_result is null or jsonb_typeof(p_result) <> 'object' then
    raise exception 'invalid_result';
  end if;
  if v_status not in ('delivered', 'degraded', 'silent', 'skipped', 'failed', 'done') then
    raise exception 'invalid_status';
  end if;
  select * into v_run from public.porty_runs
   where id = p_run_id and kind in ('followup', 'heartbeat') for update;
  if not found then
    raise exception 'run_not_found';
  end if;
  if v_run.status <> 'running' then
    return;   -- ya cerrada (reintento): no se cuenta dos veces
  end if;

  update public.porty_runs set
    status = v_status,
    reason = v_reason,
    looked_at = coalesce(p_result -> 'looked_at', looked_at),
    outcome = coalesce(p_result -> 'outcome', outcome),
    locked_until = null,
    finished_at = now()
  where id = p_run_id;

  if v_run.kind = 'heartbeat' then
    v_watch := p_result -> 'watch';
    if v_watch is not null and jsonb_typeof(v_watch) = 'object' then
      begin
        select coalesce(array_agg(x::uuid), '{}') into v_checked
          from jsonb_array_elements_text(coalesce(v_watch -> 'checked', '[]'::jsonb)) x;
        update public.porty_watch_items set last_checked_at = now()
         where user_id = v_run.user_id and id = any (v_checked);
        v_fired := nullif(v_watch -> 'fired' ->> 'id', '')::uuid;
        if v_fired is not null then
          update public.porty_watch_items
             set last_fired_at = now(), last_signal = left(v_watch -> 'fired' ->> 'signal', 120)
           where user_id = v_run.user_id and id = v_fired;
        end if;
      exception when invalid_text_representation then
        null;   -- ids mal formados: no se anota nada, la corrida igual se cierra
      end;
    end if;
  elsif v_status in ('delivered', 'degraded', 'silent', 'done') then
    perform public._porty_schedule_result(v_run.source_id, true);
  elsif v_status = 'failed' then
    perform public._porty_schedule_result(v_run.source_id, false);
  elsif v_status = 'skipped' and v_reason = 'plan' then
    update public.porty_schedules set status = 'paused', status_reason = 'plan', next_run_at = null
      where id = v_run.source_id and status = 'active';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Permisos y cron
-- ---------------------------------------------------------------------------

create or replace function public._porty_heartbeat_cron_on()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((
    select jsonb_typeof(value) = 'object' and (
      (case when jsonb_typeof(value -> 'percent') = 'number' then (value ->> 'percent')::numeric else 0 end) > 0
      or (case when jsonb_typeof(value -> 'users') = 'array' then jsonb_array_length(value -> 'users') else 0 end) > 0)
    from public.app_config where key = 'porty_heartbeat'), false);
$$;

revoke all on function public._porty_watch_invalid(text) from public, anon, authenticated;
revoke all on function public._porty_watch_guard() from public, anon, authenticated;
revoke all on function public.porty_watch_seed(uuid) from public, anon, authenticated;
revoke all on function public._porty_heartbeat_item(uuid, uuid, timestamptz, int, text, text) from public, anon, authenticated;
revoke all on function public.agent_claim_heartbeat(int, int, timestamptz) from public, anon, authenticated;
revoke all on function public.agent_heartbeat_context(uuid) from public, anon, authenticated;
revoke all on function public.agent_run_spend(uuid, text, int, int, int, numeric) from public, anon, authenticated;
revoke all on function public.agent_deliver(uuid, jsonb, jsonb) from public, anon, authenticated;
revoke all on function public.agent_finish_run(uuid, jsonb) from public, anon, authenticated;
revoke all on function public._porty_heartbeat_cron_on() from public, anon, authenticated;
grant execute on function public.porty_watch_seed(uuid) to service_role;
grant execute on function public.agent_claim_heartbeat(int, int, timestamptz) to service_role;
grant execute on function public.agent_heartbeat_context(uuid) to service_role;
grant execute on function public.agent_run_spend(uuid, text, int, int, int, numeric) to service_role;
grant execute on function public.agent_deliver(uuid, jsonb, jsonb) to service_role;
grant execute on function public.agent_finish_run(uuid, jsonb) to service_role;
grant execute on function public._porty_heartbeat_cron_on() to service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'porty-agent-heartbeat', '*/30 * * * *',
      $c$select public._call_function('porty-agent', '{"job": "heartbeat"}'::jsonb) where public._porty_heartbeat_cron_on()$c$
    );
  end if;
end $$;
