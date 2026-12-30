-- Operar en la cuenta de eToro del usuario, real o demo. Reemplaza a
-- 20261231100000_practice_trading.sql (solo demo), que nunca se prendió:
-- renombra sus tablas y agrega de qué cuenta es cada conexión y cada orden.
--
-- Escribe solo la edge function `trading` (service role); la app lee lo suyo.
-- `positions` la sigue escribiendo la sincronización, nunca esto.
--
-- Nace apagado (`app_config.trading`). Para prenderlo a alguien:
--
--   update public.app_config
--      set value = '{"percent": 0, "users": ["<uuid>"]}'::jsonb, updated_at = now()
--    where key = 'trading';

do $$
declare
  t text;
begin
  foreach t in array array['connections', 'tokens', 'oauth_states', 'orders'] loop
    if to_regclass('public.practice_' || t) is not null
       and to_regclass('public.trading_' || t) is null then
      execute format('alter table public.%I rename to %I', 'practice_' || t, 'trading_' || t);
    end if;
  end loop;
end $$;

alter index if exists public.practice_oauth_states_completion_hash_idx
  rename to trading_oauth_states_completion_hash_idx;
alter index if exists public.practice_orders_user_created_idx
  rename to trading_orders_user_created_idx;
alter index if exists public.practice_orders_one_in_flight_idx
  rename to trading_orders_one_in_flight_idx;

-- Lo que ya hubiera era de la demo. Después, sin valor por defecto: quien
-- escribe tiene que decir de qué cuenta es.
alter table public.trading_connections
  add column if not exists environment text not null default 'demo'
    check (environment in ('real', 'demo'));
alter table public.trading_connections alter column environment drop default;
alter table public.trading_orders
  add column if not exists environment text not null default 'demo'
    check (environment in ('real', 'demo'));
alter table public.trading_orders alter column environment drop default;

-- RLS, permisos y el resto de las políticas viajan con la tabla.
drop policy if exists "Users read own practice connection" on public.trading_connections;
drop policy if exists "Users read own trading connection" on public.trading_connections;
create policy "Users read own trading connection" on public.trading_connections
  for select using (auth.uid() = user_id);
drop policy if exists "Users read own practice orders" on public.trading_orders;
drop policy if exists "Users read own trading orders" on public.trading_orders;
create policy "Users read own trading orders" on public.trading_orders
  for select using (auth.uid() = user_id);

delete from public.app_config where key = 'practice_trading';
insert into public.app_config (key, value)
values ('trading', '{"percent": 0, "users": []}'::jsonb)
on conflict (key) do nothing;

drop function if exists public.practice_trading_on(uuid);
drop function if exists public.practice_tokens_save(uuid, text);
drop function if exists public.practice_tokens_read(uuid);
drop function if exists public.practice_try_lock(uuid, int);
drop function if exists public.practice_unlock(uuid);
drop function if exists public.practice_disconnect(uuid);
drop function if exists public.practice_order_claim(uuid, uuid, int);
drop function if exists public.practice_order_transition(uuid, uuid, text, jsonb);

create or replace function public.trading_on(p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public._rollout_on('trading', p_user_id);
$$;

-- ---------------------------------------------------------------------------
-- Tokens en Vault (espejo de etoro_tokens_*)
-- ---------------------------------------------------------------------------

create or replace function public.trading_tokens_save(p_user_id uuid, p_payload text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_secret_id uuid;
begin
  select vault_secret_id into v_secret_id
  from public.trading_tokens where user_id = p_user_id
  for update;

  if v_secret_id is null then
    v_secret_id := vault.create_secret(
      p_payload,
      'trading_tokens_' || p_user_id::text,
      'eToro OAuth tokens (trading)'
    );
    insert into public.trading_tokens (user_id, vault_secret_id)
    values (p_user_id, v_secret_id);
  else
    perform vault.update_secret(v_secret_id, p_payload);
    update public.trading_tokens set updated_at = now() where user_id = p_user_id;
  end if;
end;
$$;

-- El refresco: pisa los tokens solo si siguen siendo los que leyó. Si no, en el
-- medio desconectó o conectó otra cuenta, y devuelve false.
create or replace function public.trading_tokens_replace(p_user_id uuid, p_stale_access text, p_payload text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_secret_id uuid;
begin
  select vault_secret_id into v_secret_id
  from public.trading_tokens where user_id = p_user_id
  for update;

  if v_secret_id is null or (
    select s.decrypted_secret::jsonb ->> 'accessToken'
    from vault.decrypted_secrets s where s.id = v_secret_id
  ) is distinct from p_stale_access then
    return false;
  end if;

  perform vault.update_secret(v_secret_id, p_payload);
  update public.trading_tokens set updated_at = now() where user_id = p_user_id;
  return true;
end;
$$;

create or replace function public.trading_tokens_read(p_user_id uuid)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select s.decrypted_secret
  from public.trading_tokens t
  join vault.decrypted_secrets s on s.id = t.vault_secret_id
  where t.user_id = p_user_id;
$$;

-- true si este pedido se quedó con el lease del refresco.
create or replace function public.trading_try_lock(p_user_id uuid, p_seconds int)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.trading_connections
     set lock_until = now() + make_interval(secs => p_seconds)
   where user_id = p_user_id and (lock_until is null or lock_until < now());
  return found;
end;
$$;

create or replace function public.trading_unlock(p_user_id uuid)
returns void
language sql
security definer
set search_path = public
as $$
  update public.trading_connections set lock_until = null where user_id = p_user_id;
$$;

-- Borra los tokens. Una orden en vuelo ya no se puede consultar: queda "sin
-- confirmar" en vez de bloquear para siempre.
create or replace function public.trading_disconnect(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_secret_id uuid;
begin
  delete from public.trading_tokens where user_id = p_user_id
  returning vault_secret_id into v_secret_id;
  if v_secret_id is not null then
    delete from vault.secrets where id = v_secret_id;
  end if;
  update public.trading_connections
     set status = 'disconnected', lock_until = null, updated_at = now()
   where user_id = p_user_id;
  update public.trading_orders
     set status = 'unresolved', resolved_at = now()
   where user_id = p_user_id and status in ('submitting', 'accepted', 'unknown');
  update public.trading_orders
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
create or replace function public.trading_order_claim(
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
  perform pg_advisory_xact_lock(hashtextextended('trading_order:' || p_user_id::text, 0));

  if not exists (
    select 1 from public.trading_orders
    where id = p_order_id and user_id = p_user_id
      and status = 'previewed' and expires_at > now()
  ) then
    return 'not_claimable';
  end if;

  if exists (
    select 1 from public.trading_orders
    where user_id = p_user_id and status in ('submitting', 'accepted', 'unknown')
  ) then
    return 'in_flight';
  end if;

  if (select count(*) from public.trading_orders
      where user_id = p_user_id and submitted_at > now() - interval '24 hours') >= p_daily_limit then
    return 'daily_limit';
  end if;

  update public.trading_orders
     set status = 'submitting', submitted_at = now()
   where id = p_order_id;
  return 'claimed';
end;
$$;

-- Cambia el estado solo si la transición existe. Devuelve false si no (por
-- ejemplo, otro pedido ya la resolvió): un estado final nunca se pisa.
create or replace function public.trading_order_transition(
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
  update public.trading_orders o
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
  public.trading_on(uuid),
  public.trading_tokens_save(uuid, text),
  public.trading_tokens_replace(uuid, text, text),
  public.trading_tokens_read(uuid),
  public.trading_try_lock(uuid, int),
  public.trading_unlock(uuid),
  public.trading_disconnect(uuid),
  public.trading_order_claim(uuid, uuid, int),
  public.trading_order_transition(uuid, uuid, text, jsonb)
from public, anon, authenticated;
grant execute on function
  public.trading_on(uuid),
  public.trading_tokens_save(uuid, text),
  public.trading_tokens_replace(uuid, text, text),
  public.trading_tokens_read(uuid),
  public.trading_try_lock(uuid, int),
  public.trading_unlock(uuid),
  public.trading_disconnect(uuid),
  public.trading_order_claim(uuid, uuid, int),
  public.trading_order_transition(uuid, uuid, text, jsonb)
to service_role;

-- ---------------------------------------------------------------------------
-- Borrado de cuenta: también el secreto de operar. El resto es igual a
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
          select vault_secret_id from public.trading_tokens where user_id = old.id
        )
     or name in ('binance_keys_' || v_uid, 'etoro_tokens_' || v_uid, 'snaptrade_user_' || v_uid,
                 'trading_tokens_' || v_uid);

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
