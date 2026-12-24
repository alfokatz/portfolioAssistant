-- Test de 20261209100100_porty_actions.sql (Porty agente, F2): registro de
-- acciones y deshacer. RLS entre dos usuarios, sin update ni delete directos,
-- alta solo en 'done', ventana de deshacer, retención de 365 días.
--
-- Corre contra una base con las migraciones aplicadas (supabase start, o un
-- Postgres con los stubs de auth/vault/roles). Si termina, imprime
-- PORTY_ACTIONS_DB_TEST_OK.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/porty_actions_db_test.sql
--
-- Todo corre dentro de una transacción que se deshace al final.

begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000ac701', 'act-a@test.local'),
  ('00000000-0000-0000-0000-0000000ac702', 'act-b@test.local');

do $$
begin
  if not (select relrowsecurity from pg_class where oid = 'public.porty_actions'::regclass) then
    raise exception 'porty_actions sin RLS';
  end if;
  if has_table_privilege('authenticated', 'public.porty_actions', 'update')
     or has_table_privilege('authenticated', 'public.porty_actions', 'delete')
     or has_table_privilege('anon', 'public.porty_actions', 'select') then
    raise exception 'permisos de porty_actions demasiado amplios';
  end if;
  if has_function_privilege('anon', 'public.porty_action_mark_undone(uuid, boolean)', 'execute')
     or has_function_privilege('authenticated', 'public.porty_actions_purge()', 'execute') then
    raise exception 'RPC ejecutable por quien no debe';
  end if;
end $$;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000ac701","role":"authenticated"}';

-- A registra tres acciones (user_id sale de auth.uid()).
insert into public.porty_actions
  (proposal_id, turn_id, kind, op, label_key, label_args, target_ref, undo, undo_until, batch_id)
values
  ('prop-0001', 'turn-0001-aaaa', 'buy', null, 'action_label_buy',
   '{"ticker": "VOO", "qty": "3"}', '{"position_id": "p1"}',
   '{"v": 1, "op": "delete_position", "position_id": "p1", "expect": {"ticker": "VOO"}}',
   now() + interval '7 days', gen_random_uuid()),
  ('prop-0002', 'turn-0001-aaaa', 'alert', null, 'action_label_alert', '{}', '{}',
   '{"v": 1, "op": "delete_alert"}', now() + interval '7 days', null),
  ('prop-0003', null, 'sell', null, 'action_label_sell', '{}', '{}', null, null, null);

do $$
begin
  if (select count(*) from public.porty_actions) <> 3 then
    raise exception 'A tendría que ver sus 3 acciones';
  end if;
  if exists (select 1 from public.porty_actions where user_id <> auth.uid()) then
    raise exception 'user_id no salió de auth.uid()';
  end if;
  if exists (select 1 from public.porty_actions where status <> 'done' or undone_at is not null) then
    raise exception 'las acciones nuevas nacen done';
  end if;

  -- Un proposal_id no se registra dos veces para el mismo usuario.
  begin
    insert into public.porty_actions (proposal_id, kind, label_key) values ('prop-0001', 'buy', 'action_label_buy');
    raise exception 'aceptó el mismo proposal_id dos veces';
  exception when unique_violation then null;
  end;

  -- label_key es una clave i18n, nunca texto libre.
  begin
    insert into public.porty_actions (proposal_id, kind, label_key) values ('prop-0004', 'buy', 'Compré 3 VOO!');
    raise exception 'aceptó texto libre en label_key';
  exception when check_violation then null;
  end;
  begin
    insert into public.porty_actions (proposal_id, kind, label_key) values ('prop-0005', 'transfer', 'action_label_x');
    raise exception 'aceptó un kind inválido';
  exception when check_violation then null;
  end;
  begin
    insert into public.porty_actions (proposal_id, kind, label_key, op) values ('prop-0006', 'manage', 'action_label_x', 'Bad Op');
    raise exception 'aceptó un op inválido';
  exception when check_violation then null;
  end;
  begin
    insert into public.porty_actions (proposal_id, kind, label_key, undo)
      values ('prop-0007', 'manage', 'action_label_x', jsonb_build_object('pad', repeat('x', 5000)));
    raise exception 'aceptó un undo de más de 4 KB';
  exception when check_violation then null;
  end;

  -- No se puede registrar nada como ya deshecho ni a nombre de otro.
  begin
    insert into public.porty_actions (proposal_id, kind, label_key, status) values ('prop-0008', 'buy', 'action_label_x', 'undone');
    raise exception 'aceptó una acción nacida undone';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.porty_actions (user_id, proposal_id, kind, label_key)
      values ('00000000-0000-0000-0000-0000000ac702', 'prop-0009', 'buy', 'action_label_x');
    raise exception 'A registró una acción a nombre de B';
  exception when insufficient_privilege then null;
  end;

  -- Sin update ni delete directos.
  begin
    update public.porty_actions set status = 'undone';
    raise exception 'la app pudo hacer update directo';
  exception when insufficient_privilege then null;
  end;
  begin
    delete from public.porty_actions;
    raise exception 'la app pudo hacer delete directo';
  exception when insufficient_privilege then null;
  end;
end $$;

-- Deshacer: dentro de la ventana, una vez, solo lo propio.
do $$
declare
  v_buy uuid := (select id from public.porty_actions where proposal_id = 'prop-0001');
  v_sell uuid := (select id from public.porty_actions where proposal_id = 'prop-0003');
  v_alert uuid := (select id from public.porty_actions where proposal_id = 'prop-0002');
begin
  perform public.porty_action_mark_undone(v_buy, true);
  if not exists (select 1 from public.porty_actions where id = v_buy and status = 'undone' and undone_at is not null) then
    raise exception 'no quedó marcada como undone';
  end if;

  -- Ya deshecha: no se vuelve a deshacer.
  begin
    perform public.porty_action_mark_undone(v_buy, true);
    raise exception 'dejó deshacer dos veces';
  exception when raise_exception then
    if sqlerrm <> 'porty_action_not_undoable' then raise; end if;
  end;

  -- Sin ventana (no deshacible): falla.
  begin
    perform public.porty_action_mark_undone(v_sell, true);
    raise exception 'dejó deshacer una acción sin undo_until';
  exception when raise_exception then
    if sqlerrm <> 'porty_action_not_undoable' then raise; end if;
  end;

  -- El deshacer fallido queda registrado, sin fecha de deshecho.
  perform public.porty_action_mark_undone(v_alert, false);
  if not exists (select 1 from public.porty_actions where id = v_alert and status = 'undo_failed' and undone_at is null) then
    raise exception 'el deshacer fallido tendría que quedar undo_failed';
  end if;
end $$;

-- Ventana vencida: no se deshace.
reset role;
update public.porty_actions set undo_until = now() - interval '1 minute' where proposal_id = 'prop-0003';
insert into public.porty_actions (user_id, proposal_id, kind, label_key, undo, undo_until)
  values ('00000000-0000-0000-0000-0000000ac701', 'prop-0010', 'watch', 'action_label_watch', '{"v":1,"op":"unwatch"}',
          now() - interval '1 minute');
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000ac701","role":"authenticated"}';
do $$
begin
  begin
    perform public.porty_action_mark_undone((select id from public.porty_actions where proposal_id = 'prop-0010'), true);
    raise exception 'dejó deshacer con la ventana vencida';
  exception when raise_exception then
    if sqlerrm <> 'porty_action_not_undoable' then raise; end if;
  end;
end $$;

-- B: no ve nada de A, no puede deshacer lo de A.
reset role;
insert into public.porty_actions (user_id, proposal_id, kind, label_key, undo, undo_until)
  values ('00000000-0000-0000-0000-0000000ac702', 'prop-b-01', 'watch', 'action_label_watch', '{"v":1,"op":"unwatch"}',
          now() + interval '7 days');
insert into public.porty_actions (user_id, proposal_id, kind, label_key, undo, undo_until)
  values ('00000000-0000-0000-0000-0000000ac701', 'prop-0011', 'watch', 'action_label_watch', '{"v":1,"op":"unwatch"}',
          now() + interval '7 days');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000ac702","role":"authenticated"}';
do $$
begin
  if (select count(*) from public.porty_actions) <> 1
     or (select proposal_id from public.porty_actions) <> 'prop-b-01' then
    raise exception 'B tendría que ver solo su acción';
  end if;
  begin
    perform public.porty_action_mark_undone((select id from public.porty_actions limit 1), true);
  exception when others then
    raise exception 'B no pudo deshacer lo suyo: %', sqlerrm;
  end;
end $$;
reset role;
do $$
declare
  v_a uuid := (select id from public.porty_actions where proposal_id = 'prop-0011');
begin
  set local role authenticated;
  set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000ac702","role":"authenticated"}';
  begin
    perform public.porty_action_mark_undone(v_a, true);
    raise exception 'B deshizo una acción de A';
  exception when raise_exception then
    if sqlerrm <> 'porty_action_not_undoable' then raise; end if;
  end;
  reset role;
  if (select status from public.porty_actions where id = v_a) <> 'done' then
    raise exception 'la acción de A cambió de estado';
  end if;
end $$;

-- Sin sesión (anon): nada.
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
do $$
begin
  begin
    perform id from public.porty_actions;
    raise exception 'anon pudo leer porty_actions';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

-- Retención: 365 días.
update public.porty_actions set created_at = now() - interval '366 days' where proposal_id = 'prop-0002';
update public.porty_actions set created_at = now() - interval '300 days' where proposal_id = 'prop-0003';
do $$
begin
  if public.porty_actions_purge() <> 1 then
    raise exception 'el purge tendría que borrar solo la de 366 días';
  end if;
  if exists (select 1 from public.porty_actions where proposal_id = 'prop-0002')
     or not exists (select 1 from public.porty_actions where proposal_id = 'prop-0003') then
    raise exception 'el purge borró lo que no debía';
  end if;
end $$;

-- Borrar el usuario borra sus acciones (cascade).
delete from auth.users where id = '00000000-0000-0000-0000-0000000ac701';
do $$
begin
  if exists (select 1 from public.porty_actions where user_id = '00000000-0000-0000-0000-0000000ac701') then
    raise exception 'quedaron acciones del usuario borrado';
  end if;
  if not exists (select 1 from public.porty_actions where user_id = '00000000-0000-0000-0000-0000000ac702') then
    raise exception 'el borrado de A tocó las de B';
  end if;
end $$;

select 'PORTY_ACTIONS_DB_TEST_OK' as result;

rollback;
