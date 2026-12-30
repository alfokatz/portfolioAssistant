-- Gold gratis para quien se suma a la beta de TestFlight.
--
-- Mientras `app_config.beta_gold.enabled` está en true, las primeras
-- `max_users` cuentas NUEVAS que confirman su mail (o entran con Google/Apple)
-- quedan en Gold por `days` días. Después `beta_gold_expire()` (cron, cada
-- hora) las vuelve a Free. No toca datos: solo el plan.
--
-- Nace apagado. Se prende al abrir la beta y se apaga ANTES de publicar la app
-- (docs/runbooks/beta-gold.md):
--
--   select public.beta_gold_set(true);
--   select public.beta_gold_set(false);
--
-- Apagarlo no le saca el Gold a quien ya lo tiene.

insert into public.app_config (key, value)
values ('beta_gold', '{"enabled": false, "days": 30, "max_users": 200, "since": null}'::jsonb)
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- 1. A quién se le dio y hasta cuándo. Solo service role.
-- ---------------------------------------------------------------------------

create table if not exists public.beta_gold_grants (
  user_id uuid primary key references auth.users (id) on delete cascade,
  granted_at timestamptz not null default now(),
  expires_at timestamptz not null
);

alter table public.beta_gold_grants enable row level security;
revoke all on public.beta_gold_grants from public, anon, authenticated;
grant select, insert, update, delete on public.beta_gold_grants to service_role;

-- ---------------------------------------------------------------------------
-- 2. Dar Gold al confirmarse la cuenta.
--
-- Se espera a la confirmación para que altas con mails falsos no gasten el
-- cupo. Una cuenta creada antes de abrir la beta (`since`) no entra aunque
-- confirme después.
-- ---------------------------------------------------------------------------

create or replace function public._beta_gold_grant()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_cfg jsonb;
  v_expires timestamptz;
begin
  if new.email_confirmed_at is null then return new; end if;
  if tg_op = 'UPDATE' and old.email_confirmed_at is not null then return new; end if;

  select value into v_cfg from public.app_config where key = 'beta_gold';
  if (v_cfg ->> 'enabled')::boolean is not true
     or new.created_at < (v_cfg ->> 'since')::timestamptz
     or v_cfg ->> 'since' is null then
    return new;
  end if;

  -- De a uno: dos altas juntas no pueden pasarse del tope.
  perform pg_advisory_xact_lock(hashtext('beta_gold_grants'));
  if (select count(*) from public.beta_gold_grants) >= (v_cfg ->> 'max_users')::int then
    return new;
  end if;

  v_expires := now() + make_interval(days => (v_cfg ->> 'days')::int);
  insert into public.beta_gold_grants (user_id, expires_at)
  values (new.id, v_expires)
  on conflict (user_id) do nothing;
  if not found then return new; end if;

  -- Nunca pisa un plan que vino de otro lado.
  insert into public.user_subscriptions as s
    (user_id, tier, provider, status, current_period_end)
  values (new.id, 'gold', 'beta', 'active', v_expires)
  on conflict (user_id) do update
    set tier = 'gold', provider = 'beta', status = 'active',
        current_period_end = excluded.current_period_end, updated_at = now()
    where s.tier = 'free' and s.provider is null;
  return new;
exception when others then
  -- Una falla acá nunca puede impedir que alguien cree su cuenta.
  raise warning 'beta_gold: %', sqlerrm;
  return new;
end;
$$;

drop trigger if exists on_auth_user_beta_gold on auth.users;
create trigger on_auth_user_beta_gold
  after insert or update of email_confirmed_at on auth.users
  for each row execute function public._beta_gold_grant();

-- ---------------------------------------------------------------------------
-- 3. Volver a Free al vencer. Si mientras tanto pagó, `provider` ya no es
--    'beta' y no se toca.
-- ---------------------------------------------------------------------------

create or replace function public.beta_gold_expire()
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count int;
begin
  update public.user_subscriptions
     set tier = 'free', provider = null, status = 'active',
         current_period_end = null, updated_at = now()
   where provider = 'beta' and current_period_end <= now();
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Interruptor. Al prender anota desde cuándo valen las cuentas nuevas.
-- ---------------------------------------------------------------------------

create or replace function public.beta_gold_set(p_enabled boolean)
returns jsonb
language sql
security definer
set search_path = public
as $$
  update public.app_config
     set value = value || jsonb_build_object('enabled', p_enabled)
           || case when p_enabled and (value ->> 'enabled')::boolean is not true
                then jsonb_build_object('since', now()) else '{}'::jsonb end,
         updated_at = now()
   where key = 'beta_gold'
  returning value;
$$;

revoke all on function public._beta_gold_grant() from public, anon, authenticated;
revoke all on function public.beta_gold_expire() from public, anon, authenticated;
revoke all on function public.beta_gold_set(boolean) from public, anon, authenticated;
grant execute on function public.beta_gold_expire() to service_role;
grant execute on function public.beta_gold_set(boolean) to service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('beta-gold-expire', '11 * * * *', 'select public.beta_gold_expire()');
  end if;
end $$;
