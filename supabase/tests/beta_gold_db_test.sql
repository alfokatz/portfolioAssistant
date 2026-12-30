-- Test de 20261230200000_beta_gold.sql (Gold gratis para la beta).
-- Si termina, imprime BETA_GOLD_DB_TEST_OK.
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/beta_gold_db_test.sql
begin;

create function pg_temp.uid(n int) returns uuid language sql as
  $$ select ('00000000-0000-0000-0000-0000000bea' || lpad(n::text, 2, '0'))::uuid $$;
create function pg_temp.signup(n int, p_confirmed boolean, p_created timestamptz default now())
returns void language sql as $$
  insert into auth.users (id, email, created_at, email_confirmed_at)
  values (pg_temp.uid(n), 'beta' || n || '@test.local', p_created, case when p_confirmed then now() end);
$$;
create function pg_temp.want(n int, p_tier text, p_provider text, p_why text) returns void language plpgsql as $$
declare s public.user_subscriptions;
begin
  select * into s from public.user_subscriptions where user_id = pg_temp.uid(n);
  if s.tier is distinct from p_tier or s.provider is distinct from p_provider then
    raise exception '%: quedó % / %', p_why, s.tier, s.provider;
  end if;
end $$;

-- Permisos: nadie con sesión puede darse Gold ni ver a quién se le dio.
set local role authenticated;
do $$ begin
  perform public.beta_gold_set(true);
  raise exception 'authenticated pudo prender la beta';
exception when insufficient_privilege then null; end $$;
do $$ begin
  perform 1 from public.beta_gold_grants;
  raise exception 'authenticated pudo leer los grants';
exception when insufficient_privilege then null; end $$;
reset role;

do $$
begin
  -- Nace apagado.
  perform pg_temp.signup(1, true);
  perform pg_temp.want(1, 'free', null, 'apagado');

  perform public.beta_gold_set(true);
  update public.app_config set value = value || '{"max_users": 3}' where key = 'beta_gold';

  -- Google/Apple: entra ya confirmado.
  perform pg_temp.signup(2, true);
  perform pg_temp.want(2, 'gold', 'beta', 'alta confirmada');
  if (select current_period_end from public.user_subscriptions where user_id = pg_temp.uid(2))
     <> now() + interval '30 days' then raise exception 'no dura 30 días'; end if;
  if public._effective_tier(pg_temp.uid(2)) <> 'gold' then raise exception 'plan efectivo'; end if;

  -- Mail: recién al confirmar.
  perform pg_temp.signup(3, false);
  perform pg_temp.want(3, 'free', null, 'sin confirmar');
  update auth.users set email_confirmed_at = now() where id = pg_temp.uid(3);
  perform pg_temp.want(3, 'gold', 'beta', 'al confirmar');

  -- Cuenta de antes de la beta que confirma ahora: no entra.
  perform pg_temp.signup(4, false, now() - interval '1 day');
  update auth.users set email_confirmed_at = now() where id = pg_temp.uid(4);
  perform pg_temp.want(4, 'free', null, 'cuenta vieja');

  -- Tope: entra la tercera, la cuarta no.
  perform pg_temp.signup(5, true);
  perform pg_temp.want(5, 'gold', 'beta', 'última del cupo');
  perform pg_temp.signup(6, true);
  perform pg_temp.want(6, 'free', null, 'cupo lleno');

  -- Volver a prender no mueve `since`; apagar no saca lo ya dado.
  if public.beta_gold_set(true) ->> 'since' is null then raise exception 'perdió since'; end if;
  perform public.beta_gold_set(false);
  perform pg_temp.want(2, 'gold', 'beta', 'apagar no saca');

  -- Vence: 2 vuelve a Free; 3 pagó mientras tanto y queda; 5 no venció.
  update public.user_subscriptions set current_period_end = now() - interval '1 minute'
    where user_id = pg_temp.uid(2);
  perform public.upsert_subscription_from_provider(
    pg_temp.uid(3), 'premium', 'revenuecat', 'x', 'active', now() - interval '1 minute');
  if public.beta_gold_expire() <> 1 then raise exception 'venció otra cantidad'; end if;
  perform pg_temp.want(2, 'free', null, 'vencida');
  perform pg_temp.want(3, 'premium', 'revenuecat', 'pagó');
  perform pg_temp.want(5, 'gold', 'beta', 'vigente');

  -- La misma cuenta no recibe otro mes.
  perform public.beta_gold_set(true);
  update public.app_config set value = value || '{"max_users": 99}' where key = 'beta_gold';
  update auth.users set email_confirmed_at = null where id = pg_temp.uid(2);
  update auth.users set email_confirmed_at = now() where id = pg_temp.uid(2);
  perform pg_temp.want(2, 'free', null, 'segundo mes');

  -- Config rota: la cuenta se crea igual, en Free.
  update public.app_config set value = value || '{"days": "x"}' where key = 'beta_gold';
  perform pg_temp.signup(7, true);
  perform pg_temp.want(7, 'free', null, 'config rota');
end $$;

select 'BETA_GOLD_DB_TEST_OK' as result;
rollback;
