-- Porty agente, F4b (ola 2, arreglos de seguridad):
--   1. `agent_claim_heartbeat`: tope duro de una corrida por período de cadencia
--      (20 h diaria, 6 días semanal) aunque el usuario cambie su zona horaria.
--   2. `agent_heartbeat_model_budget`: corridas de heartbeat con gasto de modelo
--      en 7 días contra el cupo semanal del plan (1/2/3). `agent_push_budget`
--      solo cuenta push enviados y con `proactive_push = false` nunca se descuenta.
-- Idempotente: create or replace.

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

    -- Tope duro por usuario: `due_at` depende de la zona (la edita el usuario),
    -- así que cambiarla abriría ventanas nuevas. Si ya hubo una corrida de
    -- heartbeat en el período de la cadencia, no se abre otra.
    if exists (
      select 1 from public.porty_runs r
      where r.user_id = v_u.user_id and r.kind = 'heartbeat'
        and r.due_at > v_now - case v_u.cadence when 'daily' then interval '20 hours' else interval '6 days' end
    ) then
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

create or replace function public.agent_heartbeat_model_budget(p_user_id uuid)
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
  select count(*) into v_used from public.porty_runs r
   where r.user_id = p_user_id and r.kind = 'heartbeat' and r.cost_usd > 0
     and r.created_at > now() - interval '7 days';
  return jsonb_build_object('used_7d', v_used, 'cap', v_cap, 'ok', v_used < v_cap, 'tier', v_tier);
end;
$$;

revoke all on function public.agent_claim_heartbeat(int, int, timestamptz) from public, anon, authenticated;
revoke all on function public.agent_heartbeat_model_budget(uuid) from public, anon, authenticated;
grant execute on function public.agent_claim_heartbeat(int, int, timestamptz) to service_role;
grant execute on function public.agent_heartbeat_model_budget(uuid) to service_role;
