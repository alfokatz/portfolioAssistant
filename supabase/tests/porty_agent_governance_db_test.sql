-- Test de 20261209100500_porty_agent_governance.sql (Porty agente, F7b-2):
--   - topes por plan de los avisos de Porty (plan_limits)
--   - preferencias porty_followup (default true) y porty_heartbeat (default false)
--   - kinds nuevos del outbox
--   - agent_push_budget (heartbeat, 7 días) y agent_followup_push_status (pedidos, 24 h)
--   - push_dispatch_context: porty_heartbeat_7d / porty_heartbeat_cap y defaults
--   - permisos: solo service_role ejecuta las RPCs
--
-- Corre contra una base con las migraciones aplicadas. Si termina, imprime
-- PORTY_AGENT_GOVERNANCE_DB_TEST_OK.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/porty_agent_governance_db_test.sql
--
-- Todo corre dentro de una transacción que se deshace al final.

begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000c5001', 'gov-free@test.local'),
  ('00000000-0000-0000-0000-0000000c5002', 'gov-premium@test.local'),
  ('00000000-0000-0000-0000-0000000c5003', 'gov-gold@test.local');

update public.user_subscriptions set tier = 'premium', status = 'active'
  where user_id = '00000000-0000-0000-0000-0000000c5002';
update public.user_subscriptions set tier = 'gold', status = 'active'
  where user_id = '00000000-0000-0000-0000-0000000c5003';

-- ── Topes por plan ──────────────────────────────────────────────────────────

do $$
begin
  if (select array_agg(agent_proactive_push_per_week order by tier) from public.plan_limits
      where tier in ('free', 'premium', 'gold')) <> array[1, 3, 2] then   -- free, gold, premium
    raise exception 'topes semanales mal: %', (select jsonb_object_agg(tier, agent_proactive_push_per_week) from public.plan_limits);
  end if;
  if exists (select 1 from public.plan_limits where tier in ('free', 'premium', 'gold') and agent_followup_push_per_day <> 3) then
    raise exception 'el tope diario de pedidos tiene que ser 3 en todos los planes';
  end if;
end $$;

-- ── Preferencias y kinds ────────────────────────────────────────────────────

insert into public.notification_preferences (user_id) values ('00000000-0000-0000-0000-0000000c5001');
do $$
begin
  if not (select porty_followup from public.notification_preferences
          where user_id = '00000000-0000-0000-0000-0000000c5001') then
    raise exception 'porty_followup tiene que arrancar en true (el usuario lo pidió)';
  end if;
  if (select porty_heartbeat from public.notification_preferences
      where user_id = '00000000-0000-0000-0000-0000000c5001') then
    raise exception 'porty_heartbeat tiene que arrancar en false (opt-in, H15)';
  end if;
end $$;

insert into public.notification_outbox (user_id, kind, dedupe_key, data) values
  ('00000000-0000-0000-0000-0000000c5001', 'porty_followup', 'porty:t1', '{}'),
  ('00000000-0000-0000-0000-0000000c5001', 'daily_brief', 'daily_brief:t1', '{}');   -- los viejos siguen
do $$
begin
  begin
    insert into public.notification_outbox (user_id, kind, dedupe_key)
    values ('00000000-0000-0000-0000-0000000c5001', 'porty_inventado', 'x');
    raise exception 'el check de kind dejó pasar un kind inventado';
  exception when check_violation then null;
  end;
end $$;
delete from public.notification_outbox where dedupe_key in ('porty:t1', 'daily_brief:t1');

-- ── agent_push_budget (heartbeat, 7 días) ───────────────────────────────────

do $$
declare
  b jsonb;
begin
  b := public.agent_push_budget('00000000-0000-0000-0000-0000000c5001');
  if b <> '{"ok": true, "cap": 1, "tier": "free", "used_7d": 0}'::jsonb then
    raise exception 'free sin avisos: %', b;
  end if;
  if (public.agent_push_budget('00000000-0000-0000-0000-0000000c5002') ->> 'cap')::int <> 2
     or (public.agent_push_budget('00000000-0000-0000-0000-0000000c5003') ->> 'cap')::int <> 3 then
    raise exception 'topes de premium (2) y gold (3)';
  end if;
end $$;

-- Uno enviado hace 8 días no cuenta; uno de hace 2 días sí.
insert into public.notification_log (user_id, outbox_id, kind, device_count, sent_at) values
  ('00000000-0000-0000-0000-0000000c5001', null, 'porty_heartbeat', 1, now() - interval '8 days'),
  ('00000000-0000-0000-0000-0000000c5001', null, 'porty_heartbeat', 1, now() - interval '2 days'),
  ('00000000-0000-0000-0000-0000000c5001', null, 'porty_followup', 1, now() - interval '1 day');   -- otro kind: no cuenta
do $$
declare
  b jsonb := public.agent_push_budget('00000000-0000-0000-0000-0000000c5001');
begin
  if (b ->> 'used_7d')::int <> 1 or (b ->> 'ok')::boolean then
    raise exception 'free con 1 aviso en 7 días tendría que estar sin cupo: %', b;
  end if;
end $$;

-- Premium: un pendiente en el outbox (sin log) ya cuenta; uno con log no se cuenta dos veces.
insert into public.notification_outbox (user_id, kind, dedupe_key, status) values
  ('00000000-0000-0000-0000-0000000c5002', 'porty_heartbeat', 'porty:p1', 'pending');
do $$
declare
  b jsonb := public.agent_push_budget('00000000-0000-0000-0000-0000000c5002');
begin
  if (b ->> 'used_7d')::int <> 1 or not (b ->> 'ok')::boolean then
    raise exception 'premium con 1 pendiente: queda 1 de 2: %', b;
  end if;
end $$;

insert into public.notification_log (user_id, outbox_id, kind, device_count)
select user_id, id, 'porty_heartbeat', 1 from public.notification_outbox where dedupe_key = 'porty:p1';
-- 'sending': la fila ya tiene su log (push_begin_log) pero todavía no cerró.
update public.notification_outbox set status = 'sending' where dedupe_key = 'porty:p1';
do $$
declare
  b jsonb := public.agent_push_budget('00000000-0000-0000-0000-0000000c5002');
begin
  if (b ->> 'used_7d')::int <> 1 then
    raise exception 'el aviso enviado se contó dos veces (log + outbox): %', b;
  end if;
end $$;

insert into public.notification_outbox (user_id, kind, dedupe_key, status) values
  ('00000000-0000-0000-0000-0000000c5002', 'porty_heartbeat', 'porty:p2', 'sending');
do $$
declare
  b jsonb := public.agent_push_budget('00000000-0000-0000-0000-0000000c5002');
begin
  if (b ->> 'used_7d')::int <> 2 or (b ->> 'ok')::boolean then
    raise exception 'premium con 2 de 2 tendría que estar sin cupo: %', b;
  end if;
end $$;

do $$
begin
  begin
    perform public.agent_push_budget(null);
    raise exception 'user nulo tendría que fallar';
  exception when others then
    if sqlerrm <> 'user_required' then raise; end if;
  end;
end $$;

-- ── agent_followup_push_status (pedidos del usuario, 24 h) ──────────────────

insert into public.notification_log (user_id, outbox_id, kind, device_count, sent_at) values
  ('00000000-0000-0000-0000-0000000c5003', null, 'porty_followup', 1, now() - interval '30 hours'),  -- fuera de la ventana
  ('00000000-0000-0000-0000-0000000c5003', null, 'porty_followup', 1, now() - interval '2 hours'),
  ('00000000-0000-0000-0000-0000000c5003', null, 'porty_followup', 1, now() - interval '1 hour');
do $$
declare
  s jsonb := public.agent_followup_push_status('00000000-0000-0000-0000-0000000c5003');
begin
  if s <> '{"ok": true, "cap": 3, "tier": "gold", "used_24h": 2}'::jsonb then
    raise exception 'gold con 2 de 3: %', s;
  end if;
end $$;
insert into public.notification_outbox (user_id, kind, dedupe_key, status) values
  ('00000000-0000-0000-0000-0000000c5003', 'porty_followup', 'porty:f1', 'pending');
do $$
declare
  s jsonb := public.agent_followup_push_status('00000000-0000-0000-0000-0000000c5003');
begin
  if (s ->> 'used_24h')::int <> 3 or (s ->> 'ok')::boolean then
    raise exception 'gold con 3 de 3 (2 enviados + 1 pendiente): %', s;
  end if;
end $$;

-- ── push_dispatch_context ───────────────────────────────────────────────────

do $$
declare
  r record;
begin
  -- Usuario con fila de preferencias.
  select * into r from public.push_dispatch_context(array['00000000-0000-0000-0000-0000000c5001'::uuid]);
  if r.porty_heartbeat_7d <> 1 or r.porty_heartbeat_cap <> 1 then
    raise exception 'contexto free: 7d=% cap=%', r.porty_heartbeat_7d, r.porty_heartbeat_cap;
  end if;
  if (r.prefs ->> 'porty_followup')::boolean is not true or (r.prefs ->> 'porty_heartbeat')::boolean is not false then
    raise exception 'prefs con fila: %', r.prefs;
  end if;
  if r.automatic_last_24h <> 0 then
    raise exception 'el heartbeat de hace 2 días no cuenta en 24 h: %', r.automatic_last_24h;
  end if;

  -- Sin fila de preferencias: defaults, con heartbeat apagado.
  select * into r from public.push_dispatch_context(array['00000000-0000-0000-0000-0000000c5003'::uuid]);
  if (r.prefs ->> 'porty_followup')::boolean is not true or (r.prefs ->> 'porty_heartbeat')::boolean is not false then
    raise exception 'prefs por defecto: %', r.prefs;
  end if;
  if r.porty_heartbeat_cap <> 3 or r.porty_heartbeat_7d <> 0 then
    raise exception 'contexto gold: 7d=% cap=%', r.porty_heartbeat_7d, r.porty_heartbeat_cap;
  end if;
end $$;

-- El heartbeat de las últimas 24 h cuenta como automática (tope diario de 3).
insert into public.notification_log (user_id, outbox_id, kind, device_count, sent_at) values
  ('00000000-0000-0000-0000-0000000c5003', null, 'porty_heartbeat', 1, now() - interval '3 hours');
do $$
declare
  r record;
begin
  select * into r from public.push_dispatch_context(array['00000000-0000-0000-0000-0000000c5003'::uuid]);
  if r.automatic_last_24h <> 1 or r.porty_heartbeat_7d <> 1 then
    raise exception 'heartbeat en automáticas: auto=% 7d=%', r.automatic_last_24h, r.porty_heartbeat_7d;
  end if;
end $$;

-- ── Permisos ────────────────────────────────────────────────────────────────

do $$
begin
  if has_function_privilege('anon', 'public.agent_push_budget(uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.agent_push_budget(uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.agent_followup_push_status(uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.push_dispatch_context(uuid[])', 'execute')
     or has_function_privilege('anon', 'public.push_dispatch_context(uuid[])', 'execute') then
    raise exception 'anon/authenticated ejecutan RPCs de la service role';
  end if;
  if not has_function_privilege('service_role', 'public.agent_push_budget(uuid)', 'execute')
     or not has_function_privilege('service_role', 'public.agent_followup_push_status(uuid)', 'execute')
     or not has_function_privilege('service_role', 'public.push_dispatch_context(uuid[])', 'execute') then
    raise exception 'service_role no ejecuta las RPCs';
  end if;
end $$;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000c5001","role":"authenticated"}';
do $$
begin
  begin
    perform public.agent_push_budget('00000000-0000-0000-0000-0000000c5002');
    raise exception 'authenticated consultó el presupuesto de otro usuario';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

select 'PORTY_AGENT_GOVERNANCE_DB_TEST_OK' as result;

rollback;
