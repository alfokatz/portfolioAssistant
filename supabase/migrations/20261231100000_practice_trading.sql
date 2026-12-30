-- Operar en práctica: órdenes en la cuenta DEMO de eToro (dinero virtual).
-- Spec: docs/superpowers/specs/2026-12-30-operar-en-practica-etoro.md
--
-- Nada de esto toca `positions` ni `closed_positions`: la práctica nunca se
-- mezcla con la cartera del usuario. Escribe solo la edge function
-- `practice-trade` (service role); la app lee lo suyo.
--
-- Nace apagado (`app_config.practice_trading`). Para prenderlo a alguien:
--
--   update public.app_config
--      set value = '{"percent": 0, "users": ["<uuid>"]}'::jsonb, updated_at = now()
--    where key = 'practice_trading';

-- ---------------------------------------------------------------------------
-- Conexión con la cuenta demo
-- ---------------------------------------------------------------------------

create table if not exists public.practice_connections (
  user_id uuid primary key references auth.users (id) on delete cascade,
  etoro_sub text,
  status text not null default 'connected'
    check (status in ('connected', 'reconnect_required', 'disconnected')),
  granted_scopes text[] not null default '{}',
  connected_at timestamptz,
  -- Lease del refresco del token: rota, y dos refrescos a la vez se pisan.
  lock_until timestamptz,
  updated_at timestamptz not null default now()
);

-- Puntero al secreto de Vault, como `etoro_tokens`.
create table if not exists public.practice_tokens (
  user_id uuid primary key references auth.users (id) on delete cascade,
  vault_secret_id uuid not null,
  updated_at timestamptz not null default now()
);

create table if not exists public.practice_oauth_states (
  state text primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  code_verifier text not null,
  nonce text not null,
  auth_code text,
  completion_hash text,
  created_at timestamptz not null default now()
);
create unique index if not exists practice_oauth_states_completion_hash_idx
  on public.practice_oauth_states (completion_hash)
  where completion_hash is not null;

-- ---------------------------------------------------------------------------
-- Órdenes
-- ---------------------------------------------------------------------------

create table if not exists public.practice_orders (
  -- Viaja a eToro como `x-request-id`: con él se busca la orden si se perdió
  -- la respuesta.
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  client_request_id uuid not null,
  origin text not null check (origin in ('screen', 'chat')),
  side text not null check (side in ('buy', 'sell')),
  ticker text not null,
  company_name text,
  instrument_id bigint not null,
  -- Compra: el monto. Venta: qué compra se cierra y cuántas unidades (null =
  -- toda), con las que tenía antes para saber si se ejecutó.
  amount_usd numeric check (amount_usd > 0),
  position_id text,
  units numeric check (units > 0),
  units_before numeric,
  quote_price numeric not null check (quote_price > 0),
  quote_at timestamptz not null,
  -- Lo demás que se mostró: {estimatedUnits, cashAfterUsd, weightAfterPct,
  -- estimatedCostUsd}.
  preview jsonb not null default '{}'::jsonb,
  status text not null default 'previewed'
    check (status in ('previewed', 'cancelled', 'expired', 'submitting', 'accepted',
                      'unknown', 'filled', 'rejected', 'unresolved')),
  reject_reason text,
  etoro_order_id text,
  etoro_position_id text,
  filled_price numeric,
  filled_units numeric,
  expires_at timestamptz not null,
  created_at timestamptz not null default now(),
  submitted_at timestamptz,
  resolved_at timestamptz,
  unique (user_id, client_request_id),
  check ((side = 'buy' and amount_usd is not null and position_id is null)
      or (side = 'sell' and position_id is not null and units_before is not null))
);

create index if not exists practice_orders_user_created_idx
  on public.practice_orders (user_id, created_at desc);

-- UNA orden en vuelo por usuario, garantizado por la base.
create unique index if not exists practice_orders_one_in_flight_idx
  on public.practice_orders (user_id)
  where status in ('submitting', 'accepted', 'unknown');

-- ---------------------------------------------------------------------------
-- RLS y permisos
-- ---------------------------------------------------------------------------

alter table public.practice_connections enable row level security;
alter table public.practice_tokens enable row level security;
alter table public.practice_oauth_states enable row level security;
alter table public.practice_orders enable row level security;

drop policy if exists "Users read own practice connection" on public.practice_connections;
create policy "Users read own practice connection" on public.practice_connections
  for select using (auth.uid() = user_id);

drop policy if exists "Users read own practice orders" on public.practice_orders;
create policy "Users read own practice orders" on public.practice_orders
  for select using (auth.uid() = user_id);

revoke all on public.practice_connections, public.practice_tokens,
  public.practice_oauth_states, public.practice_orders from public, anon, authenticated;
grant select on public.practice_connections, public.practice_orders to authenticated;
grant select, insert, update, delete on public.practice_connections, public.practice_tokens,
  public.practice_oauth_states, public.practice_orders to service_role;

-- ---------------------------------------------------------------------------
-- Interruptor
-- ---------------------------------------------------------------------------

insert into public.app_config (key, value)
values ('practice_trading', '{"percent": 0, "users": []}'::jsonb)
on conflict (key) do nothing;

create or replace function public.practice_trading_on(p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public._rollout_on('practice_trading', p_user_id);
$$;

-- ---------------------------------------------------------------------------
-- Tokens en Vault (espejo de etoro_tokens_*)
-- ---------------------------------------------------------------------------

create or replace function public.practice_tokens_save(p_user_id uuid, p_payload text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_secret_id uuid;
begin
  select vault_secret_id into v_secret_id
  from public.practice_tokens where user_id = p_user_id
  for update;

  if v_secret_id is null then
    v_secret_id := vault.create_secret(
      p_payload,
      'practice_tokens_' || p_user_id::text,
      'eToro OAuth tokens (demo account)'
    );
    insert into public.practice_tokens (user_id, vault_secret_id)
    values (p_user_id, v_secret_id);
  else
    perform vault.update_secret(v_secret_id, p_payload);
    update public.practice_tokens set updated_at = now() where user_id = p_user_id;
  end if;
end;
$$;

create or replace function public.practice_tokens_read(p_user_id uuid)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select s.decrypted_secret
  from public.practice_tokens t
  join vault.decrypted_secrets s on s.id = t.vault_secret_id
  where t.user_id = p_user_id;
$$;

-- true si este pedido se quedó con el lease del refresco.
create or replace function public.practice_try_lock(p_user_id uuid, p_seconds int)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.practice_connections
     set lock_until = now() + make_interval(secs => p_seconds)
   where user_id = p_user_id and (lock_until is null or lock_until < now());
  return found;
end;
$$;

create or replace function public.practice_unlock(p_user_id uuid)
returns void
language sql
security definer
set search_path = public
as $$
  update public.practice_connections set lock_until = null where user_id = p_user_id;
$$;

-- Borra los tokens. Una orden en vuelo ya no se puede consultar: queda "sin
-- confirmar" en vez de bloquear para siempre.
create or replace function public.practice_disconnect(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_secret_id uuid;
begin
  delete from public.practice_tokens where user_id = p_user_id
  returning vault_secret_id into v_secret_id;
  if v_secret_id is not null then
    delete from vault.secrets where id = v_secret_id;
  end if;
  update public.practice_connections
     set status = 'disconnected', lock_until = null, updated_at = now()
   where user_id = p_user_id;
  update public.practice_orders
     set status = 'unresolved', resolved_at = now()
   where user_id = p_user_id and status in ('submitting', 'accepted', 'unknown');
  update public.practice_orders
     set status = 'cancelled', resolved_at = now()
   where user_id = p_user_id and status = 'previewed';
end;
$$;

-- ---------------------------------------------------------------------------
-- Órdenes: tomar una vez y resolver
-- ---------------------------------------------------------------------------

-- Pasa el borrador a `submitting` UNA sola vez. Devuelve qué pasó:
--   claimed    → el que recibe esto, y solo ese, manda la orden
--   in_flight  → ya hay otra en curso
--   daily_limit
--   not_claimable → vencido, cancelado, ya mandado o de otro usuario
create or replace function public.practice_order_claim(
  p_user_id uuid,
  p_order_id uuid,
  p_daily_limit int
)
returns text
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Serializa las confirmaciones del mismo usuario (el tope diario se cuenta
  -- acá adentro).
  perform pg_advisory_xact_lock(hashtextextended('practice_order:' || p_user_id::text, 0));

  if not exists (
    select 1 from public.practice_orders
    where id = p_order_id and user_id = p_user_id
      and status = 'previewed' and expires_at > now()
  ) then
    return 'not_claimable';
  end if;

  if exists (
    select 1 from public.practice_orders
    where user_id = p_user_id and status in ('submitting', 'accepted', 'unknown')
  ) then
    return 'in_flight';
  end if;

  if (select count(*) from public.practice_orders
      where user_id = p_user_id and submitted_at > now() - interval '24 hours') >= p_daily_limit then
    return 'daily_limit';
  end if;

  update public.practice_orders
     set status = 'submitting', submitted_at = now()
   where id = p_order_id;
  return 'claimed';
end;
$$;

-- Cambia el estado solo si la transición existe. Devuelve false si no (por
-- ejemplo, otro pedido ya la resolvió): un estado final nunca se pisa.
create or replace function public.practice_order_transition(
  p_user_id uuid,
  p_order_id uuid,
  p_to text,
  p_fields jsonb default '{}'::jsonb
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.practice_orders o
     set status = p_to,
         reject_reason = coalesce(p_fields->>'reject_reason', o.reject_reason),
         etoro_order_id = coalesce(p_fields->>'etoro_order_id', o.etoro_order_id),
         etoro_position_id = coalesce(p_fields->>'etoro_position_id', o.etoro_position_id),
         filled_price = coalesce((p_fields->>'filled_price')::numeric, o.filled_price),
         filled_units = coalesce((p_fields->>'filled_units')::numeric, o.filled_units),
         resolved_at = case
           when p_to in ('filled', 'rejected', 'unresolved', 'cancelled', 'expired') then now()
           else o.resolved_at end
   where o.id = p_order_id and o.user_id = p_user_id
     and case o.status
           when 'previewed' then p_to in ('cancelled', 'expired')
           when 'submitting' then p_to in ('accepted', 'rejected', 'unknown')
           when 'accepted' then p_to in ('filled', 'rejected', 'unresolved')
           when 'unknown' then p_to in ('filled', 'rejected', 'unresolved')
           -- Si eToro contesta más tarde, vale lo que diga.
           when 'unresolved' then p_to in ('filled', 'rejected')
           else false
         end;
  return found;
end;
$$;

revoke all on function
  public.practice_trading_on(uuid),
  public.practice_tokens_save(uuid, text),
  public.practice_tokens_read(uuid),
  public.practice_try_lock(uuid, int),
  public.practice_unlock(uuid),
  public.practice_disconnect(uuid),
  public.practice_order_claim(uuid, uuid, int),
  public.practice_order_transition(uuid, uuid, text, jsonb)
from public, anon, authenticated;
grant execute on function
  public.practice_trading_on(uuid),
  public.practice_tokens_save(uuid, text),
  public.practice_tokens_read(uuid),
  public.practice_try_lock(uuid, int),
  public.practice_unlock(uuid),
  public.practice_disconnect(uuid),
  public.practice_order_claim(uuid, uuid, int),
  public.practice_order_transition(uuid, uuid, text, jsonb)
to service_role;

-- ---------------------------------------------------------------------------
-- Borrado de cuenta: también el secreto de la práctica. El resto es igual a
-- 20261106200000_account_purge_optional_tables.sql.
-- ---------------------------------------------------------------------------

create or replace function public._account_purge_before_delete()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid text := old.id::text;
  v_ids text[] := array[old.id::text, upper(old.id::text)];
  v_tier text;
begin
  -- a) Secretos de Vault: los apuntados por las tablas puntero y los
  --    huérfanos con el nombre del usuario (fallas viejas a mitad de un save).
  delete from vault.secrets
  where id in (
          select vault_secret_id from public.binance_keys where user_id = old.id
          union all
          select vault_secret_id from public.etoro_tokens where user_id = old.id
          union all
          select vault_secret_id from public.snaptrade_users where user_id = old.id
          union all
          select vault_secret_id from public.practice_tokens where user_id = old.id
        )
     or name in ('binance_keys_' || v_uid, 'etoro_tokens_' || v_uid, 'snaptrade_user_' || v_uid,
                 'practice_tokens_' || v_uid);

  -- b) Log del webhook de RevenueCat.
  if to_regclass('public.subscription_sync_log') is not null then
    delete from public.subscription_sync_log where user_id = any (v_ids);
  end if;

  -- c) Flags de rollout: sacar el uuid de `users` y `allow_users`, en todas
  --    las claves.
  if to_regclass('public.app_config') is not null then
    update public.app_config
    set value = jsonb_set(value, '{users}', (value->'users') - v_ids), updated_at = now()
    where jsonb_typeof(value->'users') = 'array' and (value->'users') ?| v_ids;

    update public.app_config
    set value = jsonb_set(value, '{allow_users}', (value->'allow_users') - v_ids), updated_at = now()
    where jsonb_typeof(value->'allow_users') = 'array' and (value->'allow_users') ?| v_ids;
  end if;

  -- d) Waitlist de la landing, solo con un mail verificable (si la tabla
  --    existe en este entorno).
  if to_regclass('public.waitlist') is not null
     and old.email is not null
     and (old.email_confirmed_at is not null
          or coalesce(old.raw_app_meta_data->>'provider', 'email') <> 'email') then
    delete from public.waitlist where email = lower(old.email);
  end if;

  -- e) Contador. El cascade de user_subscriptions corre después de este
  --    trigger, así que el plan todavía se puede leer. Un plan con otro
  --    nombre cuenta como free: el contador nunca frena un borrado.
  select tier into v_tier from public.user_subscriptions where user_id = old.id;
  insert into public.account_deletions_daily (day, tier, deletions)
  values (
    (now() at time zone 'utc')::date,
    case when v_tier in ('free', 'premium', 'gold') then v_tier else 'free' end,
    1
  )
  on conflict (day, tier) do update
    set deletions = public.account_deletions_daily.deletions + 1;

  return old;
end;
$$;

revoke all on function public._account_purge_before_delete() from public, anon, authenticated;
