-- Test de 20261231100000_practice_trading.sql: una orden de práctica se manda
-- UNA vez, un estado final no se pisa, y la app solo puede leer lo suyo.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/practice_trading_db_test.sql
--
-- Todo corre dentro de una transacción que se deshace al final.

begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'a@test.local'),
  ('00000000-0000-0000-0000-00000000000b', 'b@test.local');

create function pg_temp.draft(u uuid, o uuid, expires interval default '2 minutes') returns void
language sql as $$
  insert into public.practice_orders
    (id, user_id, client_request_id, origin, side, ticker, instrument_id, amount_usd, quote_price, quote_at, expires_at)
  values (o, u, gen_random_uuid(), 'screen', 'buy', 'AAPL', 1001, 100, 200, now(), now() + expires);
$$;

create function pg_temp.expect(what text, got text, want text) returns void language plpgsql as $$
begin
  if got is distinct from want then raise exception '%: esperaba %, dio %', what, want, got; end if;
end $$;

do $$
declare
  a constant uuid := '00000000-0000-0000-0000-00000000000a';
  b constant uuid := '00000000-0000-0000-0000-00000000000b';
  o1 constant uuid := '10000000-0000-0000-0000-000000000001';
  o2 constant uuid := '10000000-0000-0000-0000-000000000002';
  o3 constant uuid := '10000000-0000-0000-0000-000000000003';
  v_secret uuid;
begin
  -- Interruptor: apagado para todos, y se prende por usuario.
  perform pg_temp.expect('apagado', public.practice_trading_on(a)::text, 'false');
  update public.app_config set value = jsonb_build_object('percent', 0, 'users', jsonb_build_array(a::text))
   where key = 'practice_trading';
  perform pg_temp.expect('prendido para A', public.practice_trading_on(a)::text, 'true');
  perform pg_temp.expect('apagado para B', public.practice_trading_on(b)::text, 'false');

  -- Una orden se toma una sola vez, y solo su dueño.
  perform pg_temp.draft(a, o1);
  perform pg_temp.draft(a, o2);
  perform pg_temp.draft(a, o3, '-1 second');
  perform pg_temp.expect('ajena', public.practice_order_claim(b, o1, 10), 'not_claimable');
  perform pg_temp.expect('vencida', public.practice_order_claim(a, o3, 10), 'not_claimable');
  perform pg_temp.expect('primera', public.practice_order_claim(a, o1, 10), 'claimed');
  perform pg_temp.expect('segunda', public.practice_order_claim(a, o1, 10), 'not_claimable');
  perform pg_temp.expect('otra en vuelo', public.practice_order_claim(a, o2, 10), 'in_flight');

  -- La base lo garantiza aunque se saltee la RPC.
  begin
    update public.practice_orders set status = 'unknown' where id = o2;
    raise exception 'dos órdenes en vuelo del mismo usuario';
  exception when unique_violation then null;
  end;

  -- Transiciones.
  perform pg_temp.expect('submitting → filled', public.practice_order_transition(a, o1, 'filled')::text, 'false');
  perform pg_temp.expect('de otro usuario', public.practice_order_transition(b, o1, 'unknown')::text, 'false');
  perform pg_temp.expect('submitting → cancelled', public.practice_order_transition(a, o1, 'cancelled')::text, 'false');
  perform pg_temp.expect('submitting → unknown', public.practice_order_transition(a, o1, 'unknown')::text, 'true');
  perform pg_temp.expect('unknown sigue bloqueando', public.practice_order_claim(a, o2, 10), 'in_flight');
  perform pg_temp.expect('unknown → filled',
    public.practice_order_transition(a, o1, 'filled', '{"filled_price": 200.5, "filled_units": 0.5}')::text, 'true');
  perform pg_temp.expect('filled no se pisa', public.practice_order_transition(a, o1, 'rejected')::text, 'false');
  perform pg_temp.expect('precio', (select filled_price::text from public.practice_orders where id = o1), '200.5');
  if (select resolved_at from public.practice_orders where id = o1) is null then
    raise exception 'filled sin resolved_at';
  end if;

  -- Tope diario: cuenta lo mandado, no los borradores.
  perform pg_temp.expect('tope', public.practice_order_claim(a, o2, 1), 'daily_limit');
  perform pg_temp.expect('dentro del tope', public.practice_order_claim(a, o2, 2), 'claimed');

  -- Lease del refresco: uno a la vez.
  insert into public.practice_connections (user_id, status) values (a, 'connected');
  perform pg_temp.expect('lock', public.practice_try_lock(a, 20)::text, 'true');
  perform pg_temp.expect('lock tomado', public.practice_try_lock(a, 20)::text, 'false');
  perform public.practice_unlock(a);
  perform pg_temp.expect('lock libre', public.practice_try_lock(a, 20)::text, 'true');

  -- Tokens: van a Vault, se rotan en el lugar y desconectar los borra.
  perform public.practice_tokens_save(a, 'uno');
  perform public.practice_tokens_save(a, 'dos');
  perform pg_temp.expect('rotado', public.practice_tokens_read(a), 'dos');
  select vault_secret_id into v_secret from public.practice_tokens where user_id = a;
  perform public.practice_disconnect(a);
  if exists (select 1 from vault.secrets where id = v_secret) then raise exception 'quedó el secreto'; end if;
  perform pg_temp.expect('en vuelo al desconectar',
    (select status from public.practice_orders where id = o2), 'unresolved');
  perform pg_temp.expect('estado', (select status from public.practice_connections where user_id = a), 'disconnected');
end $$;

-- La app: lee lo suyo y no escribe nada.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000b","role":"authenticated"}', true);
do $$
declare
  v_sql text;
begin
  if (select count(*) from public.practice_orders) + (select count(*) from public.practice_connections) <> 0 then
    raise exception 'B ve filas de A';
  end if;
  foreach v_sql in array array[
    'insert into public.practice_connections (user_id) values (''00000000-0000-0000-0000-00000000000b'')',
    'update public.practice_orders set status = ''filled''',
    'delete from public.practice_orders',
    'select 1 from public.practice_tokens',
    'select 1 from public.practice_oauth_states',
    'select public.practice_tokens_read(''00000000-0000-0000-0000-00000000000a'')',
    'select public.practice_order_claim(''00000000-0000-0000-0000-00000000000a'', gen_random_uuid(), 10)',
    'select public.practice_order_transition(''00000000-0000-0000-0000-00000000000a'', gen_random_uuid(), ''filled'')',
    'select public.practice_trading_on(''00000000-0000-0000-0000-00000000000a'')'
  ] loop
    begin
      execute v_sql;
      raise exception 'permitido: %', v_sql using errcode = 'P0002';
    exception when insufficient_privilege then null;
    end;
  end loop;
end $$;

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
do $$
begin
  if (select count(*) from public.practice_orders) <> 3 then raise exception 'A no ve sus órdenes'; end if;
end $$;

rollback;
\echo PRACTICE_TRADING_DB_TEST_OK
