-- Test de 20261224120000_trial_quota.sql (100 consultas en la prueba gratis).
--
-- Corre contra una base con las migraciones aplicadas (supabase start). Si
-- termina, imprime TRIAL_QUOTA_DB_TEST_OK.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/trial_quota_db_test.sql
--
-- Todo corre dentro de una transacción que se deshace al final.

begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000c1', 'prueba@test.local');

-- Permisos: no se puede preguntar el cupo de otro.
set local role authenticated;
do $$
begin
  perform public._user_monthly_quota('00000000-0000-0000-0000-0000000000c1', 'gold');
  raise exception 'authenticated pudo llamar _user_monthly_quota';
exception when insufficient_privilege then null;
end $$;
reset role;

select set_config('request.jwt.claims',
  '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', true);

do $$
declare
  u constant uuid := '00000000-0000-0000-0000-0000000000c1';
  v_model text := (select model from public.model_prices where allowed limit 1);
  r jsonb;
  c record;
begin
  for c in select * from (values
    ('premium', 'trialing', 100, true),
    ('gold', 'trialing', 100, true),
    ('premium', 'active', 500, false),
    ('gold', 'active', 1000, false),
    ('free', 'trialing', 20, false),
    ('gold', 'expired', 20, false)
  ) as t(tier, status, quota, trial) loop
    perform public.upsert_subscription_from_provider(u, c.tier, 'test', null, c.status, null);
    r := public.get_subscription_status();
    if (r->>'queries_limit')::int <> c.quota or (r->>'is_trial')::boolean <> c.trial then
      raise exception '% %: %', c.tier, c.status, r;
    end if;
  end loop;

  -- Con 100 usadas: la prueba corta en los dos caminos que cobran consultas.
  perform public.upsert_subscription_from_provider(u, 'gold', 'test', null, 'trialing', null);
  update public.ai_usage_monthly set queries_used = 100
    where user_id = u and month = public._current_usage_month();
  r := public.consume_ai_quota(1);
  if (r->>'ok')::boolean or (r->>'queries_limit')::int <> 100 then
    raise exception 'consume en prueba: %', r;
  end if;
  r := public.ai_begin_request(u, 'trial-quota-1', v_model, 5, 100);
  if (r->>'ok')::boolean or r->>'reason' <> 'quota_exceeded' then
    raise exception 'ai_begin_request en prueba: %', r;
  end if;

  -- Se cobra el plan: sigue con lo usado y el cupo completo.
  perform public.upsert_subscription_from_provider(u, 'gold', 'test', null, 'active', null);
  r := public.consume_ai_quota(1);
  if not (r->>'ok')::boolean or (r->>'queries_used')::int <> 101 then
    raise exception 'consume con el plan pago: %', r;
  end if;
  r := public.ai_begin_request(u, 'trial-quota-2', v_model, 5, 100);
  if not (r->>'ok')::boolean then
    raise exception 'ai_begin_request con el plan pago: %', r;
  end if;
end $$;

select 'TRIAL_QUOTA_DB_TEST_OK' as resultado;

rollback;
