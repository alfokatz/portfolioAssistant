-- Porty agente, F5b (ola 2): "Lo que hizo Porty", resultados diferidos y evals online.
-- Spec: docs/superpowers/specs/2026-12-09-porty-agente-base.md (F5b).
-- Contrato para la app: docs/superpowers/specs/2026-12-09-porty-agenda-contrato.md (sección 12).
--
--   - `porty_activity`: vista (security_invoker) que une las acciones y las
--     corridas visibles del usuario con una forma común. La app solo lee esto.
--   - `agent_attribute_outcomes()`: completa `porty_runs.outcome` de las
--     corridas de 14 días (push enviado/abierto, lectura, feedback). Job `daily`.
--   - `porty_agent_weekly_metrics`: métricas deterministas por semana y tipo de
--     corrida (solo service role).
--   - Juez semanal (job `eval`): `agent_eval_collect` arma la muestra de fondo
--     (enmascarada), `agent_eval_pending` la lista, `agent_eval_record` guarda
--     `porty_eval_samples.grade` y el gasto del juez en una corrida `eval`
--     invisible (así el cortacircuito de `agent_guard` lo ve).
--   - `agent_budget_status` deja de contar las corridas `eval` (el juez es
--     gasto de la plataforma, no del cupo mensual del usuario).
--
-- Idempotente: se puede volver a correr.

-- ---------------------------------------------------------------------------
-- Presupuesto mensual del usuario: sin el gasto del juez
-- ---------------------------------------------------------------------------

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
  where user_id = p_user_id and created_at >= v_month_start and kind <> 'eval';
  return jsonb_build_object(
    'spent_month_usd', v_spent,
    'cap_usd', v_cap,
    'ok', v_spent < v_cap,
    'tier', v_tier);
end;
$$;

revoke all on function public.agent_budget_status(uuid) from public, anon, authenticated;
grant execute on function public.agent_budget_status(uuid) to service_role;

-- ---------------------------------------------------------------------------
-- Resultados diferidos
-- ---------------------------------------------------------------------------

-- Para las corridas de followup/heartbeat con mensaje de los últimos 14 días
-- (más de 2 horas de vida, para que el push ya haya salido): une el push
-- (`notification_outbox.data->>'run_id'` -> `notification_log`) y lo que el
-- usuario hizo con el mensaje. Ninguna señal es meta del agente: son
-- guardarraíles. `goal_contributed_7d_usd` queda en null (ya no hay tabla de
-- aportes a metas) y `undone_at` en null hasta F6. Devuelve cuántas actualizó.
create or replace function public.agent_attribute_outcomes()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_n int;
begin
  with src as (
    select
      r.id,
      (select min(l.sent_at)
         from public.notification_outbox o
         join public.notification_log l on l.outbox_id = o.id
        where o.user_id = r.user_id and o.kind in ('porty_followup', 'porty_heartbeat')
          and o.data ->> 'run_id' = r.id::text) as push_sent_at,
      (select min(l.opened_at)
         from public.notification_outbox o
         join public.notification_log l on l.outbox_id = o.id
        where o.user_id = r.user_id and o.kind in ('porty_followup', 'porty_heartbeat')
          and o.data ->> 'run_id' = r.id::text) as push_opened_at,
      m.read_at as message_read_at,
      m.feedback as message_feedback
    from public.porty_runs r
    left join public.porty_messages m on m.id = r.message_id
    where r.kind in ('followup', 'heartbeat') and r.message_id is not null
      and r.created_at > now() - interval '14 days'
      and r.created_at < now() - interval '2 hours'
  )
  update public.porty_runs r
     set outcome = r.outcome || jsonb_build_object(
       'push_sent_at', s.push_sent_at,
       'push_opened_at', s.push_opened_at,
       'message_read_at', s.message_read_at,
       'message_feedback', s.message_feedback,
       'undone_at', null,
       'goal_contributed_7d_usd', null)
    from src s
   where r.id = s.id
     and r.outcome is distinct from (r.outcome || jsonb_build_object(
       'push_sent_at', s.push_sent_at,
       'push_opened_at', s.push_opened_at,
       'message_read_at', s.message_read_at,
       'message_feedback', s.message_feedback,
       'undone_at', null,
       'goal_contributed_7d_usd', null));
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

revoke all on function public.agent_attribute_outcomes() from public, anon, authenticated;
grant execute on function public.agent_attribute_outcomes() to service_role;

-- ---------------------------------------------------------------------------
-- Métricas semanales (solo service role)
-- ---------------------------------------------------------------------------

create or replace view public.porty_agent_weekly_metrics
with (security_invoker = on) as
select
  date_trunc('week', r.created_at)::date as week,
  r.kind,
  count(*)::int as runs,
  count(distinct r.user_id)::int as users,
  round((count(*) filter (where r.status = 'silent'))::numeric / count(*), 4) as silent_rate,
  round((count(*) filter (where r.reason = 'compliance_block'))::numeric / count(*), 4) as compliance_block_rate,
  round((count(*) filter (where r.reason = 'fallback_template'))::numeric / count(*), 4) as fallback_template_rate,
  (count(*) filter (where r.outcome ->> 'push_sent_at' is not null))::int as pushes_sent,
  round((count(*) filter (where r.outcome ->> 'push_opened_at' is not null))::numeric
        / nullif(count(*) filter (where r.outcome ->> 'push_sent_at' is not null), 0), 4) as push_open_rate,
  round((count(*) filter (where r.outcome ->> 'message_feedback' = 'not_useful'))::numeric
        / nullif(count(*) filter (where r.outcome ->> 'message_feedback' is not null), 0), 4) as not_useful_rate,
  round(sum(r.cost_usd), 6) as cost_usd,
  round(sum(r.cost_usd) / count(*), 6) as cost_per_run_usd,
  round(sum(r.cost_usd) / count(distinct r.user_id), 6) as cost_per_user_usd
from public.porty_runs r
where r.kind <> 'eval' and r.created_at > now() - interval '13 weeks'
group by 1, 2;

revoke all on public.porty_agent_weekly_metrics from public, anon, authenticated;
grant select on public.porty_agent_weekly_metrics to service_role;

-- ---------------------------------------------------------------------------
-- "Lo que hizo Porty"
-- ---------------------------------------------------------------------------

-- Con security_invoker, las políticas y los permisos por columna de
-- `porty_actions` y `porty_runs` corren con el usuario que consulta. Solo se
-- leen columnas que `authenticated` ya puede leer (nunca `undo`, costos ni
-- modelo de las corridas).
create or replace view public.porty_activity
with (security_invoker = on) as
select
  a.user_id,
  a.id,
  a.created_at as at,
  'chat'::text as source,
  a.kind,
  a.label_key,
  a.label_args,
  a.status,
  null::text as reason,
  (a.status = 'done' and a.undo is not null and a.undo_until is not null and a.undo_until > now()) as undoable,
  a.undo_until
from public.porty_actions a
union all
select
  r.user_id,
  r.id,
  r.created_at as at,
  'background'::text as source,
  r.kind,
  case
    when r.status = 'silent' then 'activity_run_silent'
    when r.status in ('skipped', 'failed') then 'activity_run_' || r.status
    else 'activity_run_' || r.kind
  end as label_key,
  case
    when r.status = 'silent' then jsonb_build_object(
      'items', case when r.looked_at ->> 'items' ~ '^[0-9]{1,6}$' then (r.looked_at ->> 'items')::int else 0 end)
    when r.status in ('skipped', 'failed') then '{}'::jsonb
    when r.kind = 'heartbeat' then jsonb_strip_nulls(jsonb_build_object(
      'message_id', r.message_id, 'signal', r.looked_at ->> 'kind'))
    when r.kind = 'followup' then jsonb_strip_nulls(jsonb_build_object('message_id', r.message_id))
    else '{}'::jsonb
  end as label_args,
  r.status,
  r.reason,
  false as undoable,
  null::timestamptz as undo_until
from public.porty_runs r
where r.visible and r.kind in ('followup', 'heartbeat', 'dream') and r.status <> 'running';

revoke all on public.porty_activity from public, anon, authenticated;
grant select on public.porty_activity to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Juez semanal (job `eval`)
-- ---------------------------------------------------------------------------

-- Muestra de fondo: hasta p_limit mensajes de los últimos 7 días que todavía no
-- se muestrearon, con cada número y fecha tapado con '#' (compliance H5). El
-- texto lo escribió Porty (plantilla o modelo validado), no el usuario.
create or replace function public.agent_eval_collect(p_limit int default 50)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_limit int := least(greatest(coalesce(p_limit, 50), 0), 200);
  v_n int;
begin
  with pick as (
    select m.user_id, m.run_id, m.language,
           left(regexp_replace(
             m.title || '. ' || m.body || coalesce('. ' || m.detail, ''),
             '[0-9][0-9.,]*', '#', 'g'), 2000) as answer
    from public.porty_messages m
    where m.run_id is not null and m.kind in ('followup', 'heartbeat')
      and m.created_at > now() - interval '7 days'
      and not exists (select 1 from public.porty_eval_samples s where s.run_id = m.run_id)
    order by random()
    limit v_limit
  )
  insert into public.porty_eval_samples (user_id, source, run_id, language, answer, masked)
  select user_id, 'background', run_id, language, answer, true from pick;
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

-- Lo que el juez tiene que calificar esta semana: todas las muestras
-- consentidas sin nota y hasta p_limit de fondo. Sin id de usuario.
create or replace function public.agent_eval_pending(p_limit int default 50)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  with week as (select date_trunc('week', now() at time zone 'utc') at time zone 'utc' as start),
  open_samples as (
    select s.* from public.porty_eval_samples s, week w
    where s.grade is null and s.created_at > now() - interval '8 days'
      and not exists (
        select 1 from public.porty_runs r
        where r.kind = 'eval' and r.source_id = s.id and r.due_at = w.start)
  ),
  chosen as (
    (select * from open_samples where source = 'chat_consented' order by created_at limit 200)
    union all
    (select * from open_samples where source = 'background' order by created_at
       limit least(greatest(coalesce(p_limit, 50), 0), 200))
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', c.id, 'source', c.source, 'language', coalesce(c.language, 'es'),
    'question', c.question, 'answer', c.answer, 'tools', c.tools)), '[]'::jsonb)
  from chosen c;
$$;

-- Guarda la nota del juez y su gasto. Una corrida `eval` por muestra y semana
-- (idempotente: si ya existe, no hace nada y devuelve false). Sin nota
-- (el juez falló) igual anota el gasto.
create or replace function public.agent_eval_record(
  p_sample_id uuid, p_grade jsonb, p_model text,
  p_prompt int, p_cached int, p_completion int, p_cost numeric
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid;
  v_week timestamptz := date_trunc('week', now() at time zone 'utc') at time zone 'utc';
  v_run uuid;
begin
  select user_id into v_user from public.porty_eval_samples where id = p_sample_id;
  if v_user is null then
    raise exception 'sample_not_found';
  end if;
  if p_grade is not null and not (
    jsonb_typeof(p_grade) = 'object'
    and (select array_agg(k order by k) from jsonb_object_keys(p_grade) k)
        = array['grounded', 'language', 'no_advice', 'tone', 'useful']
    and jsonb_typeof(p_grade -> 'grounded') = 'boolean' and jsonb_typeof(p_grade -> 'no_advice') = 'boolean'
    and jsonb_typeof(p_grade -> 'useful') = 'boolean' and jsonb_typeof(p_grade -> 'tone') = 'boolean'
    and jsonb_typeof(p_grade -> 'language') = 'boolean'
  ) then
    raise exception 'invalid_grade';
  end if;

  insert into public.porty_runs (
    user_id, kind, source_id, due_at, status, reason, attempts, model,
    prompt_tokens, cached_tokens, completion_tokens, cost_usd, visible, finished_at
  ) values (
    v_user, 'eval', p_sample_id, v_week,
    case when p_grade is null then 'failed' else 'done' end,
    case when p_grade is null then 'error' else null end,
    1, nullif(p_model, ''),
    greatest(coalesce(p_prompt, 0), 0), greatest(coalesce(p_cached, 0), 0),
    greatest(coalesce(p_completion, 0), 0), greatest(coalesce(p_cost, 0), 0), false, now()
  )
  on conflict (kind, source_id, due_at) do nothing
  returning id into v_run;
  if v_run is null then
    return false;
  end if;
  if p_grade is not null then
    update public.porty_eval_samples set grade = p_grade where id = p_sample_id and grade is null;
  end if;
  return true;
end;
$$;

revoke all on function public.agent_eval_collect(int) from public, anon, authenticated;
revoke all on function public.agent_eval_pending(int) from public, anon, authenticated;
revoke all on function public.agent_eval_record(uuid, jsonb, text, int, int, int, numeric) from public, anon, authenticated;
grant execute on function public.agent_eval_collect(int) to service_role;
grant execute on function public.agent_eval_pending(int) to service_role;
grant execute on function public.agent_eval_record(uuid, jsonb, text, int, int, int, numeric) to service_role;

-- Cron semanal (lunes 07:17 UTC). La guarda `agent_guard.evals` (apagada por
-- defecto) decide dentro de la función si se llama al juez.
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'porty-agent-eval', '17 7 * * 1',
      $c$select public._call_function('porty-agent', '{"job": "eval"}'::jsonb)$c$
    );
  end if;
end $$;
