-- Porty agente, ola 2: el tope de pedidos activos por plan se vuelve a
-- controlar al reclamar (seguridad, severidad media).
--
-- Antes solo se miraba al crear o reanudar (`_porty_schedules_guard`): un
-- usuario con trial Gold creaba 30 pedidos, cancelaba el trial y los 30
-- seguían corriendo en Free (tope 1). Ahora `agent_claim_due` y
-- `agent_claim_event` llaman a `_porty_enforce_plan_cap`: si el usuario tiene
-- más activos que `plan_limits.agent_schedules`, deja activos los más
-- antiguos (created_at, id) y pausa el resto con `status_reason = 'plan'` y
-- sin próxima ejecución. Reanudar vuelve a pasar por el tope del trigger.
--
-- `agent_claim_due` y `agent_claim_event` son copias de 20261209100600 con ese
-- paso agregado. Idempotente.

create or replace function public._porty_enforce_plan_cap(p_user_id uuid)
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tier text;
  v_limit int;
  v_n int := 0;
begin
  if p_user_id is null then
    return 0;
  end if;
  -- Mismo candado que el trigger de alta: no compite con un alta en curso.
  perform pg_advisory_xact_lock(hashtext('porty_schedules:' || p_user_id::text));
  v_tier := coalesce(public._effective_tier(p_user_id), 'free');
  select agent_schedules into v_limit from public.plan_limits where tier = v_tier;
  v_limit := coalesce(v_limit, (select agent_schedules from public.plan_limits where tier = 'free'), 1);

  update public.porty_schedules s
     set status = 'paused', status_reason = 'plan', next_run_at = null
   where s.user_id = p_user_id and s.status = 'active'
     and s.id not in (
       select k.id from public.porty_schedules k
       where k.user_id = p_user_id and k.status = 'active'
       order by k.created_at, k.id
       limit greatest(v_limit, 0));
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

revoke all on function public._porty_enforce_plan_cap(uuid) from public, anon, authenticated;
grant execute on function public._porty_enforce_plan_cap(uuid) to service_role;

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
  v_uid uuid;
begin
  -- Tope de pedidos activos por plan (el plan puede haber bajado: trial
  -- cancelado, baja). Los más nuevos que sobran se pausan antes de reclamar.
  for v_uid in
    select distinct s.user_id from public.porty_schedules s
    where s.status = 'active' and s.cadence <> 'on_event'
      and s.next_run_at is not null and s.next_run_at <= v_now
      and public._rollout_on('porty_followups', s.user_id)
  loop
    perform public._porty_enforce_plan_cap(v_uid);
  end loop;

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
  -- Tope por plan: si sobra, el pedido (u otro más nuevo) se pausa.
  if public._porty_enforce_plan_cap(v_s.user_id) > 0 then
    select * into v_s from public.porty_schedules
     where id = p_schedule_id and status = 'active' and cadence = 'on_event';
    if not found then
      return null;
    end if;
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

revoke all on function public.agent_claim_due(int, int) from public, anon, authenticated;
revoke all on function public.agent_claim_event(uuid, date, int) from public, anon, authenticated;
grant execute on function public.agent_claim_due(int, int) to service_role;
grant execute on function public.agent_claim_event(uuid, date, int) to service_role;
