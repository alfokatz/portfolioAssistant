-- Porty agente, F2: registro de acciones ("Lo que hizo Porty") y deshacer.
-- Spec: docs/superpowers/specs/2026-12-09-porty-agente-base.md (F2).
--
-- Una fila por acción que el usuario aprobó y la app ejecutó. `undo` guarda
-- el inverso (la app lo captura antes de escribir). El usuario inserta y lee
-- las suyas; NO hay update ni delete directos: marcar "deshecho" va por
-- `porty_action_mark_undone`, que respeta la ventana `undo_until`.
--
-- Retención: 365 días (`porty_actions_purge`, cron diario).
-- Idempotente: se puede volver a correr.

create table if not exists public.porty_actions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  conversation_id uuid,
  turn_id text check (turn_id is null or char_length(turn_id) between 8 and 64),
  proposal_id text not null check (char_length(proposal_id) <= 64),
  batch_id uuid,
  kind text not null check (kind in ('buy', 'sell', 'delete', 'alert', 'watch', 'manage')),
  op text check (op is null or op ~ '^[a-z_]{2,40}$'),               -- ManageOp.wire
  label_key text not null check (label_key ~ '^[a-z0-9_]{3,80}$'),   -- texto i18n, nunca texto libre
  label_args jsonb not null default '{}'::jsonb check (pg_column_size(label_args) <= 1024),
  target_ref jsonb not null default '{}'::jsonb check (pg_column_size(target_ref) <= 1024),
  undo jsonb check (undo is null or pg_column_size(undo) <= 4096),
  undo_until timestamptz,
  status text not null default 'done' check (status in ('done', 'undone', 'undo_failed')),
  created_at timestamptz not null default now(),
  undone_at timestamptz,
  unique (user_id, proposal_id)
);

create index if not exists porty_actions_user_created_idx
  on public.porty_actions (user_id, created_at desc);

alter table public.porty_actions enable row level security;

drop policy if exists "porty_actions select own" on public.porty_actions;
create policy "porty_actions select own" on public.porty_actions
  for select to authenticated using (user_id = auth.uid());

-- Una fila nueva siempre nace 'done' y sin fecha de deshecho: el estado
-- cambia solo por la RPC.
drop policy if exists "porty_actions insert own" on public.porty_actions;
create policy "porty_actions insert own" on public.porty_actions
  for insert to authenticated
  with check (user_id = auth.uid() and status = 'done' and undone_at is null);

-- Los default privileges de Supabase le dan todo a anon/authenticated: se
-- revoca y se deja solo select e insert (sin update ni delete directos).
revoke all on public.porty_actions from public, anon, authenticated;
grant select, insert on public.porty_actions to authenticated;
grant select, insert, update, delete on public.porty_actions to service_role;

-- Marca una acción propia como deshecha (p_ok) o con el deshacer fallido
-- (not p_ok). Solo mientras esté 'done' y dentro de la ventana `undo_until`.
create or replace function public.porty_action_mark_undone(p_id uuid, p_ok boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_updated int;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  update public.porty_actions
  set status = case when p_ok then 'undone' else 'undo_failed' end,
      undone_at = case when p_ok then now() else undone_at end
  where id = p_id
    and user_id = v_uid
    and status = 'done'
    and undo_until is not null
    and undo_until > now();
  get diagnostics v_updated = row_count;
  if v_updated = 0 then
    raise exception 'porty_action_not_undoable';
  end if;
end;
$$;

revoke all on function public.porty_action_mark_undone(uuid, boolean) from public, anon;
grant execute on function public.porty_action_mark_undone(uuid, boolean) to authenticated, service_role;

-- Retención: 365 días.
create or replace function public.porty_actions_purge()
returns integer
language sql
security definer
set search_path = public
as $$
  with gone as (
    delete from public.porty_actions
    where created_at < now() - interval '365 days'
    returning 1
  )
  select count(*)::int from gone;
$$;

revoke all on function public.porty_actions_purge() from public, anon, authenticated;
grant execute on function public.porty_actions_purge() to service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('porty-actions-retention', '31 6 * * *', $c$select public.porty_actions_purge()$c$);
  end if;
end $$;
