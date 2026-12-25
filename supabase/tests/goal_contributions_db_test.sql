-- Test de 20261209120000_porty_goal_contributions.sql (ola 3b, B6): aportes a
-- metas (RPC, RLS, external_savings, candidatos de la sincronización),
-- heartbeat context, variante goal_pace y finish_run con `watch.seen`.
-- Si termina, imprime GOAL_CONTRIBUTIONS_DB_TEST_OK.
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/goal_contributions_db_test.sql
begin;

-- Este test parte de los interruptores apagados (20261225100000 los prende).
update public.app_config set value = jsonb_set(value, '{percent}', '0')
 where key = 'daily_brief' or key like 'porty\_%';

create function pg_temp.err_of(p_sql text) returns text[] language plpgsql as $$
declare v_msg text;
begin execute p_sql; return null;
exception when others then get stacked diagnostics v_msg = message_text; return array[v_msg, sqlstate];
end; $$;

-- A y B; A tiene una meta en USD con VOO vinculado (saldo de afuera 0), otra en ARS y una de B.
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000f1001', 'gc-a@test.local'),
  ('00000000-0000-0000-0000-0000000f1002', 'gc-b@test.local');
update public.user_subscriptions set tier = 'premium', status = 'active'
  where user_id in ('00000000-0000-0000-0000-0000000f1001', '00000000-0000-0000-0000-0000000f1002');

insert into public.user_goals (id, user_id, label, target_amount, target_date, plan, linked_tickers, external_savings, currency, created_at) values
  ('00000000-0000-0000-0000-00000000a001', '00000000-0000-0000-0000-0000000f1001', 'Casa', 50000, current_date + 400,
   '{"inputs": {"monthly_contribution": 400}}', '{VOO}', 0, 'USD', now() - interval '60 days'),
  ('00000000-0000-0000-0000-00000000a002', '00000000-0000-0000-0000-0000000f1001', 'Auto', 9000000, current_date + 400,
   '{"inputs": {"monthly_contribution": 100}}', '{QQQ}', 0, 'ARS', now() - interval '60 days'),
  ('00000000-0000-0000-0000-00000000b001', '00000000-0000-0000-0000-0000000f1002', 'Viaje', 3000, current_date + 200,
   '{}', '{VOO}', 700, 'USD', now() - interval '60 days');

-- Posiciones de A: lote sincronizado nuevo de VOO (candidato), uno manual, uno viejo (previo a la meta), uno de QQQ (meta en ARS), uno sin fecha.
insert into public.positions (id, user_id, ticker, quantity, purchase_price, purchase_date, source, external_id, purchase_date_known) values
  ('00000000-0000-0000-0000-00000000c001', '00000000-0000-0000-0000-0000000f1001', 'VOO', 2, 500, now() - interval '5 days', 'snaptrade', 'acc:VOO:1', true),
  ('00000000-0000-0000-0000-00000000c002', '00000000-0000-0000-0000-0000000f1001', 'VOO', 1, 490, now() - interval '3 days', 'manual', null, true),
  ('00000000-0000-0000-0000-00000000c003', '00000000-0000-0000-0000-0000000f1001', 'VOO', 1, 400, now() - interval '200 days', 'snaptrade', 'acc:VOO:0', true),
  ('00000000-0000-0000-0000-00000000c004', '00000000-0000-0000-0000-0000000f1001', 'QQQ', 1, 400, now() - interval '4 days', 'snaptrade', 'acc:QQQ:1', true),
  ('00000000-0000-0000-0000-00000000c005', '00000000-0000-0000-0000-0000000f1001', 'VOO', 1, 410, now() - interval '2 days', 'snaptrade', 'acc:VOO:2', false),
  ('00000000-0000-0000-0000-00000000c006', '00000000-0000-0000-0000-0000000f1001', 'AAPL', 1, 100, now() - interval '2 days', 'snaptrade', 'acc:AAPL:1', true),
  ('00000000-0000-0000-0000-00000000d001', '00000000-0000-0000-0000-0000000f1002', 'VOO', 1, 500, now() - interval '5 days', 'snaptrade', 'acc:VOO:9', true);

update public.app_config set value = '{"percent": 100, "users": []}' where key = 'porty_heartbeat';

-- Flag y tablas existen; el flag nace apagado.
do $$
begin
  if (select count(*) from public.app_config where key in ('porty_goal_contributions', 'porty_price_performance')
        and value = '{"percent":0,"users":[]}'::jsonb) <> 2 then raise exception 'flags mal sembrados'; end if;
  if (select count(*) from public.goal_contributions) <> 0 then raise exception 'la tabla tenía que nacer vacía'; end if;
end $$;

-- ── Como A ───────────────────────────────────────────────────────────────────
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000f1001","role":"authenticated"}';

do $$
declare
  r jsonb; e text[]; v_id uuid; v_id2 uuid;
begin
  -- outside +200: fila + saldo en la misma transacción.
  r := public.goal_contribution_add('00000000-0000-0000-0000-00000000a001', 200, null, 'outside', '  para la casa ', 'app', null);
  v_id := (r ->> 'id')::uuid;
  if (r ->> 'external_savings')::numeric <> 200
     or (select external_savings from public.user_goals where id = '00000000-0000-0000-0000-00000000a001') <> 200 then
    raise exception 'outside no sumó al saldo: %', r;
  end if;
  if (select note from public.goal_contributions where id = v_id) <> 'para la casa'
     or (select contributed_on from public.goal_contributions where id = v_id) <> current_date
     or (select user_id from public.goal_contributions where id = v_id) <> '00000000-0000-0000-0000-0000000f1001' then
    raise exception 'fila mal armada';
  end if;

  -- outside -300 con saldo 200: insufficient_savings (y nada cambia).
  e := pg_temp.err_of($q$select public.goal_contribution_add('00000000-0000-0000-0000-00000000a001', -300)$q$);
  if e is null or e[1] <> 'insufficient_savings' then raise exception 'retiro de más: %', e; end if;
  if (select count(*) from public.goal_contributions) <> 1 then raise exception 'quedó una fila del retiro rechazado'; end if;
  -- retiro válido.
  perform public.goal_contribution_add('00000000-0000-0000-0000-00000000a001', -50);
  if (select external_savings from public.user_goals where id = '00000000-0000-0000-0000-00000000a001') <> 150 then
    raise exception 'el retiro no restó';
  end if;

  -- delete: vuelve el saldo (200 sale: 150 - 200 < 0 -> savings_changed; primero borro el retiro).
  e := pg_temp.err_of(format($q$select public.goal_contribution_delete(%L)$q$, v_id));
  if e is null or e[1] <> 'savings_changed' then raise exception 'borró un aporte que deja el saldo negativo: %', e; end if;
  select id into v_id2 from public.goal_contributions where amount = -50;
  r := public.goal_contribution_delete(v_id2);
  if (r ->> 'external_savings')::numeric <> 200 then raise exception 'delete del retiro no devolvió el saldo: %', r; end if;
  r := public.goal_contribution_delete(v_id);
  if (r ->> 'external_savings')::numeric <> 0
     or (select count(*) from public.goal_contributions) <> 0 then
    raise exception 'delete no devolvió el saldo: %', r;
  end if;
  e := pg_temp.err_of(format($q$select public.goal_contribution_delete(%L)$q$, v_id));
  if e is null or e[1] <> 'not_found' then raise exception 'borró dos veces: %', e; end if;

  -- invested: no toca el saldo; negativo o cero: check.
  r := public.goal_contribution_add('00000000-0000-0000-0000-00000000a001', 300, current_date - 3, 'invested');
  if (r ->> 'external_savings')::numeric <> 0
     or (select external_savings from public.user_goals where id = '00000000-0000-0000-0000-00000000a001') <> 0 then
    raise exception 'invested tocó el saldo: %', r;
  end if;
  e := pg_temp.err_of($q$select public.goal_contribution_add('00000000-0000-0000-0000-00000000a001', -10, null, 'invested')$q$);
  if e is null or e[2] <> '23514' then raise exception 'invested negativo aceptado: %', e; end if;
  e := pg_temp.err_of($q$select public.goal_contribution_add('00000000-0000-0000-0000-00000000a001', 0)$q$);
  if e is null or e[2] <> '23514' then raise exception 'monto 0 aceptado: %', e; end if;
  e := pg_temp.err_of($q$select public.goal_contribution_add('00000000-0000-0000-0000-00000000a001', 10, null, 'raro')$q$);
  if e is null or e[2] <> '23514' then raise exception 'kind raro aceptado: %', e; end if;
  -- delete de un invested: el saldo no se toca.
  r := public.goal_contribution_delete((select id from public.goal_contributions limit 1));
  if (r ->> 'external_savings')::numeric <> 0 then raise exception 'delete invested tocó el saldo: %', r; end if;

  -- Fechas: futura rechazada; un día de margen por zona horaria; el origen/fecha de creación no son del cliente.
  e := pg_temp.err_of($q$select public.goal_contribution_add('00000000-0000-0000-0000-00000000a001', 10, current_date + 5)$q$);
  if e is null or e[1] <> 'future_date' then raise exception 'fecha futura aceptada: %', e; end if;
  perform public.goal_contribution_add('00000000-0000-0000-0000-00000000a001', 10, current_date + 1);
  perform public.goal_contribution_delete((select id from public.goal_contributions limit 1));

  -- source inválido o incoherente con position_id.
  e := pg_temp.err_of($q$select public.goal_contribution_add('00000000-0000-0000-0000-00000000a001', 10, null, 'outside', null, 'admin')$q$);
  if e is null then raise exception 'source admin aceptado'; end if;
  e := pg_temp.err_of($q$select public.goal_contribution_add('00000000-0000-0000-0000-00000000a001', 10, null, 'invested', null, 'sync')$q$);
  if e is null or e[1] <> 'invalid_argument' then raise exception 'sync sin posición aceptado: %', e; end if;
  e := pg_temp.err_of($q$select public.goal_contribution_add('00000000-0000-0000-0000-00000000a001', 10, null, 'outside', null, 'app', '00000000-0000-0000-0000-00000000c001')$q$);
  if e is null or e[1] <> 'invalid_argument' then raise exception 'position_id con source app aceptado: %', e; end if;

  -- Meta ajena o inexistente.
  e := pg_temp.err_of($q$select public.goal_contribution_add('00000000-0000-0000-0000-00000000b001', 10)$q$);
  if e is null or e[1] <> 'goal_not_found' then raise exception 'aportó a una meta ajena: %', e; end if;
  e := pg_temp.err_of($q$select public.goal_contribution_add(gen_random_uuid(), 10)$q$);
  if e is null or e[1] <> 'goal_not_found' then raise exception 'meta inexistente: %', e; end if;
end $$;

-- Escritura directa denegada (solo por RPC).
do $$
declare e text[];
begin
  e := pg_temp.err_of($q$insert into public.goal_contributions (goal_id, user_id, amount) values ('00000000-0000-0000-0000-00000000a001', '00000000-0000-0000-0000-0000000f1001', 5)$q$);
  if e is null or e[2] <> '42501' then raise exception 'insert directo permitido: %', e; end if;
  e := pg_temp.err_of($q$update public.goal_contributions set amount = 1$q$);
  if e is null or e[2] <> '42501' then raise exception 'update directo permitido: %', e; end if;
  e := pg_temp.err_of($q$delete from public.goal_contributions$q$);
  if e is null or e[2] <> '42501' then raise exception 'delete directo permitido: %', e; end if;
  e := pg_temp.err_of($q$insert into public.goal_contribution_asks (goal_id, position_id, user_id) values ('00000000-0000-0000-0000-00000000a001', gen_random_uuid(), '00000000-0000-0000-0000-0000000f1001')$q$);
  if e is null or e[2] <> '42501' then raise exception 'insert directo en asks permitido: %', e; end if;
  -- anon no entra a nada.
end $$;

-- Candidatos con el flag apagado: nada.
do $$
begin
  if public.goal_contribution_candidates() <> '[]'::jsonb then raise exception 'candidatos con el flag apagado'; end if;
end $$;

reset role;
update public.app_config set value = '{"percent": 0, "users": ["00000000-0000-0000-0000-0000000f1001"]}' where key = 'porty_goal_contributions';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000f1001","role":"authenticated"}';

do $$
declare
  c jsonb; e text[]; r jsonb;
begin
  -- Candidatos: solo el lote sincronizado nuevo de VOO (no el manual, no el viejo, no ARS, no sin fecha, no un ticker no vinculado).
  c := public.goal_contribution_candidates();
  if jsonb_array_length(c) <> 1 or c -> 0 ->> 'position_id' <> '00000000-0000-0000-0000-00000000c001'
     or (c -> 0 ->> 'amount_usd')::numeric <> 1000 or c -> 0 ->> 'ticker' <> 'VOO'
     or c -> 0 ->> 'goal_id' <> '00000000-0000-0000-0000-00000000a001' or (c -> 0 ->> 'quantity')::numeric <> 2 then
    raise exception 'candidatos mal: %', c;
  end if;

  -- Mostrada dos veces: desaparece.
  perform public.goal_contribution_ask_mark('00000000-0000-0000-0000-00000000a001', '00000000-0000-0000-0000-00000000c001', 'seen');
  if jsonb_array_length(public.goal_contribution_candidates()) <> 1 then raise exception 'desapareció tras una vista'; end if;
  perform public.goal_contribution_ask_mark('00000000-0000-0000-0000-00000000a001', '00000000-0000-0000-0000-00000000c001', 'seen');
  perform public.goal_contribution_ask_mark('00000000-0000-0000-0000-00000000a001', '00000000-0000-0000-0000-00000000c001', 'seen');
  if (select shown_count from public.goal_contribution_asks) <> 2 then raise exception 'shown_count pasó de 2'; end if;
  if public.goal_contribution_candidates() <> '[]'::jsonb then raise exception 'volvió a aparecer tras 2 vistas'; end if;

  -- Evento raro / posición ajena o no vinculada.
  e := pg_temp.err_of($q$select public.goal_contribution_ask_mark('00000000-0000-0000-0000-00000000a001', '00000000-0000-0000-0000-00000000c001', 'logged')$q$);
  if e is null or e[1] <> 'invalid_argument' then raise exception 'evento raro: %', e; end if;
  e := pg_temp.err_of($q$select public.goal_contribution_ask_mark('00000000-0000-0000-0000-00000000a001', '00000000-0000-0000-0000-00000000d001', 'seen')$q$);
  if e is null or e[1] <> 'position_not_eligible' then raise exception 'marcó una posición ajena: %', e; end if;
  e := pg_temp.err_of($q$select public.goal_contribution_ask_mark('00000000-0000-0000-0000-00000000a001', '00000000-0000-0000-0000-00000000c006', 'seen')$q$);
  if e is null or e[1] <> 'position_not_eligible' then raise exception 'marcó un ticker no vinculado: %', e; end if;
  e := pg_temp.err_of($q$select public.goal_contribution_ask_mark('00000000-0000-0000-0000-00000000b001', '00000000-0000-0000-0000-00000000c001', 'seen')$q$);
  if e is null or e[1] <> 'goal_not_found' then raise exception 'marcó una meta ajena: %', e; end if;

  -- sync: ineligible (manual, ticker no vinculado, sin fecha, posición ajena).
  e := pg_temp.err_of($q$select public.goal_contribution_add('00000000-0000-0000-0000-00000000a001', 490, null, 'invested', null, 'sync', '00000000-0000-0000-0000-00000000c002')$q$);
  if e is null or e[1] <> 'position_not_eligible' then raise exception 'sync con manual: %', e; end if;
  e := pg_temp.err_of($q$select public.goal_contribution_add('00000000-0000-0000-0000-00000000a001', 100, null, 'invested', null, 'sync', '00000000-0000-0000-0000-00000000c006')$q$);
  if e is null or e[1] <> 'position_not_eligible' then raise exception 'sync con ticker no vinculado: %', e; end if;
  e := pg_temp.err_of($q$select public.goal_contribution_add('00000000-0000-0000-0000-00000000a001', 410, null, 'invested', null, 'sync', '00000000-0000-0000-0000-00000000c005')$q$);
  if e is null or e[1] <> 'position_not_eligible' then raise exception 'sync sin fecha: %', e; end if;
  e := pg_temp.err_of($q$select public.goal_contribution_add('00000000-0000-0000-0000-00000000a001', 500, null, 'invested', null, 'sync', '00000000-0000-0000-0000-00000000d001')$q$);
  if e is null or e[1] <> 'position_not_eligible' then raise exception 'sync con posición ajena: %', e; end if;
  if (select count(*) from public.goal_contributions) <> 0 then raise exception 'se guardó algo no elegible'; end if;

  -- sync elegible (aunque ya se mostró dos veces: el usuario puede registrar igual); la fecha sale de la posición.
  r := public.goal_contribution_add('00000000-0000-0000-0000-00000000a001', 1000, null, 'invested', null, 'sync', '00000000-0000-0000-0000-00000000c001');
  if (select source from public.goal_contributions where id = (r ->> 'id')::uuid) <> 'sync'
     or (select contributed_on from public.goal_contributions where id = (r ->> 'id')::uuid) <> (current_date - 5)
     or (select answer from public.goal_contribution_asks where position_id = '00000000-0000-0000-0000-00000000c001') <> 'logged' then
    raise exception 'sync mal registrado';
  end if;
  e := pg_temp.err_of($q$select public.goal_contribution_add('00000000-0000-0000-0000-00000000a001', 1000, null, 'invested', null, 'sync', '00000000-0000-0000-0000-00000000c001')$q$);
  if e is null or e[1] <> 'already_logged' then raise exception 'registró dos veces: %', e; end if;
  -- Borrar el aporte no reabre la pregunta.
  perform public.goal_contribution_delete((r ->> 'id')::uuid);
  if public.goal_contribution_candidates() <> '[]'::jsonb then raise exception 'la pregunta volvió tras borrar el aporte'; end if;
end $$;

-- "No fue un aporte": no vuelve. Un lote nuevo después, sí aparece.
do $$
declare c jsonb;
begin
  perform public.goal_contribution_ask_mark('00000000-0000-0000-0000-00000000a001', '00000000-0000-0000-0000-00000000c001', 'not_contribution');
  reset role;
  insert into public.positions (id, user_id, ticker, quantity, purchase_price, purchase_date, source, external_id, purchase_date_known)
  values ('00000000-0000-0000-0000-00000000c007', '00000000-0000-0000-0000-0000000f1001', 'voo', 1, 510, now() - interval '1 day', 'etoro', 'e1', true);
  set local role authenticated;
  c := public.goal_contribution_candidates();
  if jsonb_array_length(c) <> 1 or c -> 0 ->> 'position_id' <> '00000000-0000-0000-0000-00000000c007' then
    raise exception 'candidatos tras not_contribution: %', c;
  end if;
  perform public.goal_contribution_ask_mark('00000000-0000-0000-0000-00000000a001', '00000000-0000-0000-0000-00000000c007', 'not_contribution');
  if public.goal_contribution_candidates() <> '[]'::jsonb then raise exception 'no_contribution no oculta'; end if;
  -- Una respuesta ya dada no se pisa (logged queda logged) ni vuelve a contar.
  perform public.goal_contribution_ask_mark('00000000-0000-0000-0000-00000000a001', '00000000-0000-0000-0000-00000000c001', 'seen');
  if (select answer from public.goal_contribution_asks where position_id = '00000000-0000-0000-0000-00000000c001') <> 'logged' then
    raise exception 'seen o not_contribution pisaron la respuesta logged';
  end if;
end $$;

-- Lista.
do $$
declare l jsonb;
begin
  perform public.goal_contribution_add('00000000-0000-0000-0000-00000000a001', 100, current_date - 10, 'outside', 'uno');
  perform public.goal_contribution_add('00000000-0000-0000-0000-00000000a001', 25, current_date - 2, 'outside', null, 'porty');
  l := public.goal_contributions_list('00000000-0000-0000-0000-00000000a001');
  if jsonb_array_length(l) <> 2 or (l -> 0 ->> 'amount')::numeric <> 25 or l -> 0 ->> 'source' <> 'porty' or l -> 1 ->> 'note' <> 'uno' then
    raise exception 'lista mal: %', l;
  end if;
  if jsonb_array_length(public.goal_contributions_list('00000000-0000-0000-0000-00000000a001', 1)) <> 1 then raise exception 'limit'; end if;
  if public.goal_contributions_list('00000000-0000-0000-0000-00000000b001') <> '[]'::jsonb then raise exception 'listó aportes de una meta ajena'; end if;
  if (select count(*) from public.goal_contributions) <> 2 then raise exception 'A ve filas de más'; end if;
end $$;
reset role;

-- ── Como B: RLS ──────────────────────────────────────────────────────────────
insert into public.goal_contributions (goal_id, user_id, amount) values
  ('00000000-0000-0000-0000-00000000b001', '00000000-0000-0000-0000-0000000f1002', 70);
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000f1002","role":"authenticated"}';
do $$
declare e text[]; v_a uuid;
begin
  if (select count(*) from public.goal_contributions) <> 1 or (select count(*) from public.goal_contributions where user_id <> auth.uid()) <> 0 then
    raise exception 'B ve aportes de A';
  end if;
  if (select count(*) from public.goal_contribution_asks) <> 0 then raise exception 'B ve preguntas de A'; end if;
  reset role;
  select id into v_a from public.goal_contributions where user_id = '00000000-0000-0000-0000-0000000f1001' limit 1;
  set local role authenticated;
  e := pg_temp.err_of(format($q$select public.goal_contribution_delete(%L)$q$, v_a));
  if e is null or e[1] <> 'not_found' then raise exception 'B borró un aporte de A: %', e; end if;
  if (select external_savings from public.user_goals where id = '00000000-0000-0000-0000-00000000b001') <> 700 then raise exception 'saldo de B tocado'; end if;
  if public.goal_contribution_candidates() <> '[]'::jsonb then raise exception 'candidatos de B (flag apagado para B)'; end if;
end $$;
-- anon: sin acceso.
reset role;
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
do $$
declare e text[];
begin
  e := pg_temp.err_of($q$select * from public.goal_contributions$q$);
  if e is null or e[2] <> '42501' then raise exception 'anon lee aportes: %', e; end if;
  e := pg_temp.err_of($q$select public.goal_contribution_add('00000000-0000-0000-0000-00000000a001', 10)$q$);
  if e is null or e[2] <> '42501' then raise exception 'anon ejecuta add: %', e; end if;
end $$;
reset role;

-- ── Heartbeat context y finish_run con watch.seen ────────────────────────────
do $$
declare
  ctx jsonb; g jsonb; v_item uuid; v_run uuid;
begin
  ctx := public.agent_heartbeat_context('00000000-0000-0000-0000-0000000f1001');
  if (ctx ->> 'goal_contributions')::boolean is not true then raise exception 'flag no llegó al contexto'; end if;
  -- Ni el nombre de la meta ni la nota viajan en el contexto del heartbeat (O5, T6).
  if ctx::text like '%Casa%' or ctx::text like '%Auto%' or ctx::text like '%para la casa%' then raise exception 'el contexto trae el nombre o la nota'; end if;
  select x into g from jsonb_array_elements(ctx -> 'goals') x where x ->> 'id' = '00000000-0000-0000-0000-00000000a001';
  -- 100 (hace 10 días) + 25 (hace 2) dentro de 28 días; sin aportes viejos.
  if (g ->> 'contrib_28d')::numeric <> 125 or (g ->> 'contrib_count_90d')::int <> 2 or (g ->> 'monthly_needed')::numeric <> 400 then
    raise exception 'contexto de metas mal: %', g;
  end if;
  select x into g from jsonb_array_elements(ctx -> 'goals') x where x ->> 'id' = '00000000-0000-0000-0000-00000000a002';
  if (g ->> 'contrib_28d')::numeric <> 0 or (g ->> 'contrib_count_90d')::int <> 0 then raise exception 'meta sin aportes mal: %', g; end if;
  -- Aportes de hace 28 y 60 días cuentan en 90 días pero no en 28 (la ventana es `> hoy - 28`).
  insert into public.goal_contributions (goal_id, user_id, amount, contributed_on, kind)
  values ('00000000-0000-0000-0000-00000000a001', '00000000-0000-0000-0000-0000000f1001', 40, current_date - 60, 'invested'),
         ('00000000-0000-0000-0000-00000000a001', '00000000-0000-0000-0000-0000000f1001', 7, current_date - 28, 'invested');
  select x into g from jsonb_array_elements(public.agent_heartbeat_context('00000000-0000-0000-0000-0000000f1001') -> 'goals') x
   where x ->> 'id' = '00000000-0000-0000-0000-00000000a001';
  if (g ->> 'contrib_28d')::numeric <> 125 or (g ->> 'contrib_count_90d')::int <> 4 then raise exception 'ventanas mal: %', g; end if;
  -- Otro usuario: flag apagado y sin aportes ajenos.
  ctx := public.agent_heartbeat_context('00000000-0000-0000-0000-0000000f1002');
  if (ctx ->> 'goal_contributions')::boolean is not false or (ctx -> 'goals' -> 0 ->> 'contrib_28d')::numeric <> 70 then
    raise exception 'contexto de B mal: %', ctx -> 'goals';
  end if;
  -- monthly_needed nulo cuando el plan no lo trae.
  if (ctx -> 'goals' -> 0 -> 'monthly_needed') <> 'null'::jsonb then raise exception 'monthly_needed tenía que ser null'; end if;

  -- finish_run: `seen` anota la firma sin tocar last_fired_at.
  insert into public.porty_watch_items (user_id, check_kind, params, source, reason_key)
  values ('00000000-0000-0000-0000-0000000f1001', 'goal_pace', jsonb_build_object('goal_id', '00000000-0000-0000-0000-00000000a001'), 'default', 'default_goal_pace')
  returning id into v_item;
  insert into public.porty_runs (user_id, kind, source_id, due_at, status)
  values ('00000000-0000-0000-0000-0000000f1001', 'heartbeat', '00000000-0000-0000-0000-0000000f1001', now(), 'running')
  returning id into v_run;
  perform public.agent_finish_run(v_run, jsonb_build_object('status', 'silent', 'reason', 'first_pace',
    'watch', jsonb_build_object('checked', jsonb_build_array(v_item), 'seen', jsonb_build_array(jsonb_build_object('id', v_item, 'signal', 'goal_pace2:g:mid')))));
  if (select last_signal from public.porty_watch_items where id = v_item) <> 'goal_pace2:g:mid'
     or (select last_fired_at from public.porty_watch_items where id = v_item) is not null
     or (select last_checked_at from public.porty_watch_items where id = v_item) is null then
    raise exception 'watch.seen mal aplicado';
  end if;

  -- agent_deliver acepta la variante goal_pace (y descarta una desconocida).
  insert into public.porty_runs (user_id, kind, source_id, due_at, status)
  values ('00000000-0000-0000-0000-0000000f1001', 'heartbeat', '00000000-0000-0000-0000-0000000f1001', now() + interval '1 day', 'running')
  returning id into v_run;
  perform public.agent_deliver(v_run, jsonb_build_object('title', 'Tu meta, hoy', 'body', 'x', 'language', 'es', 'variant', 'goal_pace',
    'chips', '[{"kind":"sheet","sheet":"goal_contribution","prefill":{"goal_id":"00000000-0000-0000-0000-00000000a001"},"label_key":"next_step_sheet_goal_contribution"}]'::jsonb), null);
  if (select variant from public.porty_messages where run_id = v_run) <> 'goal_pace' then raise exception 'variante goal_pace no guardada'; end if;
  insert into public.porty_runs (user_id, kind, source_id, due_at, status)
  values ('00000000-0000-0000-0000-0000000f1001', 'heartbeat', '00000000-0000-0000-0000-0000000f1001', now() + interval '2 day', 'running')
  returning id into v_run;
  perform public.agent_deliver(v_run, '{"title":"x","body":"y","variant":"otra"}'::jsonb, null);
  if (select variant from public.porty_messages where run_id = v_run) is not null then raise exception 'variante desconocida guardada'; end if;
end $$;

-- ── Cascade: borrar la meta borra aportes y preguntas; borrar la cuenta, todo ─
do $$
begin
  delete from public.user_goals where id = '00000000-0000-0000-0000-00000000a001';
  if exists (select 1 from public.goal_contributions where goal_id = '00000000-0000-0000-0000-00000000a001')
     or exists (select 1 from public.goal_contribution_asks where goal_id = '00000000-0000-0000-0000-00000000a001') then
    raise exception 'la meta borrada dejó aportes o preguntas';
  end if;
  if not exists (select 1 from public.goal_contributions where user_id = '00000000-0000-0000-0000-0000000f1002') then
    raise exception 'se borró de más';
  end if;
  delete from auth.users where id = '00000000-0000-0000-0000-0000000f1002';
  if exists (select 1 from public.goal_contributions where user_id = '00000000-0000-0000-0000-0000000f1002') then
    raise exception 'la cuenta borrada dejó aportes';
  end if;
end $$;

select 'GOAL_CONTRIBUTIONS_DB_TEST_OK' as result;
rollback;
