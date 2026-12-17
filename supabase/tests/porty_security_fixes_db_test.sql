-- Test de 20261209103000_porty_security_fixes.sql (Porty agente, F5b/F6, revisión
-- de seguridad 2026-12-09):
--   1. la muestra de fondo del juez no toma recordatorios (texto del usuario)
--   2. el dreaming ignora episodios con `remember_conversations = false`
--   3. tope de muestras consentidas: 10 por día (trigger) y 5 por usuario al juez
--   4. `dream_undo` no pisa ediciones posteriores y cuenta lo salteado
--
-- Corre contra una base con las migraciones aplicadas. Si termina, imprime
-- PORTY_SECURITY_FIXES_DB_TEST_OK.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/porty_security_fixes_db_test.sql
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

create function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
end;
$$;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000f5001', 'fix-a@test.local'),
  ('00000000-0000-0000-0000-0000000f5002', 'fix-b@test.local'),
  ('00000000-0000-0000-0000-0000000f5003', 'fix-c@test.local'),
  ('00000000-0000-0000-0000-0000000f5004', 'fix-d@test.local');

-- ── 1. Muestra de fondo sin recordatorios ───────────────────────────────────
update public.app_config set value = '{"percent": 100, "users": []}' where key = 'porty_followups';
-- (sin triggers: el guardia de plan limita a 1 pedido activo y a plantillas por plan)
set local session_replication_role = replica;
insert into public.porty_schedules (id, user_id, template, title, note, cadence, timezone) values
  ('00000000-0000-0000-0000-00000f500a01', '00000000-0000-0000-0000-0000000f5001', 'reminder', 'Llamar a Juan', 'Mi CBU 0123456789', 'daily', 'UTC'),
  ('00000000-0000-0000-0000-00000f500a02', '00000000-0000-0000-0000-0000000f5001', 'weekly_recap', 'Resumen', '', 'daily', 'UTC');
set local session_replication_role = origin;
insert into public.porty_runs (id, user_id, kind, source_id, due_at, status) values
  ('00000000-0000-0000-0000-00000f500b01', '00000000-0000-0000-0000-0000000f5001', 'followup', '00000000-0000-0000-0000-00000f500a01', now(), 'delivered'),
  ('00000000-0000-0000-0000-00000f500b02', '00000000-0000-0000-0000-0000000f5001', 'followup', '00000000-0000-0000-0000-00000f500a02', now(), 'delivered'),
  ('00000000-0000-0000-0000-00000f500b03', '00000000-0000-0000-0000-0000000f5001', 'heartbeat', null, now(), 'delivered'),
  ('00000000-0000-0000-0000-00000f500b04', '00000000-0000-0000-0000-0000000f5001', 'followup', gen_random_uuid(), now(), 'delivered');
insert into public.porty_messages (user_id, run_id, schedule_id, kind, title, body, detail) values
  ('00000000-0000-0000-0000-0000000f5001', '00000000-0000-0000-0000-00000f500b01', '00000000-0000-0000-0000-00000f500a01', 'followup', 'Llamar a Juan', 'Recordatorio', 'Mi CBU 0123456789'),
  ('00000000-0000-0000-0000-0000000f5001', '00000000-0000-0000-0000-00000f500b02', '00000000-0000-0000-0000-00000f500a02', 'followup', 'Resumen', 'Tu semana', null),
  ('00000000-0000-0000-0000-0000000f5001', '00000000-0000-0000-0000-00000f500b03', null, 'heartbeat', 'NVDA', 'Subió 6 %', null),
  -- recordatorio cuya agenda se borró: schedule_id null, no se puede saber de qué era
  ('00000000-0000-0000-0000-0000000f5001', '00000000-0000-0000-0000-00000f500b04', null, 'followup', 'Borrado', 'Nota privada', 'texto del usuario');

do $$
declare n int;
begin
  n := public.agent_eval_collect(50);
  if n <> 2 then raise exception 'tenía que muestrear 2 (recap y heartbeat), muestreó %', n; end if;
  if exists (select 1 from public.porty_eval_samples
              where run_id in ('00000000-0000-0000-0000-00000f500b01', '00000000-0000-0000-0000-00000f500b04')) then
    raise exception 'entró un mensaje de recordatorio a la muestra del juez';
  end if;
  if exists (select 1 from public.porty_eval_samples where answer ilike '%Juan%' or answer ilike '%CBU%' or answer ilike '%privada%') then
    raise exception 'texto del usuario en la muestra';
  end if;
end $$;

-- ── 2. Dreaming y `remember_conversations` ──────────────────────────────────
update public.app_config set value = '{"percent": 100, "users": []}' where key = 'porty_dreaming';
-- A (no recuerda) y B (recuerda) con un episodio reciente; A además con 40 memorias.
insert into public.porty_agent_settings (user_id, remember_conversations) values
  ('00000000-0000-0000-0000-0000000f5002', false);
insert into public.porty_episodes (user_id, conversation_id, started_at, ended_at, turn_count, language, summary) values
  ('00000000-0000-0000-0000-0000000f5002', gen_random_uuid(), now() - interval '1 day', now() - interval '1 day', 3, 'es', 'Charla de A'),
  ('00000000-0000-0000-0000-0000000f5003', gen_random_uuid(), now() - interval '1 day', now() - interval '1 day', 3, 'es', 'Charla de B');
create temp table claimed as select * from public.agent_claim_dream(50, 300, now()) as j;
do $$
declare b jsonb;
begin
  if exists (select 1 from claimed where j ->> 'user_id' = '00000000-0000-0000-0000-0000000f5002') then
    raise exception 'un usuario sin "recordar charlas" es elegible solo por sus episodios';
  end if;
  select j into b from claimed where j ->> 'user_id' = '00000000-0000-0000-0000-0000000f5003';
  if b is null or jsonb_array_length(b -> 'episodes') <> 1 then
    raise exception 'el usuario que sí recuerda tenía que ir con su episodio: %', b;
  end if;
end $$;
-- Elegible por otra señal (40 memorias): va, pero sin episodios.
insert into public.user_memories (user_id, category, content, source)
  select '00000000-0000-0000-0000-0000000f5002', 'other', 'Dato ' || g, 'porty' from generate_series(1, 40) g;
create temp table claimed2 as select * from public.agent_claim_dream(50, 300, now()) as j;
do $$
declare a jsonb;
begin
  select j into a from claimed2 where j ->> 'user_id' = '00000000-0000-0000-0000-0000000f5002';
  if a is null then raise exception 'con 40 memorias tenía que ser elegible'; end if;
  if jsonb_array_length(a -> 'episodes') <> 0 then
    raise exception 'los episodios llegaron al dreaming con remember_conversations = false: %', a -> 'episodes';
  end if;
end $$;

-- ── 3. Tope de muestras consentidas ─────────────────────────────────────────
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000f5004');
do $$
declare e text[]; i int;
begin
  for i in 1..10 loop
    insert into public.porty_eval_samples (source, turn_id, language, question, answer, consent_version, consented_at)
    values ('chat_consented', 'turn-cap-' || lpad(i::text, 4, '0'), 'es', 'q', 'a', 1, now());
  end loop;
  e := pg_temp.err_of($q$insert into public.porty_eval_samples (source, turn_id, language, question, answer, consent_version, consented_at)
                         values ('chat_consented', 'turn-cap-0011', 'es', 'q', 'a', 1, now())$q$);
  if e is null or e[1] <> 'porty_eval_daily_cap' then raise exception 'el insert 11 del día pasó: %', e; end if;
end $$;
reset role;

-- Al juez entran las 5 más nuevas por usuario. Con created_at de hace 2+ días el
-- tope diario no cuenta las filas (se arman por la service role).
delete from public.porty_eval_samples where source = 'chat_consented';
insert into public.porty_eval_samples (user_id, source, turn_id, language, question, answer, consent_version, consented_at, created_at)
  select '00000000-0000-0000-0000-0000000f5004', 'chat_consented', 'turn-old-' || lpad(g::text, 4, '0'), 'es', 'q' || g, 'a', 1, now(),
         now() - interval '2 days' - make_interval(mins => g)
  from generate_series(1, 8) g;
insert into public.porty_eval_samples (user_id, source, turn_id, language, question, answer, consent_version, consented_at, created_at) values
  ('00000000-0000-0000-0000-0000000f5003', 'chat_consented', 'turn-b-0001', 'es', 'qb', 'a', 1, now(), now() - interval '2 days');
do $$
declare p jsonb;
begin
  p := public.agent_eval_pending(50);
  if (select count(*) from jsonb_array_elements(p) x where x ->> 'source' = 'chat_consented') <> 6 then
    raise exception 'tenía que haber 5 del usuario D + 1 del C: %', p;
  end if;
  -- Las que entran son las más nuevas (q1..q5), no las viejas (q6..q8).
  if exists (select 1 from jsonb_array_elements(p) x where x ->> 'question' in ('q6', 'q7', 'q8')) then
    raise exception 'entró una muestra vieja en vez de las 5 más nuevas';
  end if;
  if not exists (select 1 from jsonb_array_elements(p) x where x ->> 'question' = 'q1') then
    raise exception 'faltó la más nueva';
  end if;
end $$;

-- ── 4. dream_undo respeta ediciones posteriores ─────────────────────────────
insert into public.user_memories (id, user_id, category, content, source, created_at, updated_at) values
  ('00000000-0000-0000-0000-00000f500c01', '00000000-0000-0000-0000-0000000f5003', 'goal', 'Meta uno', 'porty', now() - interval '30 days', now() - interval '20 days'),
  ('00000000-0000-0000-0000-00000f500c02', '00000000-0000-0000-0000-0000000f5003', 'goal', 'Meta dos', 'porty', now() - interval '30 days', now() - interval '20 days'),
  ('00000000-0000-0000-0000-00000f500c03', '00000000-0000-0000-0000-0000000f5003', 'life', 'Vive lejos', 'porty', now() - interval '30 days', now() - interval '20 days'),
  ('00000000-0000-0000-0000-00000f500c04', '00000000-0000-0000-0000-0000000f5003', 'life', 'Vive en la ciudad', 'porty', now() - interval '30 days', now() - interval '20 days'),
  ('00000000-0000-0000-0000-00000f500c05', '00000000-0000-0000-0000-0000000f5003', 'other', 'Dato viejo', 'porty', now() - interval '30 days', now() - interval '20 days');
-- Semana fija anterior a la escritura del test: el claim con now() de la
-- sección 2 pudo crear la corrida de este usuario para la semana real.
insert into public.porty_runs (id, user_id, kind, source_id, due_at, status, attempts, locked_until) values
  ('00000000-0000-0000-0000-00000f500d01', '00000000-0000-0000-0000-0000000f5003', 'dream', '00000000-0000-0000-0000-0000000f5003', '2026-11-29T00:00:00Z', 'running', 1, now() + interval '5 minutes');
select public.dream_apply('00000000-0000-0000-0000-0000000f5003', '00000000-0000-0000-0000-00000f500d01',
  '[{"op":"update","id":"00000000-0000-0000-0000-00000f500c01","content":"Meta uno mejor"},
    {"op":"delete","id":"00000000-0000-0000-0000-00000f500c05"},
    {"op":"merge","ids":["00000000-0000-0000-0000-00000f500c03","00000000-0000-0000-0000-00000f500c04"],"content":"Vive en la ciudad, lejos"}]'::jsonb,
  null);

-- El usuario edita después: la memoria 1 (que el dreaming había tocado) y la fusionada.
-- (en una transacción `now()` no avanza: se adelanta `updated_at` con el modo restore)
select set_config('porty.dream_mode', 'restore', true);
update public.user_memories set content = 'Meta uno, mi versión', updated_at = now() + interval '1 hour'
 where id = '00000000-0000-0000-0000-00000f500c01';
update public.user_memories set content = 'Vive en la ciudad, lejos (editada)', updated_at = now() + interval '1 hour'
 where content = 'Vive en la ciudad, lejos';
select set_config('porty.dream_mode', 'off', true);

set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000f5003');
do $$
declare r jsonb;
begin
  r := public.dream_undo('00000000-0000-0000-0000-00000f500d01');
  if (r ->> 'skipped')::int <> 2 then raise exception 'tenía que saltear 2 (la editada y la fusionada editada): %', r; end if;
  if (r ->> 'restored')::int <> 3 then raise exception 'tenía que restaurar 3 (la borrada y las 2 del merge): %', r; end if;
  if (select content from public.user_memories where id = '00000000-0000-0000-0000-00000f500c01') <> 'Meta uno, mi versión' then
    raise exception 'dream_undo pisó la edición del usuario';
  end if;
  if (select content from public.user_memories where id = '00000000-0000-0000-0000-00000f500c05') <> 'Dato viejo' then
    raise exception 'no reinsertó la memoria borrada por el dreaming';
  end if;
  if (select count(*) from public.user_memories where id in ('00000000-0000-0000-0000-00000f500c03', '00000000-0000-0000-0000-00000f500c04')) <> 2
     or not exists (select 1 from public.user_memories where content = 'Vive en la ciudad, lejos (editada)') then
    raise exception 'la fusionada editada por el usuario tenía que quedar, con sus dos originales también';
  end if;
end $$;
reset role;

select 'PORTY_SECURITY_FIXES_DB_TEST_OK' as result;
rollback;
