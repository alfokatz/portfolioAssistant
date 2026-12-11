-- Test de 20261209101000_porty_activity.sql (Porty agente, F5b, ola 2):
--   - `porty_activity`: cada usuario ve solo lo suyo (security_invoker), con
--     la forma del contrato; sin corridas running / invisibles / episode / eval;
--     `undoable` según la ventana; anon no la lee; `select *` de `porty_runs`
--     sigue prohibido para la app
--   - `porty_agent_weekly_metrics`: solo service role
--   - `agent_attribute_outcomes`: push enviado/abierto, lectura y feedback
--   - juez: muestra de fondo enmascarada, pendientes, nota validada, una
--     corrida eval por muestra y semana, y el gasto del juez no cuenta en el
--     presupuesto mensual del usuario
--
-- Corre contra una base con las migraciones aplicadas. Si termina, imprime
-- PORTY_ACTIVITY_DB_TEST_OK.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/porty_activity_db_test.sql
--
-- Todo corre dentro de una transacción que se deshace al final.

begin;

create function pg_temp.err_of(p_sql text) returns text[] language plpgsql as $$
declare v_msg text;
begin
  execute p_sql;
  return null;
exception when others then
  get stacked diagnostics v_msg = message_text;
  return array[v_msg, sqlstate];
end;
$$;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000e1001', 'act-a@test.local'),
  ('00000000-0000-0000-0000-0000000e1002', 'act-b@test.local');

-- ── Datos ───────────────────────────────────────────────────────────────────
insert into public.porty_actions (user_id, proposal_id, kind, label_key, label_args, undo, undo_until, status) values
  ('00000000-0000-0000-0000-0000000e1001', 'prop-a-open', 'buy', 'action_buy', '{"ticker":"AAPL"}', '{"op":"x"}', now() + interval '10 minutes', 'done'),
  ('00000000-0000-0000-0000-0000000e1001', 'prop-a-old', 'alert', 'action_alert', '{}', '{"op":"x"}', now() - interval '10 minutes', 'done'),
  ('00000000-0000-0000-0000-0000000e1002', 'prop-b', 'sell', 'action_sell', '{}', '{"op":"x"}', now() + interval '10 minutes', 'done');

insert into public.porty_runs (id, user_id, kind, source_id, due_at, status, reason, looked_at, visible, cost_usd, created_at, finished_at) values
  ('00000000-0000-0000-0000-00000000f001', '00000000-0000-0000-0000-0000000e1001', 'heartbeat', '00000000-0000-0000-0000-0000000e1001', '2026-12-01T11:30:00Z', 'silent', 'no_signal', '{"items":5}', true, 0, now() - interval '3 days', now()),
  ('00000000-0000-0000-0000-00000000f002', '00000000-0000-0000-0000-0000000e1001', 'heartbeat', '00000000-0000-0000-0000-0000000e1001', '2026-12-02T11:30:00Z', 'delivered', null, '{"items":6,"kind":"big_move"}', true, 0.001, now() - interval '3 days', now()),
  ('00000000-0000-0000-0000-00000000f003', '00000000-0000-0000-0000-0000000e1001', 'heartbeat', '00000000-0000-0000-0000-0000000e1001', '2026-12-03T11:30:00Z', 'running', null, '{}', true, 0, now(), null),
  ('00000000-0000-0000-0000-00000000f004', '00000000-0000-0000-0000-0000000e1001', 'followup', '00000000-0000-0000-0000-0000000e1001', '2026-12-04T11:30:00Z', 'delivered', null, '{}', false, 0, now(), now()),
  ('00000000-0000-0000-0000-00000000f005', '00000000-0000-0000-0000-0000000e1001', 'episode', null, null, 'done', null, '{}', true, 0, now(), now()),
  ('00000000-0000-0000-0000-00000000f006', '00000000-0000-0000-0000-0000000e1002', 'heartbeat', '00000000-0000-0000-0000-0000000e1002', '2026-12-02T11:30:00Z', 'silent', 'no_signal', '{"items":2}', true, 0, now(), now());

-- Una corrida de hace 20 días y otra de hace minutos, ambas con mensaje: fuera de la ventana.
insert into public.porty_runs (id, user_id, kind, source_id, due_at, status, looked_at, created_at, finished_at) values
  ('00000000-0000-0000-0000-00000000f007', '00000000-0000-0000-0000-0000000e1001', 'heartbeat', '00000000-0000-0000-0000-0000000e1001', '2026-11-01T11:30:00Z', 'delivered', '{}', now() - interval '20 days', now()),
  ('00000000-0000-0000-0000-00000000f008', '00000000-0000-0000-0000-0000000e1001', 'heartbeat', '00000000-0000-0000-0000-0000000e1001', '2026-12-05T11:30:00Z', 'delivered', '{}', now() - interval '5 minutes', now());

insert into public.porty_messages (id, user_id, run_id, kind, title, body, detail, language, read_at, feedback) values
  ('00000000-0000-0000-0000-00000000a001', '00000000-0000-0000-0000-0000000e1001', '00000000-0000-0000-0000-00000000f002', 'heartbeat',
   'NVDA subió 6 %', 'NVDA cotizó en 300 y subió 6 % hoy.', 'Cerró en 312,5 USD.', 'es', now() - interval '2 days', 'not_useful');
update public.porty_runs set message_id = '00000000-0000-0000-0000-00000000a001' where id = '00000000-0000-0000-0000-00000000f002';
insert into public.porty_messages (id, user_id, run_id, kind, title, body, language) values
  ('00000000-0000-0000-0000-00000000a002', '00000000-0000-0000-0000-0000000e1001', '00000000-0000-0000-0000-00000000f007', 'heartbeat', 't', 'b', 'es'),
  ('00000000-0000-0000-0000-00000000a003', '00000000-0000-0000-0000-0000000e1001', '00000000-0000-0000-0000-00000000f008', 'heartbeat', 't', 'b', 'es');
update public.porty_messages set created_at = now() - interval '20 days' where id = '00000000-0000-0000-0000-00000000a002';
update public.porty_runs set message_id = '00000000-0000-0000-0000-00000000a002' where id = '00000000-0000-0000-0000-00000000f007';
update public.porty_runs set message_id = '00000000-0000-0000-0000-00000000a003' where id = '00000000-0000-0000-0000-00000000f008';

-- ── porty_activity como usuario A ───────────────────────────────────────────
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000e1001","role":"authenticated"}';
do $$
declare r record; n int;
begin
  select count(*) into n from public.porty_activity;
  if n <> 6 then raise exception 'A debía ver 6 filas (2 acciones + 4 corridas) y ve %', n; end if;
  if exists (select 1 from public.porty_activity where user_id <> '00000000-0000-0000-0000-0000000e1001') then
    raise exception 'A ve filas de otro usuario';
  end if;
  if exists (select 1 from public.porty_activity where id in (
      '00000000-0000-0000-0000-00000000f003', '00000000-0000-0000-0000-00000000f004',
      '00000000-0000-0000-0000-00000000f005')) then
    raise exception 'aparecieron corridas running / invisibles / episode';
  end if;
  select * into r from public.porty_activity where id = '00000000-0000-0000-0000-00000000f001';
  if r.source <> 'background' or r.kind <> 'heartbeat' or r.label_key <> 'activity_run_silent'
     or r.label_args <> '{"items": 5}' or r.status <> 'silent' or r.reason <> 'no_signal'
     or r.undoable is not false or r.undo_until is not null then
    raise exception 'corrida silenciosa mal: %', r;
  end if;
  select * into r from public.porty_activity where id = '00000000-0000-0000-0000-00000000f002';
  if r.label_key <> 'activity_run_heartbeat' or r.status <> 'delivered'
     or r.label_args <> '{"message_id": "00000000-0000-0000-0000-00000000a001", "signal": "big_move"}' then
    raise exception 'corrida con aviso mal: %', r;
  end if;
  select * into r from public.porty_activity where source = 'chat' and label_key = 'action_buy';
  if r.kind <> 'buy' or r.undoable is not true or r.undo_until is null or r.status <> 'done' or r.reason is not null then
    raise exception 'acción abierta mal: %', r;
  end if;
  if (select undoable from public.porty_activity where label_key = 'action_alert') is not false then
    raise exception 'la acción vencida figura como deshacible';
  end if;
end $$;

-- `select *` de porty_runs sigue fallando para la app; la vista no filtra `undo` ni costos.
do $$
declare e text[];
begin
  e := pg_temp.err_of('select * from public.porty_runs');
  if e is null or e[2] <> '42501' then raise exception 'select * de porty_runs tenía que dar permission denied: %', e; end if;
  e := pg_temp.err_of('select cost_usd from public.porty_activity');
  if e is null or e[2] <> '42703' then raise exception 'la vista no debe exponer cost_usd: %', e; end if;
  e := pg_temp.err_of('select * from public.porty_agent_weekly_metrics');
  if e is null or e[2] <> '42501' then raise exception 'authenticated leyó las métricas: %', e; end if;
end $$;
reset role;

set local role anon;
do $$
declare e text[];
begin
  e := pg_temp.err_of('select * from public.porty_activity');
  if e is null or e[2] <> '42501' then raise exception 'anon leyó porty_activity: %', e; end if;
end $$;
reset role;

-- ── Resultados diferidos ────────────────────────────────────────────────────
insert into public.notification_outbox (id, user_id, kind, dedupe_key, data, status)
  overriding system value
  values (990001, '00000000-0000-0000-0000-0000000e1001', 'porty_heartbeat', 'porty:00000000-0000-0000-0000-00000000f002',
          '{"run_id":"00000000-0000-0000-0000-00000000f002"}', 'sent');
insert into public.notification_log (user_id, outbox_id, kind, sent_at, opened_at)
  values ('00000000-0000-0000-0000-0000000e1001', 990001, 'porty_heartbeat', now() - interval '3 days', now() - interval '3 days' + interval '5 minutes');
do $$
declare o jsonb; n int;
begin
  n := public.agent_attribute_outcomes();
  if n < 1 then raise exception 'no actualizó ninguna corrida'; end if;
  select outcome into o from public.porty_runs where id = '00000000-0000-0000-0000-00000000f002';
  if o ->> 'push_sent_at' is null or o ->> 'push_opened_at' is null or o ->> 'message_read_at' is null
     or o ->> 'message_feedback' <> 'not_useful' or not (o ? 'undone_at') or not (o ? 'goal_contributed_7d_usd') then
    raise exception 'outcome mal: %', o;
  end if;
  if exists (select 1 from public.porty_runs where id in ('00000000-0000-0000-0000-00000000f007', '00000000-0000-0000-0000-00000000f008')
             and outcome <> '{}'::jsonb) then
    raise exception 'tocó corridas fuera de la ventana de 14 días / 2 horas';
  end if;
  -- Idempotente.
  if public.agent_attribute_outcomes() <> 0 then raise exception 'volvió a actualizar sin cambios'; end if;
  -- Una corrida sin mensaje no se toca.
  if (select outcome from public.porty_runs where id = '00000000-0000-0000-0000-00000000f001') <> '{}'::jsonb then
    raise exception 'tocó una corrida sin mensaje';
  end if;
end $$;

-- ── Métricas (service role) ─────────────────────────────────────────────────
set local role service_role;
do $$
declare m record;
begin
  select * into m from public.porty_agent_weekly_metrics
   where kind = 'heartbeat' and week = date_trunc('week', now() - interval '3 days')::date;
  if m is null then raise exception 'sin métricas de heartbeat'; end if;
  if m.pushes_sent <> 1 or m.push_open_rate <> 1 or m.not_useful_rate <> 1 then
    raise exception 'métricas mal: %', m;
  end if;
  if exists (select 1 from public.porty_agent_weekly_metrics where kind = 'eval') then
    raise exception 'las métricas incluyen eval';
  end if;
end $$;
reset role;

-- ── Juez ────────────────────────────────────────────────────────────────────
do $$
declare
  n int; p jsonb; v_id uuid; v_bg uuid; v_cons uuid; e text[]; b jsonb;
begin
  insert into public.porty_eval_samples (user_id, source, language, question, answer, consent_version, consented_at)
  values ('00000000-0000-0000-0000-0000000e1002', 'chat_consented', 'es', '¿Cómo viene mi cartera?', 'Está al 40 %.', 1, now())
  returning id into v_cons;

  n := public.agent_eval_collect(50);
  if n <> 2 then raise exception 'la muestra de fondo debía ser 2 mensajes de la semana y fue %', n; end if;
  select id into v_bg from public.porty_eval_samples where source = 'background' and run_id = '00000000-0000-0000-0000-00000000f002';
  if (select answer from public.porty_eval_samples where id = v_bg) ~ '[0-9]' or not (select masked from public.porty_eval_samples where id = v_bg) then
    raise exception 'la muestra de fondo no está enmascarada: %', (select answer from public.porty_eval_samples where id = v_bg);
  end if;
  if public.agent_eval_collect(50) <> 0 then raise exception 'muestreó dos veces el mismo mensaje'; end if;

  p := public.agent_eval_pending(50);
  if jsonb_array_length(p) <> 3 or p::text like '%user_id%' then raise exception 'pendientes mal: %', p; end if;

  -- Nota inválida.
  e := pg_temp.err_of(format($q$select public.agent_eval_record(%L, '{"grounded":true}', 'm', 1, 0, 1, 0.001)$q$, v_cons));
  if e is null or e[1] <> 'invalid_grade' then raise exception 'aceptó una nota incompleta: %', e; end if;
  e := pg_temp.err_of(format($q$select public.agent_eval_record(%L, '{"grounded":1,"no_advice":true,"useful":true,"tone":true,"language":true}', 'm', 1, 0, 1, 0.001)$q$, v_cons));
  if e is null or e[1] <> 'invalid_grade' then raise exception 'aceptó una nota con tipos mal: %', e; end if;

  if not public.agent_eval_record(v_cons,
       '{"grounded":true,"no_advice":true,"useful":false,"tone":true,"language":true}', 'gpt-6-luna', 400, 0, 20, 0.0007) then
    raise exception 'no guardó la nota';
  end if;
  if (select grade ->> 'useful' from public.porty_eval_samples where id = v_cons) <> 'false' then
    raise exception 'la nota no quedó en la muestra';
  end if;
  -- Misma semana: no duplica ni gasta de nuevo.
  if public.agent_eval_record(v_cons,
       '{"grounded":false,"no_advice":false,"useful":false,"tone":false,"language":false}', 'gpt-6-luna', 400, 0, 20, 0.0007) then
    raise exception 'registró dos veces la misma muestra en la semana';
  end if;
  if (select grade ->> 'grounded' from public.porty_eval_samples where id = v_cons) <> 'true' then
    raise exception 'la segunda llamada pisó la nota';
  end if;
  -- Un fallo del juez anota el gasto sin nota y la muestra no vuelve a salir esta semana.
  perform public.agent_eval_record(v_bg, null, 'gpt-6-luna', 400, 0, 0, 0.0004);
  p := public.agent_eval_pending(50);
  if jsonb_array_length(p) <> 1 then raise exception 'debía quedar solo la otra muestra de fondo: %', p; end if;

  -- La corrida eval es invisible, y su costo no cuenta en el cupo mensual del usuario.
  if exists (select 1 from public.porty_runs where kind = 'eval' and visible) then
    raise exception 'corrida eval visible';
  end if;
  if (select count(*) from public.porty_runs where kind = 'eval' and cost_usd > 0) <> 2 then
    raise exception 'el gasto del juez no quedó en el libro';
  end if;
  b := public.agent_budget_status('00000000-0000-0000-0000-0000000e1002');
  if (b ->> 'spent_month_usd')::numeric <> 0 then raise exception 'el juez descontó del cupo del usuario: %', b; end if;
  -- ...pero el cortacircuito global sí lo ve.
  if (public.agent_guard() ->> 'spent_day_usd')::numeric < 0.001 then
    raise exception 'agent_guard no ve el gasto del juez: %', public.agent_guard();
  end if;
end $$;

-- Solo service role.
set local role authenticated;
do $$
declare e text[];
begin
  e := pg_temp.err_of('select public.agent_eval_pending(10)');
  if e is null or e[2] <> '42501' then raise exception 'authenticated llamó agent_eval_pending: %', e; end if;
  e := pg_temp.err_of('select public.agent_attribute_outcomes()');
  if e is null or e[2] <> '42501' then raise exception 'authenticated llamó agent_attribute_outcomes: %', e; end if;
end $$;
reset role;

select 'PORTY_ACTIVITY_DB_TEST_OK' as result;
rollback;
