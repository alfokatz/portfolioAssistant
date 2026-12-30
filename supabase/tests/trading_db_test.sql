-- Test de 20261231110000_trading.sql: una orden se manda
-- UNA vez, un estado final no se pisa, y la app solo puede leer lo suyo.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/trading_db_test.sql
--
-- Todo corre dentro de una transacción que se deshace al final.

begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'a@test.local'),
  ('00000000-0000-0000-0000-00000000000b', 'b@test.local');

create function pg_temp.draft(u uuid, o uuid, expires interval default '2 minutes') returns void
language sql as $$
  insert into public.trading_orders
    (id, user_id, environment, client_request_id, origin, side, ticker, instrument_id, amount_usd, quote_price, quote_at, expires_at)
  values (o, u, 'real', gen_random_uuid(), 'screen', 'buy', 'AAPL', 1001, 100, 200, now(), now() + expires);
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
  perform pg_temp.expect('apagado', public.trading_on(a)::text, 'false');
  update public.app_config set value = jsonb_build_object('percent', 0, 'users', jsonb_build_array(a::text))
   where key = 'trading';
  perform pg_temp.expect('prendido para A', public.trading_on(a)::text, 'true');
  perform pg_temp.expect('apagado para B', public.trading_on(b)::text, 'false');

  -- Una orden se toma una sola vez, y solo su dueño.
  perform pg_temp.draft(a, o1);
  perform pg_temp.draft(a, o2);
  perform pg_temp.draft(a, o3, '-1 second');
  perform pg_temp.expect('ajena', public.trading_order_claim(b, o1, 10), 'not_claimable');
  perform pg_temp.expect('vencida', public.trading_order_claim(a, o3, 10), 'not_claimable');
  perform pg_temp.expect('primera', public.trading_order_claim(a, o1, 10), 'claimed');
  perform pg_temp.expect('segunda', public.trading_order_claim(a, o1, 10), 'not_claimable');
  perform pg_temp.expect('otra en vuelo', public.trading_order_claim(a, o2, 10), 'in_flight');

  -- La base lo garantiza aunque se saltee la RPC.
  begin
    update public.trading_orders set status = 'unknown' where id = o2;
    raise exception 'dos órdenes en vuelo del mismo usuario';
  exception when unique_violation then null;
  end;

  -- Transiciones.
  perform pg_temp.expect('submitting → filled', public.trading_order_transition(a, o1, 'filled')::text, 'false');
  perform pg_temp.expect('de otro usuario', public.trading_order_transition(b, o1, 'unknown')::text, 'false');
  perform pg_temp.expect('submitting → cancelled', public.trading_order_transition(a, o1, 'cancelled')::text, 'false');
  perform pg_temp.expect('submitting → unknown', public.trading_order_transition(a, o1, 'unknown')::text, 'true');
  perform pg_temp.expect('unknown sigue bloqueando', public.trading_order_claim(a, o2, 10), 'in_flight');
  perform pg_temp.expect('unknown → filled',
    public.trading_order_transition(a, o1, 'filled', '{"filled_price": 200.5, "filled_units": 0.5}')::text, 'true');
  perform pg_temp.expect('filled no se pisa', public.trading_order_transition(a, o1, 'rejected')::text, 'false');
  perform pg_temp.expect('precio', (select filled_price::text from public.trading_orders where id = o1), '200.5');
  if (select resolved_at from public.trading_orders where id = o1) is null then
    raise exception 'filled sin resolved_at';
  end if;

  -- Tope diario: cuenta lo mandado, no los borradores.
  perform pg_temp.expect('tope', public.trading_order_claim(a, o2, 1), 'daily_limit');
  perform pg_temp.expect('dentro del tope', public.trading_order_claim(a, o2, 2), 'claimed');

  -- Lease del refresco: uno a la vez.
  insert into public.trading_connections (user_id, environment, status) values (a, 'real', 'connected');
  -- Sin decir de qué cuenta es, no se guarda.
  begin
    insert into public.trading_connections (user_id) values (b);
    raise exception 'conexión sin environment';
  exception when not_null_violation then null;
  end;
  perform pg_temp.expect('lock', public.trading_try_lock(a, 20)::text, 'true');
  perform pg_temp.expect('lock tomado', public.trading_try_lock(a, 20)::text, 'false');
  perform public.trading_unlock(a);
  perform pg_temp.expect('lock libre', public.trading_try_lock(a, 20)::text, 'true');

  -- Tokens: van a Vault, se rotan en el lugar y desconectar los borra.
  perform public.trading_tokens_save(a, 'uno');
  perform public.trading_tokens_save(a, 'dos');
  perform pg_temp.expect('rotado', public.trading_tokens_read(a), 'dos');
  -- El refresco solo pisa los tokens que leyó.
  perform public.trading_tokens_save(a, '{"accessToken":"t1"}');
  perform pg_temp.expect('refresco', public.trading_tokens_replace(a, 't1', '{"accessToken":"t2"}')::text, 'true');
  perform pg_temp.expect('refresco viejo', public.trading_tokens_replace(a, 't1', '{"accessToken":"t3"}')::text, 'false');
  perform pg_temp.expect('sin pisar', public.trading_tokens_read(a), '{"accessToken":"t2"}');
  select vault_secret_id into v_secret from public.trading_tokens where user_id = a;
  perform public.trading_disconnect(a);
  perform pg_temp.expect('refresco sin conexión', public.trading_tokens_replace(a, 't2', '{"accessToken":"t4"}')::text, 'false');
  if exists (select 1 from vault.secrets where id = v_secret) then raise exception 'quedó el secreto'; end if;
  perform pg_temp.expect('en vuelo al desconectar',
    (select status from public.trading_orders where id = o2), 'unresolved');
  perform pg_temp.expect('estado', (select status from public.trading_connections where user_id = a), 'disconnected');
end $$;

-- La app: lee lo suyo y no escribe nada.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000b","role":"authenticated"}', true);
do $$
declare
  v_sql text;
begin
  if (select count(*) from public.trading_orders) + (select count(*) from public.trading_connections) <> 0 then
    raise exception 'B ve filas de A';
  end if;
  foreach v_sql in array array[
    'insert into public.trading_connections (user_id) values (''00000000-0000-0000-0000-00000000000b'')',
    'update public.trading_orders set status = ''filled''',
    'delete from public.trading_orders',
    'select 1 from public.trading_tokens',
    'select 1 from public.trading_oauth_states',
    'select public.trading_tokens_read(''00000000-0000-0000-0000-00000000000a'')',
    'select public.trading_order_claim(''00000000-0000-0000-0000-00000000000a'', gen_random_uuid(), 10)',
    'select public.trading_order_transition(''00000000-0000-0000-0000-00000000000a'', gen_random_uuid(), ''filled'')',
    'select public.trading_on(''00000000-0000-0000-0000-00000000000a'')'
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
  if (select count(*) from public.trading_orders) <> 3 then raise exception 'A no ve sus órdenes'; end if;
end $$;

rollback;
\echo TRADING_DB_TEST_OK
