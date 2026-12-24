-- Test de 20261209102000_porty_dreaming.sql (Porty agente, F6, ola 2):
--   - `agent_claim_dream`: flag, elegibilidad (episodio, feedback o 40 memorias),
--     una corrida por usuario y semana, reintento con lease, limpieza de undo
--   - `dream_apply`: nunca toca `source = 'user'`, tope de 10 ops, ids propios,
--     merge 2-4 de la misma categoría, content <= 280, atómico (todo o nada),
--     estilo intacto con `style_source = 'user'`, undo <= 16 KB
--   - `dream_undo`: deshacer exacto (memorias y estilo), solo corridas propias
--     y dentro de 7 días, una sola vez, todo o nada si no entran las memorias
--   - trigger de estilo (lo que escribe la app queda `user`), permisos de
--     columna (`undo` no legible, `undo_until` sí) y `porty_activity`
--
-- Corre contra una base con las migraciones aplicadas. Si termina, imprime
-- PORTY_DREAMING_DB_TEST_OK.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/porty_dreaming_db_test.sql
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

-- Foto de las memorias de un usuario (para comparar antes y después).
create function pg_temp.mem_snapshot(p_user uuid) returns text language sql as $$
  select coalesce(string_agg(
    m.id::text || '|' || m.category || '|' || m.content || '|' || m.source || '|' ||
    m.created_at::text || '|' || m.updated_at::text, E'\n' order by m.id), '')
  from public.user_memories m where m.user_id = p_user;
$$;

create function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
end;
$$;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000d6001', 'dream-a@test.local'),
  ('00000000-0000-0000-0000-0000000d6002', 'dream-b@test.local'),
  ('00000000-0000-0000-0000-0000000d6003', 'dream-c@test.local'),
  ('00000000-0000-0000-0000-0000000d6004', 'dream-d@test.local');

-- A: seis memorias de Porty y una suya. B: una. C: 40 memorias. D: sin nada.
insert into public.user_memories (id, user_id, category, content, source, created_at, updated_at) values
  ('00000000-0000-0000-0000-00000000a001', '00000000-0000-0000-0000-0000000d6001', 'goal', 'Ahorra 200 USD por mes para la Neo', 'porty', now() - interval '30 days', now() - interval '20 days'),
  ('00000000-0000-0000-0000-00000000a002', '00000000-0000-0000-0000-0000000d6001', 'goal', 'Quiere juntar plata para la Neo', 'porty', now() - interval '29 days', now() - interval '19 days'),
  ('00000000-0000-0000-0000-00000000a003', '00000000-0000-0000-0000-0000000d6001', 'goal', 'Su meta es la Neo', 'porty', now() - interval '28 days', now() - interval '18 days'),
  ('00000000-0000-0000-0000-00000000a004', '00000000-0000-0000-0000-0000000d6001', 'preference', 'Prefiere ETFs de bajo costo', 'porty', now() - interval '27 days', now() - interval '17 days'),
  ('00000000-0000-0000-0000-00000000a005', '00000000-0000-0000-0000-0000000d6001', 'other', 'Antes quería un auto', 'porty', now() - interval '26 days', now() - interval '16 days'),
  ('00000000-0000-0000-0000-00000000a006', '00000000-0000-0000-0000-0000000d6001', 'life', 'Vive en Córdoba', 'user', now() - interval '25 days', now() - interval '15 days'),
  ('00000000-0000-0000-0000-00000000a007', '00000000-0000-0000-0000-0000000d6001', 'preference', 'Le gustan los dividendos', 'porty', now() - interval '24 days', now() - interval '14 days'),
  ('00000000-0000-0000-0000-00000000b001', '00000000-0000-0000-0000-0000000d6002', 'goal', 'Memoria de B', 'porty', now() - interval '10 days', now() - interval '10 days');
insert into public.user_memories (user_id, category, content, source)
  select '00000000-0000-0000-0000-0000000d6003', 'other', 'Dato ' || g, 'porty' from generate_series(1, 40) g;

-- ── Estilo: el trigger ──────────────────────────────────────────────────────
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000d6001');
-- La app intenta falsear la fuente: queda 'user'.
insert into public.porty_agent_settings (user_id, answer_length, style_source, style_updated_at)
  values ('00000000-0000-0000-0000-0000000d6001', 'long', 'dream', '2020-01-01');
do $$
declare s record;
begin
  select * into s from public.porty_agent_settings;
  if s.style_source <> 'user' or s.answer_length <> 'long' or s.style_updated_at < now() - interval '1 minute' then
    raise exception 'el trigger no marcó user: %', s;
  end if;
end $$;
-- Cambiar otra cosa no toca la fuente ni se puede falsear.
update public.porty_agent_settings set heartbeat_enabled = true, style_source = null, style_updated_at = null;
do $$
begin
  if (select style_source from public.porty_agent_settings) <> 'user' or (select style_updated_at from public.porty_agent_settings) is null then
    raise exception 'un update ajeno al estilo cambió la fuente';
  end if;
end $$;
-- Las cuatro en null = "que decida Porty".
update public.porty_agent_settings set answer_length = null, answer_level = null, answer_tone = null, style_notes = null;
do $$
begin
  if (select style_source from public.porty_agent_settings) is not null then
    raise exception 'resetear el estilo tenía que dejar style_source en null';
  end if;
end $$;
reset role;
delete from public.porty_agent_settings where user_id = '00000000-0000-0000-0000-0000000d6001';

-- ── Claim ───────────────────────────────────────────────────────────────────
update public.app_config set value = '{"percent": 0, "users": []}' where key = 'porty_dreaming';
do $$
begin
  if public._porty_dream_cron_on() then raise exception 'cron prendido con el flag apagado'; end if;
  if (select count(*) from public.agent_claim_dream(50, 300, '2026-12-13T07:00:00Z')) <> 0 then
    raise exception 'reclamó con el flag apagado';
  end if;
end $$;

-- C tiene 40 memorias; A solo con feedback reciente; D sin nada; B con episodio viejo.
-- Lo de A va relativo a now(): el ítem mira los últimos 7 días reales, no los de p_now.
update public.app_config set value = '{"percent": 100, "users": []}' where key = 'porty_dreaming';
insert into public.product_events (user_id, name, props, created_at) values
  ('00000000-0000-0000-0000-0000000d6001', 'assistant_feedback', '{"turn_id":"t1","rating":"not_it","reason":"too_long"}', now() - interval '3 hours'),
  ('00000000-0000-0000-0000-0000000d6001', 'assistant_feedback', '{"turn_id":"t2","rating":"not_it","reason":"too_long"}', now() - interval '2 hours'),
  ('00000000-0000-0000-0000-0000000d6001', 'assistant_feedback', '{"turn_id":"t3","rating":"useful"}', now() - interval '1 hour'),
  ('00000000-0000-0000-0000-0000000d6002', 'assistant_feedback', '{"turn_id":"t9","rating":"useful"}', '2026-11-01T10:00:00Z');
insert into public.porty_episodes (user_id, conversation_id, started_at, ended_at, turn_count, language, summary) values
  ('00000000-0000-0000-0000-0000000d6001', gen_random_uuid(), now() - interval '1 hour', now() - interval '55 minutes', 4, 'es', 'Habló de su meta para la Neo.'),
  ('00000000-0000-0000-0000-0000000d6002', gen_random_uuid(), '2026-11-02T10:00:00Z', '2026-11-02T10:05:00Z', 4, 'es', 'Charla vieja.');

create temp table claimed as select * from public.agent_claim_dream(50, 300, '2026-12-13T07:00:00Z') as j;
do $$
declare a jsonb; n int;
begin
  select count(*) into n from claimed;
  if n <> 2 then raise exception 'tenía que reclamar a A (feedback y episodio) y C (40 memorias), reclamó %', n; end if;
  if exists (select 1 from claimed where j ->> 'user_id' in ('00000000-0000-0000-0000-0000000d6002', '00000000-0000-0000-0000-0000000d6004')) then
    raise exception 'reclamó a un usuario sin señal';
  end if;
  select j into a from claimed where j ->> 'user_id' = '00000000-0000-0000-0000-0000000d6001';
  if a ->> 'kind' <> 'dream' or (a ->> 'attempt')::int <> 1 or jsonb_array_length(a -> 'memories') <> 7
     or jsonb_array_length(a -> 'episodes') <> 1 or (a -> 'feedback' ->> 'not_it')::int <> 2
     or (a -> 'feedback' ->> 'useful')::int <> 1 or a -> 'feedback' -> 'reasons' <> '{"too_long": 2}'
     or (a ->> 'spent_usd')::numeric <> 0 then
    raise exception 'ítem de A mal armado: %', a;
  end if;
  if not exists (select 1 from jsonb_array_elements(a -> 'memories') m
                  where m ->> 'source' = 'user' and m ->> 'content' = 'Vive en Córdoba') then
    raise exception 'las memorias del usuario tienen que ir con source (para que el runner no las toque)';
  end if;
  -- La clave de la semana es el domingo 00:00 UTC.
  if (select due_at from public.porty_runs where id = (a ->> 'run_id')::uuid) <> '2026-12-13T00:00:00Z' then
    raise exception 'due_at de la semana mal';
  end if;
end $$;
-- Idempotente: no vuelve a reclamar en la misma semana ni dentro del lease.
do $$
begin
  if (select count(*) from public.agent_claim_dream(50, 300, '2026-12-13T07:01:00Z')) <> 0 then
    raise exception 'reclamó dos veces la misma corrida';
  end if;
  -- Lease vencido: reintento (intento 2).
  if (select count(*) from public.agent_claim_dream(50, 300, '2026-12-13T07:30:00Z') j where (j ->> 'attempt')::int = 2) <> 2 then
    raise exception 'no reintentó las corridas con lease vencido';
  end if;
  -- Semana siguiente: corrida nueva.
  if (select count(*) from public.agent_claim_dream(50, 300, '2026-12-20T07:00:00Z') j where (j ->> 'attempt')::int = 1) < 1 then
    raise exception 'la semana siguiente no reclamó';
  end if;
end $$;
-- Tope de tanda.
delete from public.porty_runs where kind = 'dream';
do $$
begin
  if (select count(*) from public.agent_claim_dream(1, 300, '2026-12-13T07:00:00Z')) <> 1 then
    raise exception 'p_limit no se respetó';
  end if;
end $$;
delete from public.porty_runs where kind = 'dream';

-- Cierre sin cambios.
do $$
declare r uuid;
begin
  select (j ->> 'run_id')::uuid into r from public.agent_claim_dream(1, 300, '2026-12-13T07:00:00Z') j;
  perform public.agent_dream_finish(r, 'skipped', 'budget', '{"memories": 7}');
  if (select status || '/' || reason from public.porty_runs where id = r) <> 'skipped/budget' then
    raise exception 'agent_dream_finish no cerró';
  end if;
  if (select count(*) from public.agent_claim_dream(50, 300, '2026-12-13T07:30:00Z') j where (j ->> 'run_id')::uuid = r) <> 0 then
    raise exception 'una corrida cerrada se reintentó';
  end if;
end $$;
delete from public.porty_runs where kind = 'dream';

-- ── dream_apply: validaciones (nada se aplica) ──────────────────────────────
insert into public.porty_runs (id, user_id, kind, source_id, due_at, status, attempts, locked_until) values
  ('00000000-0000-0000-0000-00000000c001', '00000000-0000-0000-0000-0000000d6001', 'dream', '00000000-0000-0000-0000-0000000d6001', '2026-12-13T00:00:00Z', 'running', 1, now() + interval '5 minutes'),
  ('00000000-0000-0000-0000-00000000c002', '00000000-0000-0000-0000-0000000d6002', 'dream', '00000000-0000-0000-0000-0000000d6002', '2026-12-13T00:00:00Z', 'running', 1, now() + interval '5 minutes');

do $$
declare
  before_a text := pg_temp.mem_snapshot('00000000-0000-0000-0000-0000000d6001');
  before_b text := pg_temp.mem_snapshot('00000000-0000-0000-0000-0000000d6002');
  e text[];
  run constant text := '00000000-0000-0000-0000-00000000c001';
  usr constant text := '00000000-0000-0000-0000-0000000d6001';
  m1 constant text := '00000000-0000-0000-0000-00000000a001';
  m2 constant text := '00000000-0000-0000-0000-00000000a002';
  m3 constant text := '00000000-0000-0000-0000-00000000a003';
  m4 constant text := '00000000-0000-0000-0000-00000000a004';
  m5 constant text := '00000000-0000-0000-0000-00000000a005';
  m6 constant text := '00000000-0000-0000-0000-00000000a006';
  mb constant text := '00000000-0000-0000-0000-00000000b001';
  ops jsonb;
  i int;
  c record;
begin
  for c in select * from (values
    ('memoria del usuario (update)', format('[{"op":"update","id":"%s","content":"x"}]', m6), 'invalid_op'),
    ('memoria del usuario (delete)', format('[{"op":"delete","id":"%s"}]', m6), 'invalid_op'),
    ('memoria del usuario dentro de un merge', format('[{"op":"merge","ids":["%s","%s"],"content":"x"}]', m1, m6), 'invalid_op'),
    ('id de otro usuario', format('[{"op":"delete","id":"%s"}]', mb), 'invalid_op'),
    ('id inexistente', '[{"op":"delete","id":"00000000-0000-0000-0000-00000000ffff"}]', 'invalid_op'),
    ('id que no es uuid', '[{"op":"delete","id":"m3"}]', 'invalid_op'),
    ('op desconocida', format('[{"op":"drop","id":"%s"}]', m1), 'invalid_op'),
    ('merge de uno', format('[{"op":"merge","ids":["%s"],"content":"x"}]', m1), 'invalid_merge'),
    ('merge de cinco', format('[{"op":"merge","ids":["%s","%s","%s","%s","%s"],"content":"x"}]', m1, m2, m3, m4, m5), 'invalid_merge'),
    ('merge de categorías distintas', format('[{"op":"merge","ids":["%s","%s"],"content":"x"}]', m1, m4), 'invalid_merge'),
    ('merge con ids repetidos', format('[{"op":"merge","ids":["%s","%s"],"content":"x"}]', m1, m1), 'invalid_op'),
    ('mismo id en dos ops', format('[{"op":"delete","id":"%s"},{"op":"update","id":"%s","content":"x"}]', m5, m5), 'invalid_op'),
    ('content de 281', format('[{"op":"update","id":"%s","content":"%s"}]', m5, repeat('a', 281)), 'invalid_content'),
    ('content vacío', format('[{"op":"update","id":"%s","content":"   "}]', m5), 'invalid_content'),
    ('merge sin content', format('[{"op":"merge","ids":["%s","%s"]}]', m1, m2), 'invalid_content'),
    ('no es una lista', '{"op":"delete"}', 'invalid_ops'),
    ('una buena y una mala: no se aplica ninguna', format('[{"op":"delete","id":"%s"},{"op":"delete","id":"%s"}]', m5, m6), 'invalid_op')
  ) as t(label, ops, expected) loop
    e := pg_temp.err_of(format('select public.dream_apply(%L, %L, %L::jsonb, null)', usr, run, c.ops));
    if e is null or e[1] <> c.expected then
      raise exception 'caso "%": esperaba %, dio %', c.label, c.expected, e;
    end if;
  end loop;

  -- Más de 10 operaciones.
  select jsonb_agg(jsonb_build_object('op', 'delete', 'id', m1)) into ops from generate_series(1, 11);
  e := pg_temp.err_of(format('select public.dream_apply(%L, %L, %L::jsonb, null)', usr, run, ops));
  if e is null or e[1] <> 'too_many_ops' then raise exception 'tope de ops: %', e; end if;

  -- Estilo inválido.
  e := pg_temp.err_of(format('select public.dream_apply(%L, %L, ''[]'', %L::jsonb)', usr, run, '{"length":"enorme"}'));
  if e is null or e[1] <> 'invalid_style' then raise exception 'estilo inválido: %', e; end if;
  e := pg_temp.err_of(format('select public.dream_apply(%L, %L, ''[]'', %L::jsonb)', usr, run, json_build_object('notes', repeat('n', 141))));
  if e is null or e[1] <> 'invalid_style' then raise exception 'notas largas: %', e; end if;

  -- Corrida de otro usuario, inexistente o de otro tipo.
  e := pg_temp.err_of(format('select public.dream_apply(%L, %L, ''[]'', null)', '00000000-0000-0000-0000-0000000d6002', run));
  if e is null or e[1] <> 'run_not_found' then raise exception 'corrida de otro usuario: %', e; end if;
  e := pg_temp.err_of(format('select public.dream_apply(%L, %L, ''[]'', null)', usr, gen_random_uuid()));
  if e is null or e[1] <> 'run_not_found' then raise exception 'corrida inexistente: %', e; end if;

  if pg_temp.mem_snapshot(usr::uuid) <> before_a or pg_temp.mem_snapshot('00000000-0000-0000-0000-0000000d6002') <> before_b then
    raise exception 'una validación fallida dejó cambios';
  end if;
  if (select status from public.porty_runs where id = run::uuid) <> 'running' then
    raise exception 'una validación fallida cerró la corrida';
  end if;
end $$;

-- Permisos: solo la service role aplica; la app no.
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000d6001');
do $$
declare e text[];
begin
  e := pg_temp.err_of($q$select public.dream_apply('00000000-0000-0000-0000-0000000d6001', '00000000-0000-0000-0000-00000000c001', '[]', null)$q$);
  if e is null or e[2] <> '42501' then raise exception 'authenticated llamó dream_apply: %', e; end if;
  e := pg_temp.err_of($q$select * from public.agent_claim_dream(1)$q$);
  if e is null or e[2] <> '42501' then raise exception 'authenticated llamó agent_claim_dream: %', e; end if;
  e := pg_temp.err_of($q$select public.agent_dream_finish('00000000-0000-0000-0000-00000000c001', 'silent')$q$);
  if e is null or e[2] <> '42501' then raise exception 'authenticated llamó agent_dream_finish: %', e; end if;
  e := pg_temp.err_of($q$select undo from public.porty_runs$q$);
  if e is null or e[2] <> '42501' then raise exception 'authenticated leyó undo: %', e; end if;
  e := pg_temp.err_of($q$select undo_until from public.porty_runs$q$);
  if e is not null then raise exception 'authenticated no pudo leer undo_until: %', e; end if;
end $$;
reset role;
set local role anon;
do $$
declare e text[];
begin
  e := pg_temp.err_of($q$select public.dream_undo('00000000-0000-0000-0000-00000000c001')$q$);
  if e is null or e[2] <> '42501' then raise exception 'anon llamó dream_undo: %', e; end if;
end $$;
reset role;

-- ── dream_apply: caso feliz ─────────────────────────────────────────────────
create temp table snap as select
  pg_temp.mem_snapshot('00000000-0000-0000-0000-0000000d6001') as a,
  pg_temp.mem_snapshot('00000000-0000-0000-0000-0000000d6002') as b;

do $$
declare r jsonb; u jsonb; s record; n_before int; n_after int;
begin
  select count(*) into n_before from public.user_memories where user_id = '00000000-0000-0000-0000-0000000d6001';
  r := public.dream_apply('00000000-0000-0000-0000-0000000d6001', '00000000-0000-0000-0000-00000000c001', jsonb_build_array(
    jsonb_build_object('op', 'merge', 'ids', jsonb_build_array('00000000-0000-0000-0000-00000000a001', '00000000-0000-0000-0000-00000000a002', '00000000-0000-0000-0000-00000000a003'),
                       'content', 'Ahorra 200 USD por mes para la Neo'),
    jsonb_build_object('op', 'update', 'id', '00000000-0000-0000-0000-00000000a004', 'content', 'Prefiere ETFs baratos'),
    jsonb_build_object('op', 'delete', 'id', '00000000-0000-0000-0000-00000000a005', 'why', 'stale')),
    '{"length":"short","level":"basic","tone":null,"notes":"Pide ejemplos con su cartera"}');
  if r <> '{"status":"done","applied":3,"merged":1,"merged_from":3,"updated":1,"deleted":1,"style_changed":true}'::jsonb then
    raise exception 'resultado de dream_apply: %', r;
  end if;
  select count(*) into n_after from public.user_memories where user_id = '00000000-0000-0000-0000-0000000d6001';
  if n_after <> n_before - 3 then raise exception 'memorias: % -> %', n_before, n_after; end if;
  -- Las memorias del usuario y de otros siguen igual.
  if (select content from public.user_memories where id = '00000000-0000-0000-0000-00000000a006') <> 'Vive en Córdoba'
     or pg_temp.mem_snapshot('00000000-0000-0000-0000-0000000d6002') <> (select b from snap) then
    raise exception 'tocó memorias que no debía';
  end if;
  if exists (select 1 from public.user_memories where id in ('00000000-0000-0000-0000-00000000a001', '00000000-0000-0000-0000-00000000a002', '00000000-0000-0000-0000-00000000a003', '00000000-0000-0000-0000-00000000a005')) then
    raise exception 'quedaron memorias que debían irse';
  end if;
  if not exists (select 1 from public.user_memories where user_id = '00000000-0000-0000-0000-0000000d6001'
                   and content = 'Ahorra 200 USD por mes para la Neo' and category = 'goal' and source = 'porty') then
    raise exception 'no se creó el merge';
  end if;
  if (select content from public.user_memories where id = '00000000-0000-0000-0000-00000000a004') <> 'Prefiere ETFs baratos' then
    raise exception 'no se actualizó';
  end if;
  select * into s from public.porty_agent_settings where user_id = '00000000-0000-0000-0000-0000000d6001';
  if s.answer_length <> 'short' or s.answer_level <> 'basic' or s.answer_tone is not null
     or s.style_notes <> 'Pide ejemplos con su cartera' or s.style_source <> 'dream' or s.style_updated_at is null then
    raise exception 'estilo mal: %', s;
  end if;
  select * into s from public.porty_runs where id = '00000000-0000-0000-0000-00000000c001';
  if s.status <> 'done' or s.reason is not null or s.finished_at is null or s.locked_until is not null
     or s.undo is null or pg_column_size(s.undo) > 16384
     or s.undo_until < now() + interval '6 days 23 hours' or s.undo_until > now() + interval '7 days 1 hour'
     or s.looked_at <> '{"memories": 7, "ops": 3, "merged": 1, "merged_from": 3, "updated": 1, "deleted": 1, "style_changed": true}' then
    raise exception 'corrida mal cerrada: %', s;
  end if;
  u := s.undo;
  if jsonb_array_length(u -> 'memories') <> 5 or jsonb_array_length(u -> 'created') <> 1 then
    raise exception 'imagen previa mal: %', u;
  end if;
  -- Cerrada: no se aplica dos veces.
  if (pg_temp.err_of($q$select public.dream_apply('00000000-0000-0000-0000-0000000d6001', '00000000-0000-0000-0000-00000000c001', '[]', null)$q$))[1] <> 'run_not_open' then
    raise exception 'se pudo aplicar una corrida cerrada';
  end if;
end $$;

-- ── porty_activity ──────────────────────────────────────────────────────────
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000d6001');
do $$
declare r record;
begin
  select * into r from public.porty_activity where id = '00000000-0000-0000-0000-00000000c001';
  if r.kind <> 'dream' or r.label_key <> 'activity_run_dream' or r.status <> 'done' or r.undoable is not true
     or r.undo_until is null or r.label_args <> '{"merged_from": 3, "updated": 1, "deleted": 1, "style_changed": true}' then
    raise exception 'dream en porty_activity mal: %', r;
  end if;
  if (select count(*) from public.porty_runs where kind = 'dream' and undo_until is not null) <> 1 then
    raise exception 'la app tiene que poder leer undo_until';
  end if;
end $$;
reset role;

-- ── dream_undo: ajenos, sin sesión, inexistentes ────────────────────────────
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000d6002');
do $$
declare e text[];
begin
  e := pg_temp.err_of($q$select public.dream_undo('00000000-0000-0000-0000-00000000c001')$q$);
  if e is null or e[1] <> 'porty_dream_not_undoable' or e[2] <> 'P0001' then raise exception 'B deshizo la corrida de A: %', e; end if;
  e := pg_temp.err_of($q$select public.dream_undo(gen_random_uuid())$q$);
  if e is null or e[1] <> 'porty_dream_not_undoable' then raise exception 'corrida inexistente: %', e; end if;
end $$;
reset role;
do $$
declare e text[];
begin
  if pg_temp.mem_snapshot('00000000-0000-0000-0000-0000000d6001') = (select a from snap) then
    raise exception 'el intento ajeno restauró memorias (o el apply no cambió nada)';
  end if;
end $$;
set local role authenticated;
select set_config('request.jwt.claims', '{}', true);
do $$
declare e text[];
begin
  e := pg_temp.err_of($q$select public.dream_undo('00000000-0000-0000-0000-00000000c001')$q$);
  if e is null or e[1] <> 'unauthorized' then raise exception 'sin sesión: %', e; end if;
end $$;
reset role;

-- ── dream_undo: el usuario edita el estilo y agrega una memoria, y deshace ──
-- (el estilo editado a mano se respeta; las memorias vuelven exactas)
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000d6001');
update public.porty_agent_settings set answer_tone = 'neutral';
insert into public.user_memories (user_id, category, content, source) values ('00000000-0000-0000-0000-0000000d6001', 'other', 'Memoria nueva', 'user');
select public.dream_undo('00000000-0000-0000-0000-00000000c001');
reset role;
do $$
declare s record; r record;
begin
  -- Memorias: las de antes, exactas (contenido, categoría, source, created_at y updated_at), más la nueva.
  if pg_temp.mem_snapshot('00000000-0000-0000-0000-0000000d6001') <>
     (select string_agg(x, E'\n' order by x) from (
        select unnest(string_to_array((select a from snap), E'\n')) x
        union all
        select m.id::text || '|' || m.category || '|' || m.content || '|' || m.source || '|' || m.created_at::text || '|' || m.updated_at::text
          from public.user_memories m where m.content = 'Memoria nueva') q) then
    raise exception 'el deshacer no devolvió las memorias exactas';
  end if;
  if (select count(*) from public.user_memories where content = 'Ahorra 200 USD por mes para la Neo') <> 1 then
    raise exception 'quedó la memoria del merge';
  end if;
  -- Estilo: lo editó el usuario después, se respeta.
  select * into s from public.porty_agent_settings where user_id = '00000000-0000-0000-0000-0000000d6001';
  if s.answer_tone <> 'neutral' or s.style_source <> 'user' or s.answer_length <> 'short' then
    raise exception 'el deshacer pisó el estilo del usuario: %', s;
  end if;
  select * into r from public.porty_runs where id = '00000000-0000-0000-0000-00000000c001';
  if r.undo is not null or r.undo_until is not null or r.reason <> 'undone' or r.status <> 'done'
     or r.outcome ->> 'undone_at' is null then
    raise exception 'corrida deshecha mal marcada: %', r;
  end if;
  if (select undoable from public.porty_activity where id = '00000000-0000-0000-0000-00000000c001') is not false then
    raise exception 'sigue deshacible';
  end if;
end $$;
-- Una sola vez.
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000d6001');
do $$
declare e text[];
begin
  e := pg_temp.err_of($q$select public.dream_undo('00000000-0000-0000-0000-00000000c001')$q$);
  if e is null or e[1] <> 'porty_dream_not_undoable' then raise exception 'se deshizo dos veces: %', e; end if;
end $$;
reset role;

-- ── Undo exacto de memorias Y estilo (sin ediciones en el medio) ─────────────
delete from public.user_memories where content = 'Memoria nueva';
delete from public.porty_agent_settings where user_id = '00000000-0000-0000-0000-0000000d6001';
-- Partimos de la foto original (A ya la recuperó con el undo anterior).
do $$
begin
  if pg_temp.mem_snapshot('00000000-0000-0000-0000-0000000d6001') <> (select a from snap) then
    raise exception 'la base de partida no coincide con la foto original';
  end if;
end $$;
insert into public.porty_agent_settings (user_id) values ('00000000-0000-0000-0000-0000000d6001');
insert into public.porty_runs (id, user_id, kind, source_id, due_at, status, attempts, locked_until) values
  ('00000000-0000-0000-0000-00000000c003', '00000000-0000-0000-0000-0000000d6001', 'dream', '00000000-0000-0000-0000-0000000d6001', '2026-12-20T00:00:00Z', 'running', 1, now() + interval '5 minutes');
do $$
declare r jsonb; s0 record; s1 record;
begin
  select * into s0 from public.porty_agent_settings where user_id = '00000000-0000-0000-0000-0000000d6001';
  r := public.dream_apply('00000000-0000-0000-0000-0000000d6001', '00000000-0000-0000-0000-00000000c003', jsonb_build_array(
    jsonb_build_object('op', 'merge', 'ids', jsonb_build_array('00000000-0000-0000-0000-00000000a001', '00000000-0000-0000-0000-00000000a002'), 'content', 'Ahorra para la Neo'),
    jsonb_build_object('op', 'update', 'id', '00000000-0000-0000-0000-00000000a004', 'content', 'Prefiere ETFs'),
    jsonb_build_object('op', 'delete', 'id', '00000000-0000-0000-0000-00000000a007')),
    '{"tone":"casual"}');
  if (r ->> 'applied')::int <> 3 or (r ->> 'style_changed')::boolean is not true then raise exception 'apply: %', r; end if;
  if pg_temp.mem_snapshot('00000000-0000-0000-0000-0000000d6001') = (select a from snap) then raise exception 'no cambió nada'; end if;
  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000d6001","role":"authenticated"}', true);
  perform public.dream_undo('00000000-0000-0000-0000-00000000c003');
  if pg_temp.mem_snapshot('00000000-0000-0000-0000-0000000d6001') <> (select a from snap) then
    raise exception 'undo no exacto';
  end if;
  select * into s1 from public.porty_agent_settings where user_id = '00000000-0000-0000-0000-0000000d6001';
  if s1.answer_tone is not null or s1.style_source is not null or s1.style_updated_at is not null then
    raise exception 'el estilo no volvió: %', s1;
  end if;
end $$;

-- ── Estilo fijado por el usuario: el dreaming no lo toca ────────────────────
insert into public.porty_runs (id, user_id, kind, source_id, due_at, status, attempts, locked_until) values
  ('00000000-0000-0000-0000-00000000c004', '00000000-0000-0000-0000-0000000d6001', 'dream', '00000000-0000-0000-0000-0000000d6001', '2026-12-27T00:00:00Z', 'running', 1, now() + interval '5 minutes');
update public.porty_agent_settings set answer_length = 'long'
  where user_id = '00000000-0000-0000-0000-0000000d6001';  -- como service_role/postgres: el trigger también lo marca user
do $$
declare r jsonb;
begin
  if (select style_source from public.porty_agent_settings where user_id = '00000000-0000-0000-0000-0000000d6001') <> 'user' then
    raise exception 'el trigger no marcó user';
  end if;
  r := public.dream_apply('00000000-0000-0000-0000-0000000d6001', '00000000-0000-0000-0000-00000000c004', '[]',
    '{"length":"short","level":"advanced","tone":"casual","notes":"x"}');
  if r ->> 'status' <> 'silent' or (r ->> 'style_changed')::boolean then raise exception 'tocó un estilo fijado por el usuario: %', r; end if;
  if (select answer_length from public.porty_agent_settings where user_id = '00000000-0000-0000-0000-0000000d6001') <> 'long' then
    raise exception 'cambió answer_length';
  end if;
  if (select status || '/' || reason || '/' || (undo is null)::text from public.porty_runs where id = '00000000-0000-0000-0000-00000000c004') <> 'silent/no_signal/true' then
    raise exception 'una corrida sin cambios tiene que quedar silent sin undo';
  end if;
end $$;

-- ── Ventana de 7 días ───────────────────────────────────────────────────────
insert into public.porty_runs (id, user_id, kind, source_id, due_at, status, attempts, locked_until) values
  ('00000000-0000-0000-0000-00000000c005', '00000000-0000-0000-0000-0000000d6001', 'dream', '00000000-0000-0000-0000-0000000d6001', '2027-01-03T00:00:00Z', 'running', 1, now() + interval '5 minutes');
do $$
begin
  perform public.dream_apply('00000000-0000-0000-0000-0000000d6001', '00000000-0000-0000-0000-00000000c005',
    '[{"op":"delete","id":"00000000-0000-0000-0000-00000000a005"}]', null);
  update public.porty_runs set undo_until = now() - interval '1 minute' where id = '00000000-0000-0000-0000-00000000c005';
end $$;
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000d6001');
do $$
declare e text[];
begin
  e := pg_temp.err_of($q$select public.dream_undo('00000000-0000-0000-0000-00000000c005')$q$);
  if e is null or e[1] <> 'porty_dream_not_undoable' then raise exception 'se deshizo fuera de ventana: %', e; end if;
  if (select undoable from public.porty_activity where id = '00000000-0000-0000-0000-00000000c005') is not false then
    raise exception 'figura deshacible fuera de ventana';
  end if;
end $$;
reset role;
-- La imagen previa (texto de memorias) se borra al pasar la ventana (la limpia el próximo claim).
do $$
begin
  perform count(*) from public.agent_claim_dream(1, 300, now());
  if (select undo from public.porty_runs where id = '00000000-0000-0000-0000-00000000c005') is not null then
    raise exception 'el claim no limpió el undo vencido';
  end if;
end $$;

-- ── Deshacer todo o nada si no entran las memorias (tope de 60) ──────────────
insert into public.porty_runs (id, user_id, kind, source_id, due_at, status, attempts, locked_until) values
  ('00000000-0000-0000-0000-00000000c006', '00000000-0000-0000-0000-0000000d6001', 'dream', '00000000-0000-0000-0000-0000000d6001', '2027-01-10T00:00:00Z', 'running', 1, now() + interval '5 minutes');
do $$
declare e text[]; n int; snap2 text;
begin
  perform public.dream_apply('00000000-0000-0000-0000-0000000d6001', '00000000-0000-0000-0000-00000000c006',
    '[{"op":"delete","id":"00000000-0000-0000-0000-00000000a007"}]', null);
  -- El usuario llena hasta 60.
  select count(*) into n from public.user_memories where user_id = '00000000-0000-0000-0000-0000000d6001';
  insert into public.user_memories (user_id, category, content, source)
    select '00000000-0000-0000-0000-0000000d6001', 'other', 'Relleno ' || g, 'user' from generate_series(1, 60 - n) g;
  snap2 := pg_temp.mem_snapshot('00000000-0000-0000-0000-0000000d6001');
  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000d6001","role":"authenticated"}', true);
  e := pg_temp.err_of($q$select public.dream_undo('00000000-0000-0000-0000-00000000c006')$q$);
  if e is null or e[1] <> 'user_memory_limit_reached' then raise exception 'esperaba el tope de memorias: %', e; end if;
  if pg_temp.mem_snapshot('00000000-0000-0000-0000-0000000d6001') <> snap2 then raise exception 'un undo fallido dejó cambios'; end if;
  if (select undo_until from public.porty_runs where id = '00000000-0000-0000-0000-00000000c006') is null then
    raise exception 'un undo fallido consumió la ventana';
  end if;
end $$;

-- ── Imagen previa demasiado grande ──────────────────────────────────────────
delete from public.user_memories where user_id = '00000000-0000-0000-0000-0000000d6003';
insert into public.user_memories (id, user_id, category, content, source)
  select ('00000000-0000-0000-0000-0000000f' || lpad(g::text, 4, '0'))::uuid, '00000000-0000-0000-0000-0000000d6003', 'other', repeat('x', 275) || lpad(g::text, 3, '0'), 'porty'
  from generate_series(1, 40) g;
-- Semana fija anterior a la escritura del test: el claim con now() de arriba ya
-- pudo crear la corrida de C para la semana real (desde el 13/12 chocaba).
insert into public.porty_runs (id, user_id, kind, source_id, due_at, status, attempts, locked_until) values
  ('00000000-0000-0000-0000-00000000c007', '00000000-0000-0000-0000-0000000d6003', 'dream', '00000000-0000-0000-0000-0000000d6003', '2026-11-29T00:00:00Z', 'running', 1, now() + interval '5 minutes');
do $$
declare ops jsonb := '[]'; k int; e text[];
begin
  for k in 0..9 loop
    ops := ops || jsonb_build_array(jsonb_build_object('op', 'merge', 'content', 'Resumen', 'ids',
      (select jsonb_agg(('00000000-0000-0000-0000-0000000f' || lpad((k * 4 + j)::text, 4, '0'))) from generate_series(1, 4) j)));
  end loop;
  e := pg_temp.err_of(format('select public.dream_apply(%L, %L, %L::jsonb, null)', '00000000-0000-0000-0000-0000000d6003', '00000000-0000-0000-0000-00000000c007', ops));
  if e is null or e[1] <> 'undo_too_large' then raise exception 'esperaba undo_too_large: %', e; end if;
  if (select count(*) from public.user_memories where user_id = '00000000-0000-0000-0000-0000000d6003') <> 40 then
    raise exception 'un undo demasiado grande dejó cambios';
  end if;
  -- Con menos operaciones entra y el check de 16 KB de la columna se cumple.
  perform public.dream_apply('00000000-0000-0000-0000-0000000d6003', '00000000-0000-0000-0000-00000000c007', (select jsonb_agg(v) from (select value v from jsonb_array_elements(ops) limit 6) q), null);
  if (select pg_column_size(undo) from public.porty_runs where id = '00000000-0000-0000-0000-00000000c007') > 16384 then
    raise exception 'undo pasa los 16 KB';
  end if;
end $$;

-- ── Dos dreamings seguidos: deshacer el viejo no pisa el estilo del nuevo ────
insert into public.porty_runs (id, user_id, kind, source_id, due_at, status, attempts, locked_until) values
  ('00000000-0000-0000-0000-00000000c008', '00000000-0000-0000-0000-0000000d6004', 'dream', '00000000-0000-0000-0000-0000000d6004', '2026-12-13T00:00:00Z', 'running', 1, now() + interval '5 minutes'),
  ('00000000-0000-0000-0000-00000000c009', '00000000-0000-0000-0000-0000000d6004', 'dream', '00000000-0000-0000-0000-0000000d6004', '2026-12-20T00:00:00Z', 'running', 1, now() + interval '5 minutes');
do $$
begin
  perform public.dream_apply('00000000-0000-0000-0000-0000000d6004', '00000000-0000-0000-0000-00000000c008', '[]', '{"length":"short"}');
  perform public.dream_apply('00000000-0000-0000-0000-0000000d6004', '00000000-0000-0000-0000-00000000c009', '[]', '{"length":"long"}');
  -- En producción cada apply es su propia transacción (otro `now()`): se simula
  -- atrasando la marca del primero.
  update public.porty_runs set undo = jsonb_set(undo, '{style,applied_at}', to_jsonb(now() - interval '1 day'))
   where id = '00000000-0000-0000-0000-00000000c008';
  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000d6004","role":"authenticated"}', true);
  perform public.dream_undo('00000000-0000-0000-0000-00000000c008');
  if (select answer_length from public.porty_agent_settings where user_id = '00000000-0000-0000-0000-0000000d6004') is distinct from 'long' then
    raise exception 'deshacer el dreaming viejo pisó el estilo del nuevo';
  end if;
end $$;

select 'PORTY_DREAMING_DB_TEST_OK' as result;
rollback;
