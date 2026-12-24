-- Porty agente, ola 3a · B1: "lo que se publicó sobre lo que se te movió".
-- Spec: docs/superpowers/specs/2026-12-09-porty-agente-ola3a.md (B1, §3.3, §4).
-- Revisión legal: docs/legal/reviews/2026-12-09-porty-agente-ola3.md (O6, O8).
--
-- - `porty_messages`: columnas `variant` ('why_moved' o null), `headlines`
--   (hasta 3 titulares textuales con medio, hora y enlace) y `ai_ordered`
--   (true si el orden de los titulares lo eligió el modelo: marca "Porty (IA)").
-- - `porty_inbox`: la vista suma las tres columnas al final (copia de la de
--   20261209100600).
-- - `agent_deliver`: copia de la de 20261209100800; ahora guarda `variant`,
--   `headlines`, `ai_ordered` y `chips` si el runner los manda (validados).
-- - `agent_heartbeat_context`: copia de la de 20261209100800 + `why_moved`
--   (resultado de `_rollout_on('porty_why_moved')`) para que el runner decida.
-- - `porty_watch_seed`: copia de la de 20261209100800 + `big_move` por defecto
--   (umbral 5 %), y relleno idempotente para quienes ya estaban sembrados.
-- - Flags nuevos de la tanda 3a en `app_config` (todos apagados).
--
-- Idempotente. No cambia ninguna política: la bandeja sigue siendo del dueño
-- (RLS por `user_id = auth.uid()` de 20261209100600).

-- ---------------------------------------------------------------------------
-- Columnas de porty_messages
-- ---------------------------------------------------------------------------

alter table public.porty_messages
  add column if not exists variant text
    check (variant is null or variant in ('why_moved')),
  add column if not exists headlines jsonb not null default '[]'::jsonb
    check (jsonb_typeof(headlines) = 'array'
           and jsonb_array_length(headlines) <= 3
           and pg_column_size(headlines) <= 4096),
  -- true = el modelo eligió y ordenó los titulares (H16: la app muestra "Porty (IA)").
  add column if not exists ai_ordered boolean not null default false;

-- La app lee por columna (RLS filtra las filas): las nuevas se suman al grant.
grant select (variant, headlines, ai_ordered) on public.porty_messages to authenticated;

-- Misma definición que 20261209100600 + las tres columnas al final
-- (`create or replace view` solo deja agregar al final).
create or replace view public.porty_inbox
with (security_invoker = on) as
select id, user_id, schedule_id, kind, title, body, detail, question_key, question, facts, chips,
       language, created_at, read_at, dismissed_at, feedback, expires_at,
       variant, headlines, ai_ordered
from public.porty_messages
where dismissed_at is null and expires_at > now();

revoke all on public.porty_inbox from public, anon, authenticated;
grant select on public.porty_inbox to authenticated;
grant select on public.porty_inbox to service_role;

-- ---------------------------------------------------------------------------
-- Entrega: variant / headlines / ai_ordered / chips
-- ---------------------------------------------------------------------------

create or replace function public.agent_deliver(p_run_id uuid, p_message jsonb, p_push jsonb default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_run public.porty_runs;
  v_msg_id uuid;
  v_pushed boolean := false;
  v_n int;
  v_variant text;
  v_headlines jsonb := '[]'::jsonb;
  v_chips jsonb := '[]'::jsonb;
begin
  select * into v_run from public.porty_runs
   where id = p_run_id and kind in ('followup', 'heartbeat') for update;
  if not found then
    raise exception 'run_not_found';
  end if;
  if p_message is null or jsonb_typeof(p_message) <> 'object' then
    raise exception 'invalid_message';
  end if;

  -- Ola 3a: solo una variante conocida; lo demás se ignora (mensaje normal).
  if p_message ->> 'variant' = 'why_moved' then
    v_variant := 'why_moved';
  end if;

  -- Titulares: hasta 3, cada uno con título y un enlace https (nunca otro esquema).
  if jsonb_typeof(p_message -> 'headlines') = 'array' then
    v_headlines := p_message -> 'headlines';
    if jsonb_array_length(v_headlines) > 3
       or exists (
         select 1 from jsonb_array_elements(v_headlines) e
         where jsonb_typeof(e) <> 'object'
            or jsonb_typeof(e -> 'title') is distinct from 'string'
            or jsonb_typeof(e -> 'url') is distinct from 'string'
            or (e ->> 'url') !~ '^https://[^[:space:]]{3,255}$'
            or char_length(e ->> 'title') > 300
       ) then
      raise exception 'invalid_headlines';
    end if;
  end if;

  -- Chips: opcionales; si no entran en el tope de la columna, el mensaje sale sin ellos.
  if jsonb_typeof(p_message -> 'chips') = 'array' and pg_column_size(p_message -> 'chips') <= 1024 then
    v_chips := p_message -> 'chips';
  end if;

  select id into v_msg_id from public.porty_messages where run_id = p_run_id;
  if v_msg_id is null then
    insert into public.porty_messages (
      user_id, run_id, schedule_id, kind, title, body, detail, question_key, question,
      facts, chips, language, variant, headlines, ai_ordered
    ) values (
      v_run.user_id, p_run_id,
      case when v_run.kind = 'followup'
        then (select s.id from public.porty_schedules s where s.id = v_run.source_id) end,
      v_run.kind,
      p_message ->> 'title',
      p_message ->> 'body',
      nullif(p_message ->> 'detail', ''),
      nullif(p_message ->> 'question_key', ''),
      nullif(p_message ->> 'question', ''),
      coalesce(p_message -> 'facts', '[]'::jsonb),
      v_chips,
      coalesce(nullif(p_message ->> 'language', ''), 'es'),
      v_variant,
      v_headlines,
      coalesce((p_message -> 'ai_ordered') = 'true'::jsonb, false)
    ) returning id into v_msg_id;
  end if;

  if p_push is not null and jsonb_typeof(p_push) = 'object' then
    insert into public.notification_outbox (user_id, kind, dedupe_key, data)
    values (
      v_run.user_id,
      case v_run.kind when 'heartbeat' then 'porty_heartbeat' else 'porty_followup' end,
      'porty:' || p_run_id::text,
      jsonb_build_object(
        'message_id', v_msg_id,
        'run_id', p_run_id,
        'template', p_push -> 'template',
        'title', p_push -> 'title',
        'body', p_push -> 'body',
        'lang', p_push -> 'lang',
        'facts', coalesce(p_push -> 'facts', '[]'::jsonb),
        'tickers', coalesce(p_push -> 'tickers', '[]'::jsonb))
    )
    on conflict (user_id, dedupe_key) do nothing;
    get diagnostics v_n = row_count;
    v_pushed := v_n > 0;
  end if;

  update public.porty_runs set message_id = v_msg_id where id = p_run_id;
  return jsonb_build_object('message_id', v_msg_id, 'push_enqueued', v_pushed);
end;
$$;

revoke all on function public.agent_deliver(uuid, jsonb, jsonb) from public, anon, authenticated;
grant execute on function public.agent_deliver(uuid, jsonb, jsonb) to service_role;

-- ---------------------------------------------------------------------------
-- Contexto del heartbeat: + why_moved
-- ---------------------------------------------------------------------------

create or replace function public.agent_heartbeat_context(p_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if p_user_id is null then
    raise exception 'user_required';
  end if;
  return public.agent_user_facts(p_user_id, '{"holdings": true, "plan": true, "known_tickers": true}'::jsonb)
    || jsonb_build_object(
      'why_moved', public._rollout_on('porty_why_moved', p_user_id),
      'items', coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', i.id, 'check_kind', i.check_kind, 'params', i.params,
          'cooldown_days', i.cooldown_days, 'last_fired_at', i.last_fired_at,
          'last_signal', i.last_signal) order by i.created_at, i.id)
        from public.porty_watch_items i where i.user_id = p_user_id and i.enabled), '[]'::jsonb),
      'goals', coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', g.id, 'target_amount', g.target_amount, 'target_date', g.target_date,
          'created_on', (g.created_at at time zone 'utc')::date, 'currency', g.currency,
          'external_savings', g.external_savings, 'linked_tickers', to_jsonb(g.linked_tickers)))
        from public.user_goals g where g.user_id = p_user_id and g.status = 'active'), '[]'::jsonb),
      'alerts', coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', a.id, 'symbol', upper(a.symbol), 'condition', a.condition, 'target', a.target,
          'reference_price', a.reference_price))
        from (select * from public.price_alerts where user_id = p_user_id and status = 'active'
              order by created_at limit 50) a), '[]'::jsonb));
end;
$$;

revoke all on function public.agent_heartbeat_context(uuid) from public, anon, authenticated;
grant execute on function public.agent_heartbeat_context(uuid) to service_role;

-- ---------------------------------------------------------------------------
-- Siembra: big_move por defecto
-- ---------------------------------------------------------------------------

create or replace function public.porty_watch_seed(p_user_id uuid)
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  v_n int := 0;
  v_k int;
  v_goal uuid;
begin
  if p_user_id is null then
    raise exception 'user_required';
  end if;
  insert into public.porty_watch_items (user_id, check_kind, params, source, reason_key)
  values (p_user_id, 'concentration', '{"threshold": 40}', 'default', 'default_concentration')
  on conflict (user_id, check_kind, params_key) do nothing;
  get diagnostics v_k = row_count; v_n := v_n + v_k;

  -- Ola 3a (B1): los movimientos fuertes de lo que tiene, umbral 5 % (el guard
  -- normaliza `{}` a `{"threshold": 5}`).
  insert into public.porty_watch_items (user_id, check_kind, params, source, reason_key)
  values (p_user_id, 'big_move', '{}', 'default', 'default_big_move')
  on conflict (user_id, check_kind, params_key) do nothing;
  get diagnostics v_k = row_count; v_n := v_n + v_k;

  for v_goal in
    select id from public.user_goals where user_id = p_user_id and status = 'active'
    order by created_at limit 5
  loop
    insert into public.porty_watch_items (user_id, check_kind, params, source, reason_key)
    values (p_user_id, 'goal_pace', jsonb_build_object('goal_id', v_goal), 'default', 'default_goal_pace')
    on conflict (user_id, check_kind, params_key) do nothing;
    get diagnostics v_k = row_count; v_n := v_n + v_k;
  end loop;

  if exists (select 1 from public.allocation_plans where user_id = p_user_id) then
    insert into public.porty_watch_items (user_id, check_kind, params, source, reason_key)
    values (p_user_id, 'plan_drift', '{}', 'default', 'default_plan_drift')
    on conflict (user_id, check_kind, params_key) do nothing;
    get diagnostics v_k = row_count; v_n := v_n + v_k;
  end if;

  if exists (select 1 from public.price_alerts where user_id = p_user_id and status = 'active') then
    insert into public.porty_watch_items (user_id, check_kind, params, source, reason_key)
    values (p_user_id, 'alert_near', '{}', 'default', 'default_alert_near')
    on conflict (user_id, check_kind, params_key) do nothing;
    get diagnostics v_k = row_count; v_n := v_n + v_k;
  end if;
  return v_n;
end;
$$;

revoke all on function public.porty_watch_seed(uuid) from public, anon, authenticated;
grant execute on function public.porty_watch_seed(uuid) to service_role;

-- Relleno: quienes ya estaban sembrados (tienen ítems `default`) y hoy están en
-- el heartbeat. El guard del alta exige `_rollout_on('porty_heartbeat')`; quien
-- no esté adentro no se toca (se siembra completo cuando entre). Idempotente:
-- `on conflict do nothing` sobre (usuario, tipo, params normalizados).
do $$
declare
  v_u uuid;
begin
  for v_u in
    select distinct i.user_id
    from public.porty_watch_items i
    where i.source = 'default'
      and not exists (
        select 1 from public.porty_watch_items b
        where b.user_id = i.user_id and b.check_kind = 'big_move' and b.params = '{"threshold": 5}'::jsonb)
  loop
    if public._rollout_on('porty_heartbeat', v_u) then
      insert into public.porty_watch_items (user_id, check_kind, params, source, reason_key)
      values (v_u, 'big_move', '{}', 'default', 'default_big_move')
      on conflict (user_id, check_kind, params_key) do nothing;
    end if;
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- Flags de la tanda 3a (todos apagados; formato PortyRolloutFlag)
-- ---------------------------------------------------------------------------

insert into public.app_config (key, value) values
  ('porty_why_moved', '{"percent":0,"users":[]}'::jsonb),
  ('porty_xray', '{"percent":0,"users":[]}'::jsonb),
  ('porty_dividends', '{"percent":0,"users":[]}'::jsonb),
  ('porty_simulate', '{"percent":0,"users":[]}'::jsonb),
  ('porty_chat_import', '{"percent":0,"users":[]}'::jsonb)
on conflict (key) do nothing;
