-- Porty agente, F4a: pedidos agendados (agenda a pedido) y bandeja de mensajes.
-- Spec: docs/superpowers/specs/2026-12-09-porty-agente-base.md (F4a + F7b) y
-- contrato para la app: docs/superpowers/specs/2026-12-09-porty-agenda-contrato.md.
-- Revisión legal: docs/legal/reviews/2026-12-09-porty-agente.md (H14, H15, S6, S11).
--
-- - `porty_schedules`: lo que el usuario le pidió a Porty ("avisame los lunes cómo
--   cerró mi semana"). La app lee y borra; se escribe SOLO por las RPCs
--   `porty_schedule_create/update/set_status` (nadie escribe fechas ni estado).
--   Un trigger valida todo y deja errores tipados: `porty_followups_disabled`,
--   `porty_schedule_limit_reached`, `porty_schedule_plan_locked`,
--   `porty_schedule_invalid`.
-- - `porty_messages`: lo que Porty le deja al usuario (bandeja). Lo escribe el
--   runner (`porty-agent`); el usuario lee (vista `porty_inbox`), marca y borra.
-- - RPCs del runner (solo service role): agent_claim_due, agent_claim_event,
--   agent_event_schedules, agent_user_facts, agent_run_spend, agent_deliver,
--   agent_finish_run.
-- - Crons: `porty-agent-tick` (cada 15 min) y `porty-agent-daily` (04:30 UTC),
--   que no llaman a nada mientras el flag `porty_followups` esté en 0 %.
-- - Retención (S6): mensajes 30 días después de vencer; pedidos terminados,
--   cancelados o fallidos 180 días.
--
-- Todo va detrás del flag `porty_followups` (0 %). Idempotente.

-- ---------------------------------------------------------------------------
-- Plan mínimo de cada plantilla (espejo de PlanFeature y de templates.ts)
-- ---------------------------------------------------------------------------

create or replace function public._porty_template_min_tier(p_template text)
returns text
language sql
immutable
set search_path = public
as $$
  select case p_template
    when 'reminder' then 'free'
    when 'weekly_recap' then 'free'
    when 'goal_check' then 'premium'
    when 'plan_check' then 'premium'
    when 'ticker_check' then 'premium'
    when 'earnings_recap' then 'gold'
  end;
$$;

-- ---------------------------------------------------------------------------
-- porty_schedules
-- ---------------------------------------------------------------------------

create table if not exists public.porty_schedules (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  template text not null check (template in
    ('reminder', 'weekly_recap', 'earnings_recap', 'goal_check', 'plan_check', 'ticker_check')),
  title text not null check (char_length(btrim(title)) between 1 and 80),
  note text not null default '' check (char_length(note) <= 280),
  -- {"tickers": [≤5], "goal_id": uuid|null}: lo normaliza el trigger.
  params jsonb not null default '{}'::jsonb check (pg_column_size(params) <= 1024),
  cadence text not null check (cadence in ('once', 'daily', 'weekly', 'monthly', 'on_event')),
  weekday int check (weekday between 0 and 6),        -- 0 = domingo (extract dow)
  monthday int check (monthday between 1 and 28),     -- ≤ 28: no hay meses cortos
  local_time time not null default '09:00' check (date_part('second', local_time) = 0),
  run_on date,
  event text check (event in ('earnings_release')),
  -- _valid_timezone devuelve la zona si es válida o 'UTC' si no.
  timezone text not null check (public._valid_timezone(timezone) = timezone),
  language text not null default 'es' check (language in ('es', 'en')),
  next_run_at timestamptz,        -- lo calcula el trigger; null si on_event o terminado
  ends_on date,                   -- reservado
  status text not null default 'active' check (status in ('active', 'paused', 'done', 'cancelled', 'failed')),
  status_reason text check (status_reason ~ '^[a-z_]{2,40}$'),   -- plan | failures | user
  run_count int not null default 0,
  consecutive_failures int not null default 0,
  last_run_at timestamptz,
  source text not null default 'chat' check (source in ('chat', 'user')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((cadence = 'once') = (run_on is not null)),
  check ((cadence = 'weekly') = (weekday is not null)),
  check ((cadence = 'monthly') = (monthday is not null)),
  check ((cadence = 'on_event') = (event is not null))
);

create index if not exists porty_schedules_due_idx
  on public.porty_schedules (next_run_at) where status = 'active';
create index if not exists porty_schedules_user_idx
  on public.porty_schedules (user_id, created_at desc);

drop trigger if exists porty_schedules_set_updated_at on public.porty_schedules;
create trigger porty_schedules_set_updated_at
  before update on public.porty_schedules
  for each row execute function public.set_updated_at();

alter table public.porty_schedules enable row level security;

drop policy if exists "porty_schedules select own" on public.porty_schedules;
create policy "porty_schedules select own" on public.porty_schedules
  for select to authenticated using (user_id = auth.uid());

drop policy if exists "porty_schedules delete own" on public.porty_schedules;
create policy "porty_schedules delete own" on public.porty_schedules
  for delete to authenticated using (user_id = auth.uid());

-- La app lee y borra. Crear, editar, pausar y cancelar van por RPC: un cliente
-- que escribiera `status`, `next_run_at` o `run_count` rompería el tope y la
-- idempotencia.
revoke all on public.porty_schedules from public, anon, authenticated;
grant select, delete on public.porty_schedules to authenticated;
grant select, insert, update, delete on public.porty_schedules to service_role;

-- ---------------------------------------------------------------------------
-- Próxima ejecución
-- ---------------------------------------------------------------------------

-- Primera ocurrencia estrictamente posterior a [p_after], en la zona del
-- pedido. Se razona en hora local (así el cambio de horario no corre la hora
-- de pared) y se descarta un resultado que no sea posterior a [p_after] (la
-- hora repetida del otoño). `once`: la fecha elegida si todavía no pasó.
-- `on_event` no tiene fecha.
create or replace function public._porty_next_run(p_s public.porty_schedules, p_after timestamptz)
returns timestamptz
language plpgsql
stable
set search_path = public
as $$
declare
  v_local timestamp := p_after at time zone p_s.timezone;
  v_date date := v_local::date;
  v_cand timestamp;
  v_res timestamptz;
  v_i int;
begin
  if p_s.cadence = 'on_event' then
    return null;
  end if;
  if p_s.cadence = 'once' then
    v_cand := p_s.run_on + p_s.local_time;
    v_res := v_cand at time zone p_s.timezone;
    return case when v_cand > v_local and v_res > p_after then v_res else null end;
  end if;
  for v_i in 0..400 loop
    v_cand := (v_date + v_i) + p_s.local_time;
    if v_cand <= v_local then
      continue;
    end if;
    if (p_s.cadence = 'daily')
       or (p_s.cadence = 'weekly' and extract(dow from v_cand)::int = p_s.weekday)
       or (p_s.cadence = 'monthly' and extract(day from v_cand)::int = p_s.monthday) then
      v_res := v_cand at time zone p_s.timezone;
      if v_res > p_after then
        return v_res;
      end if;
    end if;
  end loop;
  return null;
end;
$$;

-- ---------------------------------------------------------------------------
-- Validaciones: un solo lugar (trigger), errores tipados
-- ---------------------------------------------------------------------------

create or replace function public._porty_invalid(p_reason text)
returns void
language plpgsql
immutable
as $$
begin
  raise exception 'porty_schedule_invalid' using errcode = 'P0001', hint = p_reason;
end;
$$;

create or replace function public._porty_schedules_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tier text;
  v_min text;
  v_rank constant jsonb := '{"free": 0, "premium": 1, "gold": 2}';
  v_limit int;
  v_active int;
  v_tickers jsonb;
  v_t text;
  v_goal uuid;
  v_changed boolean;
  v_activating boolean;
begin
  new.title := btrim(new.title);

  if tg_op = 'INSERT' and not public._rollout_on('porty_followups', new.user_id) then
    raise exception 'porty_followups_disabled' using errcode = 'P0001';
  end if;

  v_activating := new.status = 'active' and (tg_op = 'INSERT' or old.status <> 'active');
  v_changed := tg_op = 'INSERT'
    or (new.template, new.params, new.cadence, new.weekday, new.monthday, new.local_time, new.run_on,
        new.event, new.timezone)
       is distinct from
       (old.template, old.params, old.cadence, old.weekday, old.monthday, old.local_time, old.run_on,
        old.event, old.timezone)
    or new.title is distinct from old.title or new.note is distinct from old.note;

  if v_changed then
    if char_length(new.title) = 0 then perform public._porty_invalid('title_required'); end if;
    if char_length(new.title) > 80 then perform public._porty_invalid('title_too_long'); end if;
    if char_length(new.note) > 280 then perform public._porty_invalid('note_too_long'); end if;
    if new.template not in ('reminder', 'weekly_recap', 'earnings_recap', 'goal_check', 'plan_check', 'ticker_check') then
      perform public._porty_invalid('invalid_template');
    end if;
    if new.cadence not in ('once', 'daily', 'weekly', 'monthly', 'on_event') then
      perform public._porty_invalid('invalid_cadence');
    end if;
    if public._valid_timezone(new.timezone) <> new.timezone then
      perform public._porty_invalid('invalid_timezone');
    end if;
    if date_part('second', new.local_time) <> 0 then perform public._porty_invalid('invalid_time'); end if;
    if new.weekday is not null and (new.weekday < 0 or new.weekday > 6) then
      perform public._porty_invalid('invalid_weekday');
    end if;
    if new.monthday is not null and (new.monthday < 1 or new.monthday > 28) then
      perform public._porty_invalid('invalid_monthday');
    end if;
    -- Cada campo de agenda va con su cadencia y con ninguna otra.
    if (new.cadence = 'once') <> (new.run_on is not null)
       or (new.cadence = 'weekly') <> (new.weekday is not null)
       or (new.cadence = 'monthly') <> (new.monthday is not null)
       or (new.cadence = 'on_event') <> (new.event is not null) then
      perform public._porty_invalid('invalid_cadence_fields');
    end if;
    if new.event is not null and new.event <> 'earnings_release' then
      perform public._porty_invalid('invalid_event');
    end if;
    -- Los resultados se avisan por evento; el evento solo sirve para eso.
    if (new.template = 'earnings_recap') <> (new.cadence = 'on_event') then
      perform public._porty_invalid('invalid_cadence_fields');
    end if;

    -- params: solo {tickers, goal_id}; tickers normalizados (mayúsculas, sin repetir).
    if jsonb_typeof(new.params) <> 'object'
       or exists (select 1 from jsonb_object_keys(new.params) k where k not in ('tickers', 'goal_id')) then
      perform public._porty_invalid('invalid_params');
    end if;
    v_tickers := coalesce(new.params -> 'tickers', '[]'::jsonb);
    if jsonb_typeof(v_tickers) <> 'array' then perform public._porty_invalid('invalid_params'); end if;
    if jsonb_array_length(v_tickers) > 5 then perform public._porty_invalid('too_many_tickers'); end if;
    select coalesce(jsonb_agg(t order by ord), '[]'::jsonb) into v_tickers
    from (
      select distinct on (t) t, ord from (
        select upper(btrim(e.value #>> '{}')) as t, e.ordinality as ord
        from jsonb_array_elements(v_tickers) with ordinality e
        where jsonb_typeof(e.value) = 'string'
      ) s
      order by t, ord
    ) d;
    if jsonb_array_length(coalesce(new.params -> 'tickers', '[]'::jsonb)) <> jsonb_array_length(v_tickers)
       and exists (select 1 from jsonb_array_elements(coalesce(new.params -> 'tickers', '[]'::jsonb)) e
                   where jsonb_typeof(e) <> 'string') then
      perform public._porty_invalid('invalid_ticker');
    end if;
    for v_t in select jsonb_array_elements_text(v_tickers) loop
      if v_t !~ '^[A-Z0-9.\-^=]{1,15}$' then perform public._porty_invalid('invalid_ticker'); end if;
    end loop;
    if new.template = 'ticker_check' and jsonb_array_length(v_tickers) = 0 then
      perform public._porty_invalid('ticker_required');
    end if;
    if new.template = 'earnings_recap' and jsonb_array_length(v_tickers) <> 1 then
      perform public._porty_invalid(case when jsonb_array_length(v_tickers) = 0 then 'ticker_required' else 'too_many_tickers' end);
    end if;

    begin
      v_goal := nullif(new.params ->> 'goal_id', '')::uuid;
    exception when invalid_text_representation then
      perform public._porty_invalid('invalid_params');
    end;
    if new.template = 'goal_check' then
      if v_goal is null then perform public._porty_invalid('goal_required'); end if;
      if not exists (select 1 from public.user_goals g where g.id = v_goal and g.user_id = new.user_id) then
        perform public._porty_invalid('goal_not_found');
      end if;
    elsif v_goal is not null then
      perform public._porty_invalid('invalid_params');
    end if;
    new.params := jsonb_build_object('tickers', v_tickers, 'goal_id', v_goal);
  end if;

  -- Plan: la plantilla pide uno que el usuario no tiene (alta y reanudación).
  if v_changed or v_activating then
    v_tier := coalesce(public._effective_tier(new.user_id), 'free');
    v_min := public._porty_template_min_tier(new.template);
    if (v_rank ->> v_tier)::int < (v_rank ->> v_min)::int
       and (tg_op = 'INSERT' or v_activating) then
      raise exception 'porty_schedule_plan_locked' using errcode = 'P0001',
        detail = json_build_object('required_plan', v_min)::text;
    end if;
  end if;

  -- Tope de pedidos activos por plan (con candado por usuario: dos altas a la
  -- vez no pasan el tope).
  if v_activating then
    perform pg_advisory_xact_lock(hashtext('porty_schedules:' || new.user_id::text));
    v_tier := coalesce(public._effective_tier(new.user_id), 'free');
    select agent_schedules into v_limit from public.plan_limits where tier = v_tier;
    v_limit := coalesce(v_limit, (select agent_schedules from public.plan_limits where tier = 'free'), 1);
    select count(*) into v_active from public.porty_schedules
      where user_id = new.user_id and status = 'active' and id <> new.id;
    if v_active >= v_limit then
      raise exception 'porty_schedule_limit_reached' using errcode = 'P0001',
        detail = json_build_object('limit', v_limit)::text,
        hint = 'Mejorá tu plan para tener más pedidos activos.';
    end if;
  end if;

  -- Una vez que el pedido deja de estar activo no tiene próxima ejecución.
  if new.status <> 'active' then
    new.next_run_at := null;
  elsif tg_op = 'INSERT' or v_activating or (v_changed and new.cadence <> 'on_event') then
    new.next_run_at := public._porty_next_run(new, now());
    -- Un pedido único en el pasado (o sin próxima fecha) no tiene sentido.
    if new.cadence = 'once' and new.next_run_at is null then
      perform public._porty_invalid('past_date');
    end if;
  elsif new.cadence = 'on_event' then
    new.next_run_at := null;
  end if;

  return new;
end;
$$;

drop trigger if exists porty_schedules_guard on public.porty_schedules;
create trigger porty_schedules_guard
  before insert or update on public.porty_schedules
  for each row execute function public._porty_schedules_guard();

-- ---------------------------------------------------------------------------
-- porty_messages (bandeja)
-- ---------------------------------------------------------------------------

create table if not exists public.porty_messages (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  run_id uuid references public.porty_runs (id) on delete set null,
  schedule_id uuid references public.porty_schedules (id) on delete set null,
  kind text not null check (kind in ('followup', 'heartbeat', 'dream_note')),
  title text not null check (char_length(title) between 1 and 80),
  body text not null check (char_length(body) between 1 and 600),
  -- Detalle que se ve dentro de la app (lo redacta el modelo, validado, o es la
  -- nota del propio usuario en un recordatorio). El push nunca lo lleva.
  detail text check (detail is null or char_length(detail) between 1 and 600),
  -- Pregunta cerrada (compliance §5.4): la elige el servidor, no el modelo (S11).
  question_key text check (question_key is null or question_key ~ '^q_[a-z_]{3,40}$'),
  question text check (question is null or char_length(question) <= 160),
  facts jsonb not null default '[]'::jsonb check (pg_column_size(facts) <= 4096),
  chips jsonb not null default '[]'::jsonb check (pg_column_size(chips) <= 1024),
  language text not null default 'es' check (language in ('es', 'en')),
  created_at timestamptz not null default now(),
  read_at timestamptz,
  dismissed_at timestamptz,
  feedback text check (feedback in ('useful', 'not_useful')),
  expires_at timestamptz not null default now() + interval '14 days'
);

create index if not exists porty_messages_user_inbox_idx
  on public.porty_messages (user_id, created_at desc) where dismissed_at is null;
-- Un mensaje por corrida: entregar dos veces (reintento) no duplica.
create unique index if not exists porty_messages_run_uidx
  on public.porty_messages (run_id) where run_id is not null;
create index if not exists porty_messages_expiry_idx on public.porty_messages (expires_at);

alter table public.porty_messages enable row level security;

drop policy if exists "porty_messages select own" on public.porty_messages;
create policy "porty_messages select own" on public.porty_messages
  for select to authenticated using (user_id = auth.uid());

drop policy if exists "porty_messages delete own" on public.porty_messages;
create policy "porty_messages delete own" on public.porty_messages
  for delete to authenticated using (user_id = auth.uid());

-- La app lee (sin `run_id`, que es interno) y borra; marcar lee/descartó/feedback
-- va por RPC. No escribe nunca.
revoke all on public.porty_messages from public, anon, authenticated;
grant select (id, user_id, schedule_id, kind, title, body, detail, question_key, question, facts, chips,
              language, created_at, read_at, dismissed_at, feedback, expires_at)
  on public.porty_messages to authenticated;
grant delete on public.porty_messages to authenticated;
grant select, insert, update, delete on public.porty_messages to service_role;

-- Lo que se muestra en la bandeja: sin descartados ni vencidos. La app no
-- puede filtrar por `expires_at > now()` sin su propio reloj.
create or replace view public.porty_inbox
with (security_invoker = on) as
select id, user_id, schedule_id, kind, title, body, detail, question_key, question, facts, chips,
       language, created_at, read_at, dismissed_at, feedback, expires_at
from public.porty_messages
where dismissed_at is null and expires_at > now();

revoke all on public.porty_inbox from public, anon, authenticated;
grant select on public.porty_inbox to authenticated;
grant select on public.porty_inbox to service_role;

-- ---------------------------------------------------------------------------
-- RPCs de la app (authenticated)
-- ---------------------------------------------------------------------------

create or replace function public._porty_sched_int(p jsonb, p_key text, p_reason text)
returns int
language plpgsql
immutable
as $$
begin
  if p -> p_key is null or jsonb_typeof(p -> p_key) = 'null' then return null; end if;
  return (p ->> p_key)::int;
exception when invalid_text_representation or numeric_value_out_of_range then
  perform public._porty_invalid(p_reason);
  return null;
end;
$$;

create or replace function public._porty_sched_time(p jsonb, p_key text)
returns time
language plpgsql
immutable
as $$
begin
  if p -> p_key is null or jsonb_typeof(p -> p_key) = 'null' then return null; end if;
  return (p ->> p_key)::time;
exception when others then
  perform public._porty_invalid('invalid_time');
  return null;
end;
$$;

create or replace function public._porty_sched_date(p jsonb, p_key text)
returns date
language plpgsql
immutable
as $$
begin
  if p -> p_key is null or jsonb_typeof(p -> p_key) = 'null' then return null; end if;
  return (p ->> p_key)::date;
exception when others then
  perform public._porty_invalid('past_date');
  return null;
end;
$$;

create or replace function public.porty_schedule_create(p jsonb)
returns public.porty_schedules
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_tz text;
  v_row public.porty_schedules;
  v_lang text := coalesce(nullif(p ->> 'language', ''), 'es');
  v_source text := coalesce(nullif(p ->> 'source', ''), 'chat');
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    perform public._porty_invalid('invalid_params');
  end if;
  -- La zona del usuario manda (la app la actualiza al abrir); la del pedido es respaldo.
  select s.timezone into v_tz from public.porty_agent_settings s where s.user_id = v_uid;
  v_tz := coalesce(v_tz, nullif(p ->> 'timezone', ''));
  if v_tz is null or public._valid_timezone(v_tz) <> v_tz then
    perform public._porty_invalid('invalid_timezone');
  end if;
  if v_lang not in ('es', 'en') then v_lang := 'es'; end if;
  if v_source not in ('chat', 'user') then v_source := 'chat'; end if;

  insert into public.porty_schedules (
    user_id, template, title, note, params, cadence, weekday, monthday,
    local_time, run_on, event, timezone, language, source
  ) values (
    v_uid,
    coalesce(p ->> 'template', ''),
    coalesce(p ->> 'title', ''),
    coalesce(p ->> 'note', ''),
    jsonb_strip_nulls(jsonb_build_object(
      'tickers', coalesce(p -> 'tickers', '[]'::jsonb),
      'goal_id', p -> 'goal_id')),
    coalesce(p ->> 'cadence', ''),
    public._porty_sched_int(p, 'weekday', 'invalid_weekday'),
    public._porty_sched_int(p, 'monthday', 'invalid_monthday'),
    coalesce(public._porty_sched_time(p, 'local_time'), '09:00'::time),
    public._porty_sched_date(p, 'run_on'),
    nullif(p ->> 'event', ''),
    v_tz, v_lang, v_source
  )
  returning * into v_row;
  return v_row;
end;
$$;

create or replace function public.porty_schedule_update(p_id uuid, p jsonb)
returns public.porty_schedules
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_row public.porty_schedules;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    perform public._porty_invalid('invalid_params');
  end if;
  select * into v_row from public.porty_schedules where id = p_id and user_id = v_uid for update;
  if not found then
    raise exception 'porty_schedule_not_found' using errcode = 'P0001';
  end if;
  if v_row.status in ('done', 'cancelled') then
    perform public._porty_invalid('invalid_status');
  end if;

  update public.porty_schedules set
    title = case when p ? 'title' then coalesce(p ->> 'title', '') else title end,
    note = case when p ? 'note' then coalesce(p ->> 'note', '') else note end,
    local_time = case when p ? 'local_time'
      then coalesce(public._porty_sched_time(p, 'local_time'), local_time) else local_time end,
    weekday = case when p ? 'weekday' then public._porty_sched_int(p, 'weekday', 'invalid_weekday') else weekday end,
    monthday = case when p ? 'monthday' then public._porty_sched_int(p, 'monthday', 'invalid_monthday') else monthday end,
    run_on = case when p ? 'run_on' then public._porty_sched_date(p, 'run_on') else run_on end
  where id = p_id
  returning * into v_row;
  return v_row;
end;
$$;

create or replace function public.porty_schedule_set_status(p_id uuid, p_action text)
returns public.porty_schedules
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_row public.porty_schedules;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  if p_action is null or p_action not in ('pause', 'resume', 'cancel') then
    perform public._porty_invalid('invalid_action');
  end if;
  select * into v_row from public.porty_schedules where id = p_id and user_id = v_uid for update;
  if not found then
    raise exception 'porty_schedule_not_found' using errcode = 'P0001';
  end if;

  if p_action = 'pause' then
    if v_row.status <> 'active' then perform public._porty_invalid('invalid_status'); end if;
    update public.porty_schedules set status = 'paused', status_reason = 'user'
      where id = p_id returning * into v_row;
  elsif p_action = 'resume' then
    if v_row.status not in ('paused', 'failed') then perform public._porty_invalid('invalid_status'); end if;
    -- El trigger vuelve a chequear plan y tope y recalcula la próxima ejecución.
    update public.porty_schedules set status = 'active', status_reason = null, consecutive_failures = 0
      where id = p_id returning * into v_row;
  else
    if v_row.status = 'cancelled' then perform public._porty_invalid('invalid_status'); end if;
    update public.porty_schedules set status = 'cancelled', status_reason = 'user'
      where id = p_id returning * into v_row;
  end if;
  return v_row;
end;
$$;

create or replace function public.porty_message_mark(p_id uuid, p_action text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_n int;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  if p_action is null or p_action not in ('read', 'dismiss', 'useful', 'not_useful') then
    raise exception 'porty_message_invalid_action' using errcode = 'P0001';
  end if;
  update public.porty_messages set
    read_at = case when p_action in ('read', 'useful', 'not_useful') then coalesce(read_at, now()) else read_at end,
    dismissed_at = case when p_action = 'dismiss' then coalesce(dismissed_at, now()) else dismissed_at end,
    feedback = case when p_action in ('useful', 'not_useful') then p_action else feedback end
  where id = p_id and user_id = v_uid;
  get diagnostics v_n = row_count;
  if v_n = 0 then
    raise exception 'porty_message_not_found' using errcode = 'P0001';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Runner (solo service role)
-- ---------------------------------------------------------------------------

-- Resultado de una ocurrencia sobre el pedido: contadores y, con 3 fallas
-- seguidas, el pedido pasa a `failed` y el usuario recibe un mensaje
-- determinista (sin push): los pedidos no se pierden en silencio.
create or replace function public._porty_schedule_result(p_schedule_id uuid, p_ok boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_s public.porty_schedules;
begin
  select * into v_s from public.porty_schedules where id = p_schedule_id for update;
  if not found then
    return;
  end if;
  if p_ok then
    update public.porty_schedules set
      run_count = run_count + 1,
      consecutive_failures = 0,
      last_run_at = now(),
      status = case when v_s.cadence = 'once' and v_s.status = 'active' then 'done' else v_s.status end,
      next_run_at = case when v_s.cadence = 'once' then null else v_s.next_run_at end
    where id = p_schedule_id;
    return;
  end if;
  if v_s.status <> 'active' then
    return;
  end if;
  if v_s.consecutive_failures + 1 >= 3 then
    update public.porty_schedules set
      consecutive_failures = consecutive_failures + 1,
      status = 'failed', status_reason = 'failures', next_run_at = null
    where id = p_schedule_id;
    insert into public.porty_messages (user_id, schedule_id, kind, title, body, language)
    values (
      v_s.user_id, v_s.id, 'followup',
      case v_s.language when 'en' then 'I couldn''t complete your request' else 'No pude completar tu pedido' end,
      case v_s.language
        when 'en' then 'I couldn''t complete "' || left(v_s.title, 80) || '" after several tries. I paused it: you can turn it back on from your schedule.'
        else 'No pude completar "' || left(v_s.title, 80) || '" después de varios intentos. Lo dejé en pausa: podés reactivarlo desde tu agenda.'
      end,
      v_s.language);
  else
    update public.porty_schedules set consecutive_failures = consecutive_failures + 1
    where id = p_schedule_id;
  end if;
end;
$$;

-- Lo que el runner necesita de una ocurrencia reclamada.
create or replace function public._porty_claim_item(
  p_run_id uuid,
  p_s public.porty_schedules,
  p_due timestamptz,
  p_attempt int,
  p_event_day date default null
)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'run_id', p_run_id,
    'user_id', p_s.user_id,
    'kind', 'followup',
    'schedule_id', p_s.id,
    'due_at', p_due,
    'attempt', p_attempt,
    'tier', coalesce(public._effective_tier(p_s.user_id), 'free'),
    'timezone', p_s.timezone,
    'locale', p_s.language,
    'show_amounts', coalesce((select np.show_amounts from public.notification_preferences np
                               where np.user_id = p_s.user_id), false),
    'template', p_s.template,
    'title', p_s.title,
    'note', p_s.note,
    'params', p_s.params,
    'cadence', p_s.cadence,
    'event_day', p_event_day
  );
$$;

-- Toma las ocurrencias vencidas (y las trabadas con el lease vencido) y las
-- marca con un lease. Idempotente: `unique (kind, source_id, due_at)` +
-- `on conflict do nothing`. Avanza `next_run_at` en el mismo paso: un pedido
-- trabado no frena la ocurrencia siguiente. Una recurrente que llega con más de
-- 24 h de atraso se saltea (no se acumulan); una `once` siempre corre.
create or replace function public.agent_claim_due(p_limit int default 50, p_lease_seconds int default 300)
returns setof jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_now timestamptz := now();
  v_limit int := least(greatest(coalesce(p_limit, 50), 1), 200);
  v_lease int := least(greatest(coalesce(p_lease_seconds, 300), 30), 3600);
  v_s public.porty_schedules;
  v_run record;
  v_run_id uuid;
  v_due timestamptz;
begin
  -- 0. Corridas que agotaron los 3 intentos con el lease vencido: fallaron.
  for v_run in
    select id, source_id from public.porty_runs
    where kind = 'followup' and status = 'running' and attempts >= 3 and locked_until < v_now
    for update skip locked
  loop
    update public.porty_runs set status = 'failed', reason = 'error', finished_at = v_now where id = v_run.id;
    perform public._porty_schedule_result(v_run.source_id, false);
  end loop;

  -- 1. Ocurrencias vencidas.
  for v_s in
    select * from public.porty_schedules s
    where s.status = 'active' and s.cadence <> 'on_event'
      and s.next_run_at is not null and s.next_run_at <= v_now
      and public._rollout_on('porty_followups', s.user_id)
    order by s.next_run_at
    limit v_limit
    for update skip locked
  loop
    v_due := v_s.next_run_at;
    update public.porty_schedules
       set next_run_at = case when v_s.cadence = 'once' then null else public._porty_next_run(v_s, v_now) end
     where id = v_s.id;

    v_run_id := null;
    if v_s.cadence <> 'once' and v_due < v_now - interval '24 hours' then
      insert into public.porty_runs (user_id, kind, source_id, due_at, status, reason, visible, finished_at)
      values (v_s.user_id, 'followup', v_s.id, v_due, 'skipped', 'stale', false, v_now)
      on conflict (kind, source_id, due_at) do nothing;
      continue;
    end if;
    insert into public.porty_runs (user_id, kind, source_id, due_at, status, attempts, locked_until)
    values (v_s.user_id, 'followup', v_s.id, v_due, 'running', 1, v_now + make_interval(secs => v_lease))
    on conflict (kind, source_id, due_at) do nothing
    returning id into v_run_id;
    if v_run_id is not null then
      return next public._porty_claim_item(v_run_id, v_s, v_due, 1);
    end if;
  end loop;

  -- 2. Reintentos: lease vencido y espera exponencial (lease × 3^(intento-1)).
  for v_run in
    select * from public.porty_runs r
    where r.kind = 'followup' and r.status = 'running' and r.attempts < 3
      and r.locked_until + make_interval(secs => v_lease * power(3, r.attempts - 1)::int) < v_now
    order by r.locked_until
    limit v_limit
    for update skip locked
  loop
    select * into v_s from public.porty_schedules where id = v_run.source_id;
    if not found or v_s.status <> 'active' then
      update public.porty_runs set status = 'skipped', reason = 'schedule_inactive', visible = false,
        finished_at = v_now where id = v_run.id;
      continue;
    end if;
    update public.porty_runs
       set attempts = attempts + 1, locked_until = v_now + make_interval(secs => v_lease)
     where id = v_run.id;
    return next public._porty_claim_item(v_run.id, v_s, v_run.due_at, v_run.attempts + 1,
      nullif(v_run.looked_at ->> 'event_day', '')::date);
  end loop;
  return;
end;
$$;

-- Pedidos `on_event` activos con su ticker, para que el job diario mire la SEC.
-- `since`: desde cuándo mirar (la alta del pedido, a lo sumo 5 días atrás).
create or replace function public.agent_event_schedules(p_limit int default 500)
returns setof jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'schedule_id', s.id,
    'user_id', s.user_id,
    'ticker', s.params -> 'tickers' ->> 0,
    'since', greatest(s.created_at at time zone 'utc',
                      (now() at time zone 'utc') - interval '5 days')::date
  )
  from public.porty_schedules s
  where s.status = 'active' and s.cadence = 'on_event' and s.event = 'earnings_release'
    and jsonb_array_length(s.params -> 'tickers') = 1
    and public._rollout_on('porty_followups', s.user_id)
  order by s.created_at
  limit least(greatest(coalesce(p_limit, 500), 1), 2000);
$$;

-- Reclama la ocurrencia de un evento (un resultado presentado el día
-- [p_event_day]). `due_at` es ese día a las 00:00Z: la clave única hace que el
-- mismo resultado no corra dos veces. Devuelve null si ya se reclamó o si el
-- pedido dejó de estar activo.
create or replace function public.agent_claim_event(p_schedule_id uuid, p_event_day date, p_lease_seconds int default 300)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_s public.porty_schedules;
  v_due timestamptz := (p_event_day::text || 'T00:00:00Z')::timestamptz;
  v_run_id uuid;
  v_lease int := least(greatest(coalesce(p_lease_seconds, 300), 30), 3600);
begin
  select * into v_s from public.porty_schedules
   where id = p_schedule_id and status = 'active' and cadence = 'on_event' for update;
  if not found or not public._rollout_on('porty_followups', v_s.user_id) then
    return null;
  end if;
  -- No hay corridas del evento antes de que se creara el pedido.
  if p_event_day < (v_s.created_at at time zone 'utc')::date then
    return null;
  end if;
  insert into public.porty_runs (user_id, kind, source_id, due_at, status, attempts, locked_until, looked_at)
  values (v_s.user_id, 'followup', v_s.id, v_due, 'running', 1, now() + make_interval(secs => v_lease),
          jsonb_build_object('event_day', p_event_day))
  on conflict (kind, source_id, due_at) do nothing
  returning id into v_run_id;
  if v_run_id is null then
    return null;
  end if;
  return public._porty_claim_item(v_run_id, v_s, v_due, 1, p_event_day);
end;
$$;

-- Datos del usuario para armar un aviso: solo del usuario pedido y solo lo que
-- pide [p_scope]: {"holdings": true, "goal_id": "<uuid>", "plan": true,
-- "known_tickers": true}. Cantidades por ticker (sin precio de compra), la meta
-- (sin su nombre), el plan de cartera, y los tickers que el usuario tiene o
-- vigila (cartera, seguimiento, alertas, plan, metas).
create or replace function public.agent_user_facts(p_user_id uuid, p_scope jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_out jsonb := '{}'::jsonb;
  v_goal uuid;
begin
  if p_user_id is null then
    raise exception 'user_required';
  end if;
  if p_scope is null or jsonb_typeof(p_scope) <> 'object' then
    p_scope := '{}'::jsonb;
  end if;

  if (p_scope ->> 'holdings') = 'true' then
    v_out := v_out || jsonb_build_object('holdings', coalesce((
      select jsonb_agg(jsonb_build_object('ticker', h.ticker, 'quantity', h.q) order by h.ticker)
      from (
        select upper(btrim(ticker)) as ticker, sum(quantity) as q
        from public.positions where user_id = p_user_id
        group by upper(btrim(ticker)) having sum(quantity) > 0
        order by 1 limit 100
      ) h), '[]'::jsonb));
  end if;

  begin
    v_goal := nullif(p_scope ->> 'goal_id', '')::uuid;
  exception when invalid_text_representation then
    v_goal := null;
  end;
  if v_goal is not null then
    v_out := v_out || jsonb_build_object('goal', (
      select jsonb_build_object(
        'id', g.id, 'target_amount', g.target_amount, 'target_date', g.target_date,
        'currency', g.currency, 'external_savings', g.external_savings,
        'linked_tickers', to_jsonb(g.linked_tickers), 'status', g.status)
      from public.user_goals g where g.id = v_goal and g.user_id = p_user_id));
  end if;

  if (p_scope ->> 'plan') = 'true' then
    v_out := v_out || jsonb_build_object('plan', (
      select jsonb_build_object('targets', a.targets, 'drift_threshold', a.drift_threshold)
      from public.allocation_plans a where a.user_id = p_user_id));
  end if;

  if (p_scope ->> 'known_tickers') = 'true' then
    v_out := v_out || jsonb_build_object('known_tickers', coalesce((
      select jsonb_agg(t order by t) from (
        select upper(btrim(ticker)) as t from public.positions where user_id = p_user_id
        union select upper(symbol) from public.watchlist_items where user_id = p_user_id
        union select upper(symbol) from public.price_alerts where user_id = p_user_id
        union select upper(k) from public.allocation_plans a, jsonb_object_keys(a.targets) k where a.user_id = p_user_id
        union select upper(lt) from public.user_goals g, unnest(g.linked_tickers) lt where g.user_id = p_user_id
      ) u where t <> ''), '[]'::jsonb));
  end if;
  return v_out;
end;
$$;

-- Suma el gasto del modelo a la corrida apenas se llama (antes de entregar):
-- si lo que sigue falla y se reintenta, el costo ya quedó en el libro.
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
  where id = p_run_id and kind = 'followup';
$$;

-- Entrega: crea el mensaje de la bandeja y, si [p_push] viene, el push en el
-- outbox (`porty_followup`, clave `porty:<run_id>`). Atómico e idempotente: un
-- mensaje por corrida. [p_message]: {title, body, detail?, question_key?,
-- question?, facts, language}. [p_push]: {title, body, lang, template, facts,
-- tickers}; el servidor le suma message_id y run_id.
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
  select * into v_run from public.porty_runs where id = p_run_id and kind = 'followup' for update;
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
      (select s.id from public.porty_schedules s where s.id = v_run.source_id),
      'followup',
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
      v_run.user_id, 'porty_followup', 'porty:' || p_run_id::text,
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

-- Cierra la corrida y aplica su efecto en el pedido. [p_result]: {status
-- (delivered|degraded|silent|skipped|failed), reason?, looked_at?, outcome?}.
-- skipped + reason 'plan' pausa el pedido (status_reason = 'plan').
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
begin
  if p_result is null or jsonb_typeof(p_result) <> 'object' then
    raise exception 'invalid_result';
  end if;
  if v_status not in ('delivered', 'degraded', 'silent', 'skipped', 'failed', 'done') then
    raise exception 'invalid_status';
  end if;
  select * into v_run from public.porty_runs where id = p_run_id and kind = 'followup' for update;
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

  if v_status in ('delivered', 'degraded', 'silent', 'done') then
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
-- Retención (S6) y permisos
-- ---------------------------------------------------------------------------

create or replace function public.porty_messages_purge()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_msgs int;
  v_sched int;
begin
  delete from public.porty_messages where expires_at < now() - interval '30 days';
  get diagnostics v_msgs = row_count;
  delete from public.porty_schedules
   where status in ('done', 'cancelled', 'failed') and updated_at < now() - interval '180 days';
  get diagnostics v_sched = row_count;
  return v_msgs + v_sched;
end;
$$;

-- ¿El flag `porty_followups` está prendido para alguien? Mientras no, los
-- crons no llaman a la función.
create or replace function public._porty_followups_cron_on()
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
    from public.app_config where key = 'porty_followups'), false);
$$;

-- RPCs de la app: solo usuarios con sesión.
revoke all on function public.porty_schedule_create(jsonb) from public, anon, authenticated;
revoke all on function public.porty_schedule_update(uuid, jsonb) from public, anon, authenticated;
revoke all on function public.porty_schedule_set_status(uuid, text) from public, anon, authenticated;
revoke all on function public.porty_message_mark(uuid, text) from public, anon, authenticated;
grant execute on function public.porty_schedule_create(jsonb) to authenticated;
grant execute on function public.porty_schedule_update(uuid, jsonb) to authenticated;
grant execute on function public.porty_schedule_set_status(uuid, text) to authenticated;
grant execute on function public.porty_message_mark(uuid, text) to authenticated;

-- Internas y del runner: nadie desde la app.
revoke all on function public._porty_template_min_tier(text) from public, anon, authenticated;
revoke all on function public._porty_next_run(public.porty_schedules, timestamptz) from public, anon, authenticated;
revoke all on function public._porty_invalid(text) from public, anon, authenticated;
revoke all on function public._porty_schedules_guard() from public, anon, authenticated;
revoke all on function public._porty_sched_int(jsonb, text, text) from public, anon, authenticated;
revoke all on function public._porty_sched_time(jsonb, text) from public, anon, authenticated;
revoke all on function public._porty_sched_date(jsonb, text) from public, anon, authenticated;
revoke all on function public._porty_schedule_result(uuid, boolean) from public, anon, authenticated;
revoke all on function public._porty_claim_item(uuid, public.porty_schedules, timestamptz, int, date) from public, anon, authenticated;
revoke all on function public._porty_followups_cron_on() from public, anon, authenticated;
revoke all on function public.agent_claim_due(int, int) from public, anon, authenticated;
revoke all on function public.agent_event_schedules(int) from public, anon, authenticated;
revoke all on function public.agent_claim_event(uuid, date, int) from public, anon, authenticated;
revoke all on function public.agent_user_facts(uuid, jsonb) from public, anon, authenticated;
revoke all on function public.agent_run_spend(uuid, text, int, int, int, numeric) from public, anon, authenticated;
revoke all on function public.agent_deliver(uuid, jsonb, jsonb) from public, anon, authenticated;
revoke all on function public.agent_finish_run(uuid, jsonb) from public, anon, authenticated;
revoke all on function public.porty_messages_purge() from public, anon, authenticated;
grant execute on function public.agent_claim_due(int, int) to service_role;
grant execute on function public.agent_event_schedules(int) to service_role;
grant execute on function public.agent_claim_event(uuid, date, int) to service_role;
grant execute on function public.agent_user_facts(uuid, jsonb) to service_role;
grant execute on function public.agent_run_spend(uuid, text, int, int, int, numeric) to service_role;
grant execute on function public.agent_deliver(uuid, jsonb, jsonb) to service_role;
grant execute on function public.agent_finish_run(uuid, jsonb) to service_role;
grant execute on function public.porty_messages_purge() to service_role;
grant execute on function public._porty_followups_cron_on() to service_role;

-- ---------------------------------------------------------------------------
-- Crons (pg_cron). No llaman a nada con el flag apagado para todos.
-- ---------------------------------------------------------------------------

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'porty-agent-tick', '*/15 * * * *',
      $c$select public._call_function('porty-agent', '{"job": "tick"}'::jsonb) where public._porty_followups_cron_on()$c$
    );
    perform cron.schedule(
      'porty-agent-daily', '30 4 * * *',
      $c$select public._call_function('porty-agent', '{"job": "daily"}'::jsonb) where public._porty_followups_cron_on()$c$
    );
    perform cron.schedule(
      'porty-messages-retention', '31 6 * * *',
      $c$select public.porty_messages_purge()$c$
    );
  end if;
end $$;
