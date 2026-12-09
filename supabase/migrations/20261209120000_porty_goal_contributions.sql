-- Porty agente, ola 3b · B6: aportes a la meta.
-- Spec: docs/superpowers/specs/2026-12-09-porty-agente-ola3b.md (B6, §3.3, §4.6).
-- Revisión legal: docs/legal/reviews/2026-12-09-porty-agente-ola3.md (§3.6, O5).
--
-- `goal_contributions` la creó 20261011070000 y la borró 20261011080000
-- (goal_funding). Se recrea con otra forma: `kind` (outside | invested) y
-- `position_id` (aporte confirmado desde la sincronización). El progreso de la
-- meta sigue siendo uno solo: valor de linked_tickers + external_savings.
-- Un aporte `outside` suma a `external_savings` en la misma transacción; uno
-- `invested` no lo toca. Corregir "lo que tenés afuera" a mano sigue siendo
-- corregir el saldo: no crea fila ni cuenta para el ritmo.
--
-- - `goal_contributions`, `goal_contribution_asks` (sin montos): RLS de lectura
--   propia; la escritura es solo por las 5 RPC (security definer, auth.uid()).
-- - `porty_messages.variant` suma 'goal_pace'; `agent_deliver` la acepta.
-- - `agent_finish_run`: `watch.seen` anota la firma sin avisar (goal_pace v2).
-- - `agent_heartbeat_context`: por meta, contrib_28d / contrib_count_90d /
--   monthly_needed; y el flag `goal_contributions` del usuario.
-- - Flags `porty_goal_contributions` y `porty_price_performance` (apagados).
--
-- Deshacer (porty_actions): `op` ya admite cualquier `[a-z_]{2,40}`; no hace
-- falta tocar el check para `delete_goal_contribution` (S6).
-- Idempotente. Todo cambio de datos de usuarios: ninguno (tablas nuevas).

-- ---------------------------------------------------------------------------
-- Tablas
-- ---------------------------------------------------------------------------

-- `kind`: 'outside' = plata fuera de la app (suma a user_goals.external_savings
-- en la misma transacción); 'invested' = compró algo vinculado a la meta (su
-- valor ya entra por linked_tickers: external_savings no cambia).
-- `amount` en la moneda de la meta. Retiros solo de lo de afuera.
create table if not exists public.goal_contributions (
  id uuid primary key default gen_random_uuid(),
  goal_id uuid not null references public.user_goals (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  amount numeric not null check (amount <> 0 and abs(amount) < 100000000),
  contributed_on date not null default current_date,
  kind text not null default 'outside' check (kind in ('outside', 'invested')),
  source text not null default 'app' check (source in ('app', 'porty', 'sync')),
  -- Solo source = 'sync'. Sin FK: `positions` es anterior a la CLI y la sincronización la reescribe.
  position_id uuid,
  note text check (note is null or char_length(note) <= 140),
  created_at timestamptz not null default now(),
  check ((source = 'sync') = (position_id is not null)),
  check (kind = 'outside' or amount > 0)
);

create unique index if not exists goal_contributions_position_uq
  on public.goal_contributions (goal_id, position_id) where position_id is not null;
create index if not exists goal_contributions_goal_idx
  on public.goal_contributions (goal_id, contributed_on desc);
create index if not exists goal_contributions_user_idx
  on public.goal_contributions (user_id);

-- Preguntas de la apertura del chat ("¿esto fue un aporte?"): solo ids y
-- contadores, nunca montos.
create table if not exists public.goal_contribution_asks (
  goal_id uuid not null references public.user_goals (id) on delete cascade,
  position_id uuid not null,
  user_id uuid not null references auth.users (id) on delete cascade,
  shown_count smallint not null default 0 check (shown_count between 0 and 2),
  answer text check (answer in ('logged', 'not_contribution')),
  updated_at timestamptz not null default now(),
  primary key (goal_id, position_id)
);
create index if not exists goal_contribution_asks_user_idx
  on public.goal_contribution_asks (user_id);

alter table public.goal_contributions enable row level security;
alter table public.goal_contribution_asks enable row level security;

-- Lectura propia; escritura solo por las RPC (security definer): así
-- external_savings no se desincroniza y las fechas/orígenes no las inventa el cliente.
drop policy if exists "goal_contributions select own" on public.goal_contributions;
create policy "goal_contributions select own" on public.goal_contributions
  for select to authenticated using (user_id = auth.uid());
drop policy if exists "goal_contribution_asks select own" on public.goal_contribution_asks;
create policy "goal_contribution_asks select own" on public.goal_contribution_asks
  for select to authenticated using (user_id = auth.uid());

revoke all on public.goal_contributions, public.goal_contribution_asks from public, anon, authenticated;
grant select on public.goal_contributions, public.goal_contribution_asks to authenticated;
grant all on public.goal_contributions, public.goal_contribution_asks to service_role;

-- ---------------------------------------------------------------------------
-- Aporte mensual del plan guardado (para el ritmo). Null si no hay.
-- ---------------------------------------------------------------------------

create or replace function public._goal_monthly_needed(p_plan jsonb)
returns numeric
language sql
immutable
set search_path = public
as $$
  select case
    when jsonb_typeof(p_plan -> 'inputs' -> 'monthly_contribution') = 'number'
      and (p_plan -> 'inputs' ->> 'monthly_contribution')::numeric > 0
      then (p_plan -> 'inputs' ->> 'monthly_contribution')::numeric
    else null
  end;
$$;

revoke all on function public._goal_monthly_needed(jsonb) from public, anon, authenticated;
grant execute on function public._goal_monthly_needed(jsonb) to service_role;

-- ---------------------------------------------------------------------------
-- RPC
-- ---------------------------------------------------------------------------

-- Errores (message): not_authenticated, goal_not_found, future_date,
-- insufficient_savings, position_not_eligible, already_logged, invalid_argument,
-- contribution_limit_reached. Monto 0, invested negativo o kind/source fuera de
-- lista: violación de check (23514).
create or replace function public.goal_contribution_add(
  p_goal_id uuid,
  p_amount numeric,
  p_on date default null,
  p_kind text default 'outside',
  p_note text default null,
  p_source text default 'app',
  p_position_id uuid default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_goal public.user_goals;
  v_pos public.positions;
  v_on date;
  v_id uuid;
  v_savings numeric;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  if p_amount is null or p_kind is null or p_source is null then
    raise exception 'invalid_argument';
  end if;
  if (p_source = 'sync') <> (p_position_id is not null) then
    raise exception 'invalid_argument';
  end if;
  if p_source = 'sync' and p_kind <> 'invested' then
    raise exception 'invalid_argument';
  end if;

  -- Bloquea la meta: las altas y bajas de una misma meta se serializan.
  select * into v_goal from public.user_goals
   where id = p_goal_id and user_id = v_uid and status = 'active' for update;
  if not found then
    raise exception 'goal_not_found';
  end if;

  if (select count(*) from public.goal_contributions where goal_id = p_goal_id) >= 5000 then
    raise exception 'contribution_limit_reached';
  end if;

  if p_source = 'sync' then
    select * into v_pos from public.positions where id = p_position_id and user_id = v_uid;
    if not found
       or v_pos.source = 'manual'
       or v_pos.purchase_date_known is not true
       or not exists (select 1 from unnest(v_goal.linked_tickers) t where upper(t) = upper(v_pos.ticker)) then
      raise exception 'position_not_eligible';
    end if;
    if exists (select 1 from public.goal_contributions where goal_id = p_goal_id and position_id = p_position_id) then
      raise exception 'already_logged';
    end if;
    v_on := coalesce(p_on, (v_pos.purchase_date at time zone 'utc')::date);
  else
    v_on := coalesce(p_on, current_date);
  end if;

  -- Un día de margen por la zona horaria (la base está en UTC).
  if v_on > (now() at time zone 'utc')::date + 1 then
    raise exception 'future_date';
  end if;

  if p_kind = 'outside' then
    v_savings := v_goal.external_savings + p_amount;
    if v_savings < 0 then
      raise exception 'insufficient_savings';
    end if;
    if v_savings >= 100000000 then
      raise exception 'invalid_argument';
    end if;
    update public.user_goals set external_savings = v_savings where id = p_goal_id;
  else
    v_savings := v_goal.external_savings;
  end if;

  insert into public.goal_contributions (goal_id, user_id, amount, contributed_on, kind, source, position_id, note)
  values (p_goal_id, v_uid, p_amount, v_on, p_kind, p_source, p_position_id,
          nullif(left(btrim(coalesce(p_note, '')), 140), ''))
  returning id into v_id;

  if p_position_id is not null then
    insert into public.goal_contribution_asks (goal_id, position_id, user_id, shown_count, answer)
    values (p_goal_id, p_position_id, v_uid, 0, 'logged')
    on conflict (goal_id, position_id) do update set answer = 'logged', updated_at = now();
  end if;

  return jsonb_build_object('id', v_id, 'external_savings', v_savings);
end;
$$;

create or replace function public.goal_contribution_delete(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_row public.goal_contributions;
  v_goal public.user_goals;
  v_savings numeric;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  select * into v_row from public.goal_contributions where id = p_id and user_id = v_uid;
  if not found then
    raise exception 'not_found';
  end if;
  select * into v_goal from public.user_goals where id = v_row.goal_id and user_id = v_uid for update;
  if not found then
    raise exception 'not_found';
  end if;
  -- Otra sesión pudo borrarlo mientras esperábamos el candado.
  perform 1 from public.goal_contributions where id = p_id for update;
  if not found then
    raise exception 'not_found';
  end if;

  v_savings := v_goal.external_savings;
  if v_row.kind = 'outside' then
    v_savings := v_goal.external_savings - v_row.amount;
    if v_savings < 0 or v_savings >= 100000000 then
      raise exception 'savings_changed';
    end if;
    update public.user_goals set external_savings = v_savings where id = v_goal.id;
  end if;
  delete from public.goal_contributions where id = p_id;
  -- Si venía de la sincronización, la pregunta queda respondida: no vuelve a salir.
  return jsonb_build_object('external_savings', v_savings);
end;
$$;

create or replace function public.goal_contributions_list(p_goal_id uuid, p_limit int default 20)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', c.id, 'amount', c.amount, 'contributed_on', c.contributed_on,
      'kind', c.kind, 'source', c.source, 'note', c.note)
      order by c.contributed_on desc, c.created_at desc)
    from (
      select * from public.goal_contributions
       where goal_id = p_goal_id and user_id = v_uid
       order by contributed_on desc, created_at desc
       limit greatest(1, least(coalesce(p_limit, 20), 100))
    ) c), '[]'::jsonb);
end;
$$;

-- Lotes nuevos de tickers vinculados a una meta activa en USD que todavía no se
-- preguntaron dos veces ni se respondieron. Solo con el flag prendido.
create or replace function public.goal_contribution_candidates()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  if not public._rollout_on('porty_goal_contributions', v_uid) then
    return '[]'::jsonb;
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'goal_id', x.goal_id, 'position_id', x.position_id, 'ticker', x.ticker,
      'quantity', x.quantity, 'amount_usd', x.amount_usd, 'purchase_date', x.purchase_date)
      order by x.purchase_date desc, x.position_id)
    from (
      select g.id as goal_id, p.id as position_id, upper(p.ticker) as ticker, p.quantity,
             round(p.quantity * p.purchase_price, 2) as amount_usd,
             (p.purchase_date at time zone 'utc')::date as purchase_date
      from public.user_goals g
      join public.positions p on p.user_id = g.user_id
        and exists (select 1 from unnest(g.linked_tickers) t where upper(t) = upper(p.ticker))
      left join public.goal_contribution_asks a on a.goal_id = g.id and a.position_id = p.id
      where g.user_id = v_uid and g.status = 'active' and g.currency = 'USD'
        and p.source <> 'manual' and p.purchase_date_known is true
        and p.quantity > 0 and p.purchase_price > 0
        and p.purchase_date >= greatest(g.created_at, now() - interval '45 days')
        and p.purchase_date <= now() + interval '1 day'
        and a.answer is null and coalesce(a.shown_count, 0) < 2
        and not exists (select 1 from public.goal_contributions c
                         where c.goal_id = g.id and c.position_id = p.id)
      order by p.purchase_date desc, p.id
      limit 3
    ) x), '[]'::jsonb);
end;
$$;

create or replace function public.goal_contribution_ask_mark(p_goal_id uuid, p_position_id uuid, p_event text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_goal public.user_goals;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  if p_event is null or p_event not in ('seen', 'not_contribution') then
    raise exception 'invalid_argument';
  end if;
  select * into v_goal from public.user_goals where id = p_goal_id and user_id = v_uid;
  if not found then
    raise exception 'goal_not_found';
  end if;
  if not exists (
    select 1 from public.positions p
     where p.id = p_position_id and p.user_id = v_uid and p.source <> 'manual'
       and exists (select 1 from unnest(v_goal.linked_tickers) t where upper(t) = upper(p.ticker))
  ) then
    raise exception 'position_not_eligible';
  end if;

  if p_event = 'seen' then
    insert into public.goal_contribution_asks (goal_id, position_id, user_id, shown_count)
    values (p_goal_id, p_position_id, v_uid, 1)
    on conflict (goal_id, position_id) do update
      set shown_count = least(2, public.goal_contribution_asks.shown_count + 1), updated_at = now()
      where public.goal_contribution_asks.answer is null;
  else
    insert into public.goal_contribution_asks (goal_id, position_id, user_id, shown_count, answer)
    values (p_goal_id, p_position_id, v_uid, 0, 'not_contribution')
    on conflict (goal_id, position_id) do update
      set answer = 'not_contribution', updated_at = now()
      where public.goal_contribution_asks.answer is null;
  end if;
end;
$$;

revoke all on function public.goal_contribution_add(uuid, numeric, date, text, text, text, uuid) from public, anon, authenticated;
revoke all on function public.goal_contribution_delete(uuid) from public, anon, authenticated;
revoke all on function public.goal_contributions_list(uuid, int) from public, anon, authenticated;
revoke all on function public.goal_contribution_candidates() from public, anon, authenticated;
revoke all on function public.goal_contribution_ask_mark(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.goal_contribution_add(uuid, numeric, date, text, text, text, uuid) to authenticated, service_role;
grant execute on function public.goal_contribution_delete(uuid) to authenticated, service_role;
grant execute on function public.goal_contributions_list(uuid, int) to authenticated, service_role;
grant execute on function public.goal_contribution_candidates() to authenticated, service_role;
grant execute on function public.goal_contribution_ask_mark(uuid, uuid, text) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Variante `goal_pace` en la bandeja + entrega
-- ---------------------------------------------------------------------------

alter table public.porty_messages drop constraint if exists porty_messages_variant_check;
alter table public.porty_messages
  add constraint porty_messages_variant_check check (variant is null or variant in ('why_moved', 'goal_pace'));

-- Copia de la de 20261209110000; acepta también `goal_pace`.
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
  v_variant text;
  v_headlines jsonb := '[]'::jsonb;
  v_chips jsonb := '[]'::jsonb;
begin
  select * into v_run from public.porty_runs
   where id = p_run_id and kind in ('followup', 'heartbeat') for update;
  if not found then
    raise exception 'run_not_found';
  end if;
  if p_message is null or jsonb_typeof(p_message) <> 'object' then
    raise exception 'invalid_message';
  end if;

  -- Ola 3a/3b: solo una variante conocida; lo demás se ignora (mensaje normal).
  if p_message ->> 'variant' in ('why_moved', 'goal_pace') then
    v_variant := p_message ->> 'variant';
  end if;

  -- Titulares: hasta 3, cada uno con título y un enlace https (nunca otro esquema).
  if jsonb_typeof(p_message -> 'headlines') = 'array' then
    v_headlines := p_message -> 'headlines';
    if jsonb_array_length(v_headlines) > 3
       or exists (
         select 1 from jsonb_array_elements(v_headlines) e
         where jsonb_typeof(e) <> 'object'
            or jsonb_typeof(e -> 'title') is distinct from 'string'
            or jsonb_typeof(e -> 'url') is distinct from 'string'
            or (e ->> 'url') !~ '^https://[^[:space:]]{3,255}$'
            or char_length(e ->> 'title') > 300
       ) then
      raise exception 'invalid_headlines';
    end if;
  end if;

  -- Chips: opcionales; si no entran en el tope de la columna, el mensaje sale sin ellos.
  if jsonb_typeof(p_message -> 'chips') = 'array' and pg_column_size(p_message -> 'chips') <= 1024 then
    v_chips := p_message -> 'chips';
  end if;

  select id into v_msg_id from public.porty_messages where run_id = p_run_id;
  if v_msg_id is null then
    insert into public.porty_messages (
      user_id, run_id, schedule_id, kind, title, body, detail, question_key, question,
      facts, chips, language, variant, headlines, ai_ordered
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
      v_chips,
      coalesce(nullif(p_message ->> 'language', ''), 'es'),
      v_variant,
      v_headlines,
      coalesce((p_message -> 'ai_ordered') = 'true'::jsonb, false)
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

revoke all on function public.agent_deliver(uuid, jsonb, jsonb) from public, anon, authenticated;
grant execute on function public.agent_deliver(uuid, jsonb, jsonb) to service_role;

-- Copia de la de 20261209100800; `watch.seen` = {id, signal}: anota la firma del
-- ítem sin contar como aviso (para el primer estado de `goal_pace` v2).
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
  v_elem jsonb;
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
        -- Ola 3b: `seen` = [{id, signal}] anota la firma sin avisar (no toca last_fired_at ni el cooldown).
        for v_elem in select e.value from jsonb_array_elements(
            case when jsonb_typeof(v_watch -> 'seen') = 'array' then v_watch -> 'seen' else '[]'::jsonb end) e limit 20
        loop
          update public.porty_watch_items
             set last_signal = left(v_elem ->> 'signal', 120)
           where user_id = v_run.user_id and id = nullif(v_elem ->> 'id', '')::uuid
             and v_elem ->> 'signal' is not null;
        end loop;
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

revoke all on function public.agent_finish_run(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.agent_finish_run(uuid, jsonb) to service_role;

-- Copia de la de 20261209110000; suma a cada meta contrib_28d, contrib_count_90d
-- y monthly_needed, y el flag `goal_contributions` del usuario.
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
      'why_moved', public._rollout_on('porty_why_moved', p_user_id),
      'goal_contributions', public._rollout_on('porty_goal_contributions', p_user_id),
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
          'external_savings', g.external_savings, 'linked_tickers', to_jsonb(g.linked_tickers),
          'contrib_28d', coalesce((select sum(c.amount) from public.goal_contributions c
                                    where c.goal_id = g.id and c.contributed_on > current_date - 28), 0),
          'contrib_count_90d', (select count(*) from public.goal_contributions c
                                 where c.goal_id = g.id and c.contributed_on > current_date - 90),
          'monthly_needed', public._goal_monthly_needed(g.plan)))
        from public.user_goals g where g.user_id = p_user_id and g.status = 'active'), '[]'::jsonb),
      'alerts', coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', a.id, 'symbol', upper(a.symbol), 'condition', a.condition, 'target', a.target,
          'reference_price', a.reference_price))
        from (select * from public.price_alerts where user_id = p_user_id and status = 'active'
              order by created_at limit 50) a), '[]'::jsonb));
end;
$$;

revoke all on function public.agent_heartbeat_context(uuid) from public, anon, authenticated;
grant execute on function public.agent_heartbeat_context(uuid) to service_role;

-- ---------------------------------------------------------------------------
-- Flag de la tanda 3b (B6; apagado; formato PortyRolloutFlag)
-- ---------------------------------------------------------------------------

insert into public.app_config (key, value) values
  ('porty_goal_contributions', '{"percent":0,"users":[]}'::jsonb),
  ('porty_price_performance', '{"percent":0,"users":[]}'::jsonb)
on conflict (key) do nothing;
