-- Test de 20261209100300_porty_episodes.sql (Porty agente, F1): tabla
-- porty_episodes (checks, RLS, permisos), RPCs de la service role
-- (porty_episode_gate / _previous / _save), RPCs del dueño
-- (porty_episode_dismiss_loop, porty_episodes_clear), retención (180 días y
-- 50 por usuario) y cascade al borrar la cuenta.
--
-- Corre contra una base con las migraciones aplicadas (supabase start, o un
-- Postgres con los stubs de auth/vault/roles). Si termina, imprime
-- PORTY_EPISODES_DB_TEST_OK.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/porty_episodes_db_test.sql
--
-- Todo corre dentro de una transacción que se deshace al final.

begin;

-- Este test parte de los interruptores apagados (20261225100000 los prende).
update public.app_config set value = jsonb_set(value, '{percent}', '0')
 where key = 'daily_brief' or key like 'porty\_%';

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000e9101', 'ep-a@test.local'),
  ('00000000-0000-0000-0000-0000000e9102', 'ep-b@test.local');

-- ── Estructura y permisos ───────────────────────────────────────────────────

do $$
begin
  if not (select relrowsecurity from pg_class where oid = 'public.porty_episodes'::regclass) then
    raise exception 'porty_episodes sin RLS';
  end if;
  -- La app lee y borra; nunca inserta ni edita (el resumen pasa por el filtro del servidor).
  if has_table_privilege('authenticated', 'public.porty_episodes', 'insert')
     or has_table_privilege('authenticated', 'public.porty_episodes', 'update')
     or has_table_privilege('anon', 'public.porty_episodes', 'select')
     or has_table_privilege('anon', 'public.porty_episodes', 'delete') then
    raise exception 'permisos de porty_episodes demasiado amplios';
  end if;
  if not has_table_privilege('authenticated', 'public.porty_episodes', 'select')
     or not has_table_privilege('authenticated', 'public.porty_episodes', 'delete') then
    raise exception 'el dueño tiene que poder leer y borrar';
  end if;
  -- RPCs internas: solo service_role.
  if has_function_privilege('anon', 'public.porty_episode_gate(uuid, uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.porty_episode_gate(uuid, uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.porty_episode_previous(uuid, uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.porty_episode_save(uuid, jsonb)', 'execute')
     or has_function_privilege('authenticated', 'public.porty_episodes_purge()', 'execute')
     or has_function_privilege('anon', 'public.porty_episodes_purge()', 'execute') then
    raise exception 'RPC interna ejecutable por quien no debe';
  end if;
  if not has_function_privilege('service_role', 'public.porty_episode_gate(uuid, uuid)', 'execute')
     or not has_function_privilege('service_role', 'public.porty_episode_previous(uuid, uuid)', 'execute')
     or not has_function_privilege('service_role', 'public.porty_episode_save(uuid, jsonb)', 'execute')
     or not has_function_privilege('service_role', 'public.porty_episodes_purge()', 'execute') then
    raise exception 'service_role no puede ejecutar las RPCs del backend';
  end if;
  -- RPCs del dueño: authenticated sí, anon no.
  if not has_function_privilege('authenticated', 'public.porty_episode_dismiss_loop(uuid, text)', 'execute')
     or not has_function_privilege('authenticated', 'public.porty_episodes_clear()', 'execute')
     or has_function_privilege('anon', 'public.porty_episode_dismiss_loop(uuid, text)', 'execute')
     or has_function_privilege('anon', 'public.porty_episodes_clear()', 'execute') then
    raise exception 'permisos de las RPCs del dueño incorrectos';
  end if;
end $$;

-- ── Checks de la tabla ──────────────────────────────────────────────────────

do $$
declare
  u uuid := '00000000-0000-0000-0000-0000000e9101';
  v_ok boolean;
  base jsonb := jsonb_build_object(
    'conversation_id', gen_random_uuid(), 'started_at', now(), 'ended_at', now(),
    'turn_count', 3, 'language', 'es', 'summary', 'Resumen', 'open_loops', '[]'::jsonb,
    'tickers', '[]'::jsonb, 'actions', '[]'::jsonb, 'prompt_version', 1);
  bad jsonb;
begin
  -- Cada violación tiene que fallar con check_violation (23514).
  foreach bad in array array[
    base || '{"turn_count": 0}',
    base || '{"turn_count": 201}',
    base || '{"language": "fr"}',
    base || '{"summary": ""}',
    base || jsonb_build_object('summary', repeat('x', 601)),
    base || '{"open_loops": "no"}',
    base || '{"open_loops": [{},{},{},{},{}]}',
    base || '{"tickers": ["A","B","C","D","E","F","G","H","I","J","K"]}',
    base || jsonb_build_object('actions', (select jsonb_agg(jsonb_build_object('k', repeat('x', 100), 'i', i)) from generate_series(1, 40) i))
  ] loop
    v_ok := false;
    begin
      perform public.porty_episode_save(u, bad || jsonb_build_object('conversation_id', gen_random_uuid()));
    exception when check_violation then
      v_ok := true;
    when others then
      -- Una forma que la RPC rechaza antes de llegar a la tabla.
      v_ok := sqlerrm = 'invalid_episode';
    end;
    if not v_ok then
      raise exception 'tendría que haber fallado por check: %', left(bad::text, 120);
    end if;
  end loop;
  if exists (select 1 from public.porty_episodes where user_id = u) then
    raise exception 'un episodio inválido quedó guardado';
  end if;
end $$;

-- ── porty_episode_gate ──────────────────────────────────────────────────────

do $$
declare
  a uuid := '00000000-0000-0000-0000-0000000e9101';
  b uuid := '00000000-0000-0000-0000-0000000e9102';
  conv uuid := '00000000-0000-0000-0000-00000000c001';
  g jsonb;
begin
  -- Defaults: sin fila de settings = recuerda, sin aviso; el flag nace apagado.
  g := public.porty_episode_gate(a, conv);
  if (g ->> 'rollout')::boolean is not false then raise exception 'rollout tendría que arrancar apagado: %', g; end if;
  if (g ->> 'remember')::boolean is not true then raise exception 'sin fila, remember = true: %', g; end if;
  if g -> 'notice_at' <> 'null'::jsonb or g -> 'notice_version' <> 'null'::jsonb then
    raise exception 'sin fila no hay aviso reconocido: %', g;
  end if;
  if (g ->> 'runs_today')::int <> 0 or g -> 'existing_turn_count' <> 'null'::jsonb then
    raise exception 'contadores en cero: %', g;
  end if;

  -- Flag por usuario (lista) y por porcentaje.
  update public.app_config set value = jsonb_build_object('percent', 0, 'users', jsonb_build_array(a::text))
    where key = 'porty_episodes';
  if (public.porty_episode_gate(a, conv) ->> 'rollout')::boolean is not true then
    raise exception 'a está en la lista del flag';
  end if;
  if (public.porty_episode_gate(b, conv) ->> 'rollout')::boolean is not false then
    raise exception 'b no está en la lista del flag';
  end if;
  update public.app_config set value = '{"percent": 100, "users": []}'::jsonb where key = 'porty_episodes';
  if (public.porty_episode_gate(b, conv) ->> 'rollout')::boolean is not true then
    raise exception 'con 100 %% prende para todos';
  end if;

  -- Settings: interruptor apagado y aviso reconocido.
  insert into public.porty_agent_settings (user_id, remember_conversations, remember_notice_version, remember_notice_at)
    values (a, false, 1, now());
  g := public.porty_episode_gate(a, conv);
  if (g ->> 'remember')::boolean is not false or (g ->> 'notice_version')::int <> 1 or g ->> 'notice_at' is null then
    raise exception 'settings mal leídos: %', g;
  end if;
  -- b sigue sin fila.
  if (public.porty_episode_gate(b, conv) ->> 'remember')::boolean is not true then
    raise exception 'los settings de a no se pueden filtrar a b';
  end if;

  -- runs_today: episodios de hoy (UTC) de ese usuario que gastaron modelo
  -- (cost_usd > 0), sea cual sea el status (ver 20261209100400_porty_agent_hardening.sql).
  insert into public.porty_runs (user_id, kind, status, cost_usd, created_at) values
    (a, 'episode', 'done', 0.001, now()),
    (a, 'episode', 'degraded', 0.001, now()),
    (a, 'episode', 'failed', 0.001, now()),
    (a, 'episode', 'skipped', 0, now()),
    (a, 'dream', 'done', 0.001, now()),
    (b, 'episode', 'done', 0.001, now());
  if (public.porty_episode_gate(a, conv) ->> 'runs_today')::int <> 3 then
    raise exception 'runs_today de a tendría que ser 3: %', public.porty_episode_gate(a, conv);
  end if;
  -- Las de ayer (UTC) no cuentan.
  insert into public.porty_runs (user_id, kind, status, cost_usd, created_at) values
    (a, 'episode', 'done', 0.001, date_trunc('day', now() at time zone 'utc') at time zone 'utc' - interval '1 minute');
  if (public.porty_episode_gate(a, conv) ->> 'runs_today')::int <> 3 then
    raise exception 'las corridas de ayer no cuentan';
  end if;

  begin
    perform public.porty_episode_gate(null, conv);
    raise exception 'gate con user null tendría que fallar';
  exception when others then
    if sqlerrm <> 'user_required' then raise; end if;
  end;
end $$;

-- ── porty_episode_save: alta, update, stale, estado de pendientes ───────────

do $$
declare
  a uuid := '00000000-0000-0000-0000-0000000e9101';
  conv uuid := '00000000-0000-0000-0000-00000000c001';
  r jsonb;
  ep uuid;
  p jsonb;
begin
  p := jsonb_build_object(
    'conversation_id', conv, 'started_at', '2026-12-09T13:02:11Z', 'ended_at', '2026-12-09T13:09:40Z',
    'turn_count', 4, 'language', 'es', 'summary', 'Dudaba entre VOO y QQQ.',
    'open_loops', jsonb_build_array(
      jsonb_build_object('id', 'l1', 'text', '¿VOO o QQQ?', 'kind', 'decision', 'status', 'open', 'source', 'model'),
      jsonb_build_object('id', 'l2', 'text', '¿Cuánto aportar?', 'kind', 'question', 'status', 'open', 'source', 'model')),
    'tickers', '["VOO","QQQ"]'::jsonb,
    'actions', '[{"kind":"alert","op":null,"ticker":"MELI","status":"confirmed"}]'::jsonb,
    'snapshot', '{"as_of":"2026-12-09T13:09:40Z","total_value_usd":100,"holdings":[]}'::jsonb,
    'prompt_version', 1);

  r := public.porty_episode_save(a, p);
  if (r ->> 'saved')::boolean is not true or r ->> 'id' is null then raise exception 'alta falló: %', r; end if;
  ep := (r ->> 'id')::uuid;
  if not exists (select 1 from public.porty_episodes where id = ep and user_id = a and turn_count = 4
      and tickers = array['VOO','QQQ'] and jsonb_array_length(open_loops) = 2 and snapshot is not null
      and language = 'es' and prompt_version = 1) then
    raise exception 'la fila guardada no coincide';
  end if;
  if (public.porty_episode_gate(a, conv) ->> 'existing_turn_count')::int <> 4 then
    raise exception 'existing_turn_count tendría que ser 4';
  end if;

  -- Con igual o menos turnos no toca nada (stale).
  r := public.porty_episode_save(a, p || '{"summary": "OTRO", "turn_count": 4}');
  if (r ->> 'saved')::boolean is not false or r -> 'id' <> 'null'::jsonb then raise exception 'igual turn_count tendría que ser stale: %', r; end if;
  r := public.porty_episode_save(a, p || '{"summary": "OTRO", "turn_count": 2}');
  if (r ->> 'saved')::boolean is not false then raise exception 'menos turnos tendría que ser stale'; end if;
  if (select summary from public.porty_episodes where id = ep) <> 'Dudaba entre VOO y QQQ.' then
    raise exception 'un pedido stale pisó el resumen';
  end if;

  -- Un pendiente descartado y otro resuelto conservan su estado si el texto no cambia.
  update public.porty_episodes set open_loops = jsonb_build_array(
      jsonb_build_object('id', 'l1', 'text', '¿VOO o QQQ?', 'kind', 'decision', 'status', 'dismissed', 'source', 'model'),
      jsonb_build_object('id', 'l2', 'text', '¿Cuánto aportar?', 'kind', 'question', 'status', 'resolved', 'source', 'model'))
    where id = ep;
  r := public.porty_episode_save(a, p || jsonb_build_object(
    'turn_count', 9, 'ended_at', '2026-12-09T13:20:00Z', 'summary', 'Segunda versión',
    'open_loops', jsonb_build_array(
      jsonb_build_object('id', 'l1', 'text', '¿VOO o QQQ?', 'kind', 'decision', 'status', 'open', 'source', 'model'),
      jsonb_build_object('id', 'l2', 'text', '¿Cuánto aportar?', 'kind', 'question', 'status', 'open', 'source', 'model'),
      jsonb_build_object('id', 'l3', 'text', 'Cargar el aporte', 'kind', 'task', 'status', 'open', 'source', 'model'))));
  if (r ->> 'saved')::boolean is not true or (r ->> 'id')::uuid <> ep then raise exception 'update tendría que reutilizar la fila: %', r; end if;
  if (select count(*) from public.porty_episodes where user_id = a and conversation_id = conv) <> 1 then
    raise exception 'upsert duplicó la conversación';
  end if;
  if not exists (select 1 from public.porty_episodes where id = ep and turn_count = 9 and summary = 'Segunda versión'
      and ended_at = '2026-12-09T13:20:00Z' and started_at = '2026-12-09T13:02:11Z'
      and open_loops -> 0 ->> 'status' = 'dismissed'
      and open_loops -> 1 ->> 'status' = 'resolved'
      and open_loops -> 2 ->> 'status' = 'open') then
    raise exception 'el reenvío tendría que conservar dismissed/resolved por texto: %', (select open_loops from public.porty_episodes where id = ep);
  end if;
end $$;

-- ── porty_episode_previous y cierre de pendientes ───────────────────────────

do $$
declare
  a uuid := '00000000-0000-0000-0000-0000000e9101';
  b uuid := '00000000-0000-0000-0000-0000000e9102';
  conv1 uuid := '00000000-0000-0000-0000-00000000c001';
  conv2 uuid := '00000000-0000-0000-0000-00000000c002';
  ep1 uuid;
  epb uuid;
  r jsonb;
  prev jsonb;
begin
  select id into ep1 from public.porty_episodes where user_id = a and conversation_id = conv1;
  -- Dejo abiertos l1 y l2 en la primera charla (los dejé dismissed/resolved arriba).
  update public.porty_episodes set open_loops = jsonb_build_array(
      jsonb_build_object('id', 'l1', 'text', 'Pendiente uno', 'kind', 'question', 'status', 'open', 'source', 'model'),
      jsonb_build_object('id', 'l2', 'text', 'Pendiente dos', 'kind', 'question', 'status', 'dismissed', 'source', 'model'),
      jsonb_build_object('id', 'l3', 'text', 'Pendiente tres', 'kind', 'task', 'status', 'open', 'source', 'model'))
    where id = ep1;

  -- Para la charla 2, el anterior es la 1, con solo los pendientes abiertos.
  prev := public.porty_episode_previous(a, conv2);
  if (prev ->> 'episode_id')::uuid <> ep1 or jsonb_array_length(prev -> 'loops') <> 2
     or exists (select 1 from jsonb_array_elements(prev -> 'loops') e where e ->> 'status' <> 'open') then
    raise exception 'previous incorrecto: %', prev;
  end if;
  -- Para la propia charla 1 no hay "anterior" (no se devuelve a sí misma).
  if public.porty_episode_previous(a, conv1) is not null then
    raise exception 'previous no puede devolver la misma conversación';
  end if;
  -- Otro usuario no ve nada.
  if public.porty_episode_previous(b, conv2) is not null then
    raise exception 'previous filtró a otro usuario';
  end if;

  -- El episodio de b, para probar que "resolved" no cruza usuarios.
  r := public.porty_episode_save(b, jsonb_build_object(
    'conversation_id', conv1, 'started_at', now(), 'ended_at', now(), 'turn_count', 2, 'language', 'en',
    'summary', 'b chat', 'open_loops', jsonb_build_array(
      jsonb_build_object('id', 'l1', 'text', 'b loop', 'kind', 'question', 'status', 'open', 'source', 'model'))));
  epb := (r ->> 'id')::uuid;

  -- Segunda charla de a: cierra l1 del anterior; l9 no existe; el de b no se toca.
  r := public.porty_episode_save(a, jsonb_build_object(
    'conversation_id', conv2, 'started_at', now(), 'ended_at', now(), 'turn_count', 3, 'language', 'es',
    'summary', 'Segunda charla',
    'resolved', jsonb_build_array(
      jsonb_build_object('episode_id', ep1, 'loop_id', 'l1'),
      jsonb_build_object('episode_id', ep1, 'loop_id', 'l9'),
      jsonb_build_object('episode_id', epb, 'loop_id', 'l1'))));
  if (r ->> 'saved')::boolean is not true then raise exception 'save con resolved falló: %', r; end if;
  if (select open_loops -> 0 ->> 'status' from public.porty_episodes where id = ep1) <> 'resolved' then
    raise exception 'l1 tendría que quedar resolved';
  end if;
  if (select open_loops -> 1 ->> 'status' from public.porty_episodes where id = ep1) <> 'dismissed'
     or (select open_loops -> 2 ->> 'status' from public.porty_episodes where id = ep1) <> 'open' then
    raise exception 'solo l1 se cierra; l2 (dismissed) y l3 (open) quedan igual';
  end if;
  if (select open_loops -> 0 ->> 'status' from public.porty_episodes where id = epb) <> 'open' then
    raise exception 'un pendiente de otro usuario no se puede cerrar';
  end if;
  -- Una charla no cierra sus propios pendientes.
  r := public.porty_episode_save(a, jsonb_build_object(
    'conversation_id', conv2, 'started_at', now(), 'ended_at', now(), 'turn_count', 5, 'language', 'es',
    'summary', 'Segunda charla v2',
    'open_loops', jsonb_build_array(
      jsonb_build_object('id', 'l1', 'text', 'propio', 'kind', 'question', 'status', 'open', 'source', 'model')),
    'resolved', jsonb_build_array(jsonb_build_object('episode_id', (select id from public.porty_episodes where conversation_id = conv2 and user_id = a), 'loop_id', 'l1'))));
  if (select open_loops -> 0 ->> 'status' from public.porty_episodes where conversation_id = conv2 and user_id = a) <> 'open' then
    raise exception 'una charla no puede cerrar sus propios pendientes';
  end if;

  -- Antigüedad: lo de hace más de 30 días no es "el anterior".
  update public.porty_episodes set ended_at = now() - interval '31 days' where id = ep1;
  update public.porty_episodes set ended_at = now() - interval '40 days' where user_id = a and conversation_id = conv2;
  if public.porty_episode_previous(a, '00000000-0000-0000-0000-00000000c003') is not null then
    raise exception 'previous tendría que ignorar lo de más de 30 días';
  end if;
end $$;

-- ── RLS: dueño lee y borra lo suyo, nada más ────────────────────────────────

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000e9101","role":"authenticated"}';

do $$
declare
  a uuid := '00000000-0000-0000-0000-0000000e9101';
  b uuid := '00000000-0000-0000-0000-0000000e9102';
  v_ok boolean;
  ep uuid;
  epb uuid;
  n int;
begin
  if (select count(*) from public.porty_episodes) <> 2 or exists (select 1 from public.porty_episodes where user_id <> a) then
    raise exception 'a tendría que ver solo sus 2 episodios';
  end if;

  -- Sin insert ni update directo.
  v_ok := false;
  begin
    insert into public.porty_episodes (user_id, conversation_id, started_at, ended_at, turn_count, language, summary)
      values (a, gen_random_uuid(), now(), now(), 1, 'es', 'inyectado');
  exception when insufficient_privilege then v_ok := true; end;
  if not v_ok then raise exception 'authenticated no debería poder insertar episodios'; end if;
  v_ok := false;
  begin
    update public.porty_episodes set summary = 'editado';
  exception when insufficient_privilege then v_ok := true; end;
  if not v_ok then raise exception 'authenticated no debería poder editar episodios'; end if;

  -- Las RPCs internas están cerradas.
  v_ok := false;
  begin
    perform public.porty_episode_gate(a, gen_random_uuid());
  exception when insufficient_privilege then v_ok := true; end;
  if not v_ok then raise exception 'authenticated no debería ejecutar porty_episode_gate'; end if;
  v_ok := false;
  begin
    perform public.porty_episode_save(a, '{}');
  exception when insufficient_privilege then v_ok := true; end;
  if not v_ok then raise exception 'authenticated no debería ejecutar porty_episode_save'; end if;

  -- Descartar un pendiente propio.
  select id into ep from public.porty_episodes where user_id = a order by ended_at desc limit 1;
  perform public.porty_episode_dismiss_loop(ep, 'l1');
  if (select open_loops -> 0 ->> 'status' from public.porty_episodes where id = ep) <> 'dismissed' then
    raise exception 'dismiss_loop no marcó el pendiente';
  end if;
  -- Un loop inexistente no falla ni cambia nada más.
  perform public.porty_episode_dismiss_loop(ep, 'zzz');

  -- Un episodio ajeno: no lo ve y dismiss no le hace nada (se prueba como service_role abajo).
  -- Borrar uno propio.
  delete from public.porty_episodes where id = ep;
  get diagnostics n = row_count;
  if n <> 1 then raise exception 'a tendría que poder borrar su episodio'; end if;
end $$;

reset role;

-- El episodio de b sigue intacto después de las acciones de a.
do $$
declare
  b uuid := '00000000-0000-0000-0000-0000000e9102';
  epb uuid;
begin
  select id into epb from public.porty_episodes where user_id = b;
  if epb is null then raise exception 'se perdió el episodio de b'; end if;
  if (select open_loops -> 0 ->> 'status' from public.porty_episodes where id = epb) <> 'open' then
    raise exception 'b no se tocó';
  end if;
end $$;

-- a intenta descartar y borrar lo de b; b no pierde nada.
do $$
declare
  b uuid := '00000000-0000-0000-0000-0000000e9102';
  epb uuid;
  n int;
begin
  select id into epb from public.porty_episodes where user_id = b;
  perform set_config('test.epb', epb::text, true);
end $$;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000e9101","role":"authenticated"}';
do $$
declare
  epb uuid := current_setting('test.epb')::uuid;
  n int;
begin
  perform public.porty_episode_dismiss_loop(epb, 'l1');
  delete from public.porty_episodes where id = epb;
  get diagnostics n = row_count;
  if n <> 0 then raise exception 'a no puede borrar episodios de b'; end if;
  -- clear solo borra lo propio.
  n := public.porty_episodes_clear();
  if n <> 1 then raise exception 'clear de a tendría que borrar 1 episodio, borró %', n; end if;
end $$;
reset role;

do $$
declare
  b uuid := '00000000-0000-0000-0000-0000000e9102';
  epb uuid := current_setting('test.epb')::uuid;
begin
  if not exists (select 1 from public.porty_episodes where id = epb and user_id = b) then
    raise exception 'a borró el episodio de b';
  end if;
  if (select open_loops -> 0 ->> 'status' from public.porty_episodes where id = epb) <> 'open' then
    raise exception 'a descartó un pendiente de b';
  end if;
  if exists (select 1 from public.porty_episodes where user_id = '00000000-0000-0000-0000-0000000e9101') then
    raise exception 'clear no borró todo lo de a';
  end if;
end $$;

-- Sin sesión (auth.uid() nulo) las RPCs del dueño fallan.
set local role authenticated;
set local request.jwt.claims = '{"role":"authenticated"}';
do $$
declare
  v_ok boolean := false;
begin
  begin
    perform public.porty_episodes_clear();
  exception when others then
    v_ok := sqlerrm = 'not_authenticated';
  end;
  if not v_ok then raise exception 'clear sin sesión tendría que fallar con not_authenticated'; end if;
  v_ok := false;
  begin
    perform public.porty_episode_dismiss_loop(gen_random_uuid(), 'l1');
  exception when others then
    v_ok := sqlerrm = 'not_authenticated';
  end;
  if not v_ok then raise exception 'dismiss sin sesión tendría que fallar con not_authenticated'; end if;
end $$;
reset role;

-- ── Retención: 180 días y como mucho 50 por usuario ─────────────────────────

do $$
declare
  a uuid := '00000000-0000-0000-0000-0000000e9101';
  b uuid := '00000000-0000-0000-0000-0000000e9102';
  n int;
begin
  delete from public.porty_episodes;
  -- a: 1 de 181 días, 1 de 179 días y 55 recientes (uno por día, de ayer hacia atrás hasta 55 días).
  insert into public.porty_episodes (user_id, conversation_id, started_at, ended_at, turn_count, language, summary)
    values (a, gen_random_uuid(), now() - interval '182 days', now() - interval '181 days', 2, 'es', 'vieja'),
           (a, gen_random_uuid(), now() - interval '180 days', now() - interval '179 days', 2, 'es', 'casi vieja');
  insert into public.porty_episodes (user_id, conversation_id, started_at, ended_at, turn_count, language, summary)
    select a, gen_random_uuid(), now() - (i || ' days')::interval, now() - (i || ' days')::interval, 2, 'es', 'reciente ' || i
    from generate_series(1, 55) i;
  -- b: uno viejo, uno de 120 días (más viejo que 90 pero dentro de 180: tiene que sobrevivir) y dos recientes.
  insert into public.porty_episodes (user_id, conversation_id, started_at, ended_at, turn_count, language, summary)
    values (b, gen_random_uuid(), now() - interval '200 days', now() - interval '200 days', 2, 'es', 'b vieja'),
           (b, gen_random_uuid(), now() - interval '120 days', now() - interval '120 days', 2, 'es', 'b 120'),
           (b, gen_random_uuid(), now(), now(), 2, 'es', 'b 1'),
           (b, gen_random_uuid(), now(), now(), 2, 'es', 'b 2');

  n := public.porty_episodes_purge();
  -- Borra: la de 181 días (a), la de 200 (b) y, de las 56 de a que quedan (55 + la de 179), las 6 más viejas.
  if n <> 1 + 1 + 6 then raise exception 'purge borró %, esperaba 8', n; end if;
  if (select count(*) from public.porty_episodes where user_id = a) <> 50 then
    raise exception 'a tendría que quedar con 50';
  end if;
  if exists (select 1 from public.porty_episodes where summary in ('vieja', 'b vieja', 'casi vieja')) then
    raise exception 'quedó una vieja o la más vieja del tope de 50';
  end if;
  if not exists (select 1 from public.porty_episodes where summary = 'reciente 1')
     or not exists (select 1 from public.porty_episodes where summary = 'reciente 50') then
    raise exception 'se borraron recientes de más';
  end if;
  if exists (select 1 from public.porty_episodes where summary = 'reciente 51') then
    raise exception 'las 50 más recientes son reciente 1..50: la 51 en adelante sobra';
  end if;
  if (select count(*) from public.porty_episodes where user_id = b) <> 3
     or not exists (select 1 from public.porty_episodes where summary = 'b 120') then
    raise exception 'b no se tocó salvo la vieja (la de 120 días queda)';
  end if;
  if public.porty_episodes_purge() <> 0 then
    raise exception 'el purge no es idempotente';
  end if;
end $$;

-- ── Cron ────────────────────────────────────────────────────────────────────

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    if not exists (select 1 from cron.job where jobname = 'porty-episodes-retention' and schedule = '23 6 * * *') then
      raise exception 'falta el cron porty-episodes-retention';
    end if;
  end if;
end $$;

-- ── Cascade al borrar la cuenta ─────────────────────────────────────────────

delete from auth.users where id = '00000000-0000-0000-0000-0000000e9102';
do $$
begin
  if exists (select 1 from public.porty_episodes where user_id = '00000000-0000-0000-0000-0000000e9102') then
    raise exception 'quedaron episodios del usuario borrado';
  end if;
end $$;

select 'PORTY_EPISODES_DB_TEST_OK' as result;

rollback;
