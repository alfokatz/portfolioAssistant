-- Test de 20261209110000_porty_why_moved.sql (ola 3a, B1): columnas, vista,
-- entrega con titulares, siembra de big_move y flags.
-- Si termina, imprime PORTY_WHY_MOVED_DB_TEST_OK.
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/porty_why_moved_db_test.sql
begin;

-- Este test parte de los interruptores apagados (20261225100000 los prende).
update public.app_config set value = jsonb_set(value, '{percent}', '0')
 where key = 'daily_brief' or key like 'porty\_%';

create function pg_temp.err_of(p_sql text) returns text[] language plpgsql as $$
declare v_msg text;
begin execute p_sql; return null;
exception when others then get stacked diagnostics v_msg = message_text; return array[v_msg, sqlstate];
end; $$;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000e1001', 'wm-a@test.local'),
  ('00000000-0000-0000-0000-0000000e1002', 'wm-b@test.local');
update public.user_subscriptions set tier = 'premium', status = 'active'
  where user_id in ('00000000-0000-0000-0000-0000000e1001', '00000000-0000-0000-0000-0000000e1002');
update public.app_config set value = '{"percent": 100, "users": []}' where key = 'porty_heartbeat';

do $$
begin
  if (select count(*) from public.app_config where key in ('porty_why_moved','porty_xray','porty_dividends','porty_simulate','porty_chat_import')
        and value = '{"percent":0,"users":[]}'::jsonb) <> 5 then raise exception 'flags mal sembrados'; end if;
  -- Siembra: big_move una sola vez.
  perform public.porty_watch_seed('00000000-0000-0000-0000-0000000e1001');
  perform public.porty_watch_seed('00000000-0000-0000-0000-0000000e1001');
  if (select count(*) from public.porty_watch_items where user_id = '00000000-0000-0000-0000-0000000e1001'
      and check_kind = 'big_move' and params = '{"threshold": 5}'::jsonb and reason_key = 'default_big_move') <> 1 then
    raise exception 'big_move no se sembró exactamente una vez';
  end if;
  -- Contexto: why_moved sigue al flag.
  if (public.agent_heartbeat_context('00000000-0000-0000-0000-0000000e1001') ->> 'why_moved')::boolean is not false then
    raise exception 'why_moved tenía que ser false con el flag en 0';
  end if;
  update public.app_config set value = '{"percent": 0, "users": ["00000000-0000-0000-0000-0000000e1001"]}' where key = 'porty_why_moved';
  if (public.agent_heartbeat_context('00000000-0000-0000-0000-0000000e1001') ->> 'why_moved')::boolean is not true
     or (public.agent_heartbeat_context('00000000-0000-0000-0000-0000000e1002') ->> 'why_moved')::boolean is not false then
    raise exception 'why_moved no sigue al flag por usuario';
  end if;
end $$;

-- Entrega con titulares.
do $$
declare
  v_run uuid; v_msg public.porty_messages; e text[];
  hl jsonb := '[{"id":"h2","title":"Nvidia cae tras reportes de restricciones","source":"Reuters","url":"https://www.reuters.com/x","published_at":"2026-12-09T14:32:00Z"}]';
begin
  insert into public.porty_runs (user_id, kind, source_id, due_at, status)
  values ('00000000-0000-0000-0000-0000000e1001', 'heartbeat', '00000000-0000-0000-0000-0000000e1001', now(), 'running')
  returning id into v_run;
  perform public.agent_deliver(v_run, jsonb_build_object('title','NVDA hoy','body','NVDA bajó 6,1 % hoy.','language','es',
    'variant','why_moved','headlines',hl,'ai_ordered',true,
    'chips','[{"kind":"open","route":"portfolio","label_key":"next_step_open_portfolio"}]'::jsonb), null);
  select * into v_msg from public.porty_messages where run_id = v_run;
  if v_msg.variant <> 'why_moved' or v_msg.headlines <> hl or v_msg.ai_ordered is not true or jsonb_array_length(v_msg.chips) <> 1 then
    raise exception 'entrega mal: %', v_msg;
  end if;
  -- Mensaje común: defaults.
  insert into public.porty_runs (user_id, kind, source_id, due_at, status)
  values ('00000000-0000-0000-0000-0000000e1001', 'heartbeat', '00000000-0000-0000-0000-0000000e1001', now() + interval '1 day', 'running')
  returning id into v_run;
  perform public.agent_deliver(v_run, '{"title":"x","body":"y"}'::jsonb, null);
  select * into v_msg from public.porty_messages where run_id = v_run;
  if v_msg.variant is not null or v_msg.headlines <> '[]'::jsonb or v_msg.ai_ordered is not false then raise exception 'defaults mal: %', v_msg; end if;
  -- Titulares inválidos: enlace no https, más de 3.
  insert into public.porty_runs (user_id, kind, source_id, due_at, status)
  values ('00000000-0000-0000-0000-0000000e1001', 'heartbeat', '00000000-0000-0000-0000-0000000e1001', now() + interval '2 day', 'running')
  returning id into v_run;
  e := pg_temp.err_of(format($q$select public.agent_deliver(%L, '{"title":"x","body":"y","headlines":[{"title":"t","url":"javascript:alert(1)"}]}'::jsonb)$q$, v_run));
  if e is null or e[1] <> 'invalid_headlines' then raise exception 'aceptó un enlace no https: %', e; end if;
  e := pg_temp.err_of(format($q$select public.agent_deliver(%L, jsonb_build_object('title','x','body','y','headlines',
    (select jsonb_agg(jsonb_build_object('title','t','url','https://a.com/'||g)) from generate_series(1,4) g)))$q$, v_run));
  if e is null or e[1] <> 'invalid_headlines' then raise exception 'aceptó más de 3 titulares: %', e; end if;
end $$;

-- Vista: expone las columnas y no filas ajenas.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000e1002","role":"authenticated"}';
do $$
begin
  if (select count(*) from public.porty_inbox) <> 0 then raise exception 'la bandeja mostró filas ajenas'; end if;
  perform variant, headlines, ai_ordered from public.porty_inbox;
end $$;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000e1001","role":"authenticated"}';
do $$
begin
  if (select count(*) from public.porty_inbox where variant = 'why_moved' and jsonb_array_length(headlines) = 1) <> 1 then
    raise exception 'la vista no expone variant/headlines';
  end if;
end $$;
reset role;

select 'PORTY_WHY_MOVED_DB_TEST_OK' as result;
rollback;
