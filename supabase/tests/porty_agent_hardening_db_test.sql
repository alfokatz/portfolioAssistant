-- Test de 20261209100400_porty_agent_hardening.sql (Porty agente, ola 1):
--   H1  la guarda ya no está en app_config (pública): vive en porty_agent_config
--       (solo service_role) y el cortacircuito es por plan.
--   H3  el tope diario de episodios cuenta por cost_usd > 0, no por status.
--   H4  el cliente no escribe fechas (porty_actions, porty_eval_samples,
--       porty_agent_settings).
--
-- Corre contra una base con las migraciones aplicadas. Si termina, imprime
-- PORTY_AGENT_HARDENING_DB_TEST_OK.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/porty_agent_hardening_db_test.sql
--
-- Todo corre dentro de una transacción que se deshace al final.

begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000b4001', 'hard-free@test.local'),
  ('00000000-0000-0000-0000-0000000b4002', 'hard-premium@test.local'),
  ('00000000-0000-0000-0000-0000000b4003', 'hard-gold@test.local');

update public.user_subscriptions set tier = 'premium', status = 'active'
  where user_id = '00000000-0000-0000-0000-0000000b4002';
update public.user_subscriptions set tier = 'gold', status = 'active'
  where user_id = '00000000-0000-0000-0000-0000000b4003';

-- ── H1: la guarda no es pública ─────────────────────────────────────────────

do $$
begin
  if exists (select 1 from public.app_config where key = 'porty_agent_guard') then
    raise exception 'H1: porty_agent_guard sigue en app_config (lectura pública)';
  end if;
  if not exists (select 1 from public.porty_agent_config where key = 'guard') then
    raise exception 'H1: falta la guarda en porty_agent_config';
  end if;
  if not (select relrowsecurity from pg_class where oid = 'public.porty_agent_config'::regclass) then
    raise exception 'H1: porty_agent_config sin RLS';
  end if;
  if exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'porty_agent_config') then
    raise exception 'H1: porty_agent_config no debe tener políticas';
  end if;
  if has_table_privilege('anon', 'public.porty_agent_config', 'select')
     or has_table_privilege('authenticated', 'public.porty_agent_config', 'select')
     or has_table_privilege('authenticated', 'public.porty_agent_config', 'insert')
     or has_table_privilege('authenticated', 'public.porty_agent_config', 'update')
     or has_table_privilege('authenticated', 'public.porty_agent_config', 'delete') then
    raise exception 'H1: anon/authenticated tocan porty_agent_config';
  end if;
  if not has_table_privilege('service_role', 'public.porty_agent_config', 'select') then
    raise exception 'H1: service_role no lee porty_agent_config';
  end if;
  -- Los flags de rollout siguen en app_config (la app los lee).
  if (select count(*) from public.app_config
      where key in ('porty_episodes', 'porty_action_batch', 'porty_answer_feedback', 'porty_opening',
                    'porty_followups', 'porty_heartbeat', 'porty_dreaming')) <> 7 then
    raise exception 'H1: los 7 flags de rollout tienen que seguir en app_config';
  end if;
end $$;

set local role anon;
do $$
begin
  if exists (select 1 from public.app_config where key = 'porty_agent_guard') then
    raise exception 'H1: anon ve la guarda en app_config';
  end if;
  begin
    perform 1 from public.porty_agent_config;
    raise exception 'H1: anon leyó porty_agent_config';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000b4001","role":"authenticated"}';
do $$
begin
  begin
    perform 1 from public.porty_agent_config;
    raise exception 'H1: authenticated leyó porty_agent_config';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.agent_guard();
    raise exception 'H1: authenticated ejecutó agent_guard';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

-- Cortacircuito por plan: el gasto de free no apaga a Premium ni a Gold.
do $$
declare
  g jsonb := public.agent_guard();
begin
  if g -> 'breakers' <> '{"free": false, "premium": false, "gold": false}'::jsonb then
    raise exception 'H1: los cortacircuitos tienen que arrancar cerrados: %', g;
  end if;
end $$;

-- 100 cuentas free gastando 0.03 cada una (3 USD en la hora, sobre el tope global de 2).
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-00000b5' || lpad(i::text, 5, '0'))::uuid, 'hard-f' || i || '@test.local'
from generate_series(1, 100) i;
insert into public.porty_runs (user_id, kind, status, cost_usd)
select ('00000000-0000-0000-0000-00000b5' || lpad(i::text, 5, '0'))::uuid, 'episode', 'done', 0.03
from generate_series(1, 100) i;

do $$
declare
  g jsonb := public.agent_guard();
begin
  if (g -> 'breakers' ->> 'free')::boolean is not true then
    raise exception 'H1: free tendría que estar cortado: %', g;
  end if;
  if (g -> 'breakers' ->> 'premium')::boolean or (g -> 'breakers' ->> 'gold')::boolean then
    raise exception 'H1: el gasto de free apagó a los planes pagos: %', g;
  end if;
  if (g -> 'spent_by_tier' -> 'free' ->> 'hour')::numeric <> 3.00
     or (g -> 'spent_by_tier' -> 'premium' ->> 'hour')::numeric <> 0 then
    raise exception 'H1: gasto por plan mal sumado: %', g;
  end if;
end $$;

-- Premium pasa su propio tope horario (1.0): se corta Premium, no Gold.
insert into public.porty_runs (user_id, kind, status, cost_usd)
values ('00000000-0000-0000-0000-0000000b4002', 'episode', 'done', 1.2);
do $$
declare
  g jsonb := public.agent_guard();
begin
  if (g -> 'breakers' ->> 'premium')::boolean is not true or (g -> 'breakers' ->> 'gold')::boolean then
    raise exception 'H1: premium tendría que cortarse solo, gold no: %', g;
  end if;
end $$;

-- Premium + Gold juntos pasan el tope global de pagos (2.0): se cortan los dos.
insert into public.porty_runs (user_id, kind, status, cost_usd)
values ('00000000-0000-0000-0000-0000000b4003', 'episode', 'done', 0.9);
do $$
declare
  g jsonb := public.agent_guard();
begin
  if (g -> 'breakers' ->> 'premium')::boolean is not true or (g -> 'breakers' ->> 'gold')::boolean is not true then
    raise exception 'H1: el gasto pago sobre el tope global tendría que cortar a los dos: %', g;
  end if;
end $$;

-- Los topes por plan se configuran; un valor de tipo equivocado vuelve al default.
delete from public.porty_runs;
update public.porty_agent_config
  set value = value || '{"tier_caps": {"free": {"hourly": "mucho", "daily": 5}, "gold": {"hourly": 0.1}}}'::jsonb
  where key = 'guard';
insert into public.porty_runs (user_id, kind, status, cost_usd)
values ('00000000-0000-0000-0000-0000000b4003', 'episode', 'done', 0.2);
do $$
declare
  g jsonb := public.agent_guard();
begin
  if (g -> 'tier_caps' -> 'free' ->> 'hourly')::numeric <> 0.5 then
    raise exception 'H1: tope de free con tipo inválido tendría que volver a 0.5: %', g;
  end if;
  if (g -> 'breakers' ->> 'gold')::boolean is not true then
    raise exception 'H1: gold con tope horario 0.1 y gasto 0.2 tendría que cortarse: %', g;
  end if;
  if (g -> 'breakers' ->> 'premium')::boolean then
    raise exception 'H1: premium no gastó nada: %', g;
  end if;
end $$;
delete from public.porty_runs;
update public.porty_agent_config set value = value - 'tier_caps' where key = 'guard';

-- ── H3: el tope diario cuenta por costo ─────────────────────────────────────

do $$
declare
  a uuid := '00000000-0000-0000-0000-0000000b4001';
  c uuid := gen_random_uuid();
begin
  -- Pedidos en paralelo que perdieron la carrera: skipped pero con costo.
  insert into public.porty_runs (user_id, kind, status, reason, cost_usd) values
    (a, 'episode', 'skipped', 'stale', 0.001),
    (a, 'episode', 'skipped', 'stale', 0.001),
    (a, 'episode', 'done', null, 0.001),
    (a, 'episode', 'skipped', 'rate_limited', 0),   -- sin modelo: no cuenta
    (a, 'dream', 'done', null, 0.001);              -- otro tipo: no cuenta
  if (public.porty_episode_gate(a, c) ->> 'runs_today')::int <> 3 then
    raise exception 'H3: runs_today tendría que contar las skipped con costo: %', public.porty_episode_gate(a, c);
  end if;
end $$;
delete from public.porty_runs;

-- ── H4: fechas que escribe el servidor ──────────────────────────────────────

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000b4001","role":"authenticated"}';

-- porty_actions: created_at y undo_until del servidor.
insert into public.porty_actions (proposal_id, kind, label_key, undo, undo_until, created_at) values
  ('hard-0001', 'buy', 'action_label_buy', '{"v": 1, "op": "delete_position"}', '2099-01-01', '2099-01-01'),
  ('hard-0002', 'sell', 'action_label_sell', null, '2099-01-01', '2000-01-01');

do $$
begin
  if exists (select 1 from public.porty_actions where created_at > now() + interval '1 minute'
             or created_at < now() - interval '1 minute') then
    raise exception 'H4: el cliente escribió created_at en porty_actions';
  end if;
  if not exists (select 1 from public.porty_actions where proposal_id = 'hard-0001'
      and undo_until between now() + interval '7 days' - interval '1 minute'
                         and now() + interval '7 days' + interval '1 minute') then
    raise exception 'H4: undo_until tendría que ser now() + 7 días';
  end if;
  if exists (select 1 from public.porty_actions where proposal_id = 'hard-0002' and undo_until is not null) then
    raise exception 'H4: sin undo no hay undo_until';
  end if;
end $$;

-- porty_eval_samples: created_at y consented_at del servidor.
insert into public.porty_eval_samples (source, turn_id, language, question, answer, consent_version, consented_at, created_at)
values ('chat_consented', 'hard-turn-0001', 'es', 'pregunta', 'respuesta', 1, '2099-01-01', '2099-01-01');
do $$
begin
  if exists (select 1 from public.porty_eval_samples
             where created_at > now() + interval '1 minute' or created_at < now() - interval '1 minute'
                or consented_at > now() + interval '1 minute' or consented_at < now() - interval '1 minute') then
    raise exception 'H4: el cliente escribió created_at/consented_at en porty_eval_samples';
  end if;
end $$;

-- porty_agent_settings: remember_notice_at y updated_at del servidor.
insert into public.porty_agent_settings (remember_notice_version, remember_notice_at, updated_at)
values (1, '2099-01-01', '2099-01-01');
do $$
declare
  s public.porty_agent_settings;
begin
  select * into s from public.porty_agent_settings;
  if s.remember_notice_at > now() + interval '1 minute' or s.remember_notice_at < now() - interval '1 minute'
     or s.updated_at > now() + interval '1 minute' then
    raise exception 'H4: el cliente escribió fechas en porty_agent_settings: %', s;
  end if;
end $$;

-- Sin cambiar la versión, la fecha no se mueve aunque el cliente lo intente.
update public.porty_agent_settings set remember_notice_at = '2099-01-01', updated_at = '2099-01-01';
do $$
begin
  if (select remember_notice_at from public.porty_agent_settings) > now() + interval '1 minute'
     or (select updated_at from public.porty_agent_settings) > now() + interval '1 minute' then
    raise exception 'H4: update movió remember_notice_at/updated_at';
  end if;
end $$;
-- Con versión nueva, el servidor la renueva (y no acepta la del cliente).
reset role;
update public.porty_agent_settings set remember_notice_at = now() - interval '10 days';  -- el servidor sí puede
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000b4001","role":"authenticated"}';
update public.porty_agent_settings set remember_notice_version = 2, remember_notice_at = '2001-01-01';
do $$
begin
  if (select remember_notice_at from public.porty_agent_settings) < now() - interval '1 minute' then
    raise exception 'H4: la versión nueva del aviso no renovó la fecha';
  end if;
end $$;

-- created_at no se puede mover con update (porty_actions/eval_samples no dejan update al cliente,
-- pero el trigger también lo cubre si algún día se abre).
reset role;

-- El servidor (service_role / migraciones) sí puede escribir fechas: backfill y pruebas de retención.
insert into public.porty_actions (user_id, proposal_id, kind, label_key, created_at)
values ('00000000-0000-0000-0000-0000000b4001', 'hard-old-1', 'buy', 'action_label_buy', now() - interval '400 days');
do $$
begin
  if public.porty_actions_purge() < 1 then
    raise exception 'H4: la retención de 365 días tendría que borrar la fila vieja del servidor';
  end if;
end $$;

select 'PORTY_AGENT_HARDENING_DB_TEST_OK' as result;

rollback;
