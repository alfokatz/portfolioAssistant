-- Porty agente, F1: episodios (resumen corto de cada charla).
-- Spec: docs/superpowers/specs/2026-12-09-porty-agente-base.md (F1 + adenda de
-- compliance S2/S3/S4/S6). Revisión: docs/legal/reviews/2026-12-09-porty-agente.md
-- (H1, H7, H8, H9).
--
-- - `porty_episodes`: por conversación, un resumen, hasta 4 pendientes, los
--   tickers tocados, las acciones de la charla y una foto mínima de la cartera.
--   NUNCA la transcripción. El dueño lee y borra; escribe solo la service role
--   (la edge function `porty-episode`, que ya pasó el filtro de compliance).
-- - RPCs de la service role (las usa `porty-episode`): puerta de entrada
--   (rollout, interruptor, aviso reconocido, tope diario), pendientes del
--   episodio anterior y guardado atómico.
-- - RPCs del dueño: descartar un pendiente y borrar todos los resúmenes.
-- - Retención (S6): 180 días, como mucho 50 por usuario, purga diaria por cron.
--   El usuario eligió 180 días (la revisión de compliance recomendaba 90): el
--   motivo es que el historial es visible en "Charlas recientes" y el usuario
--   lo borra cuando quiere. El chat lee solo los últimos 30 días.
--
-- Idempotente: se puede volver a correr.

-- ---------------------------------------------------------------------------
-- porty_episodes
-- ---------------------------------------------------------------------------

create table if not exists public.porty_episodes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  conversation_id uuid not null,
  started_at timestamptz not null,
  ended_at timestamptz not null,
  turn_count int not null check (turn_count between 1 and 200),
  language text not null check (language in ('es', 'en')),
  summary text not null check (char_length(summary) between 1 and 600),
  open_loops jsonb not null default '[]'::jsonb
    check (jsonb_typeof(open_loops) = 'array' and jsonb_array_length(open_loops) <= 4),
  -- [{"id":"l1","text":"…≤160","kind":"question|decision|task","status":"open|resolved|dismissed","source":"model|app"}]
  tickers text[] not null default '{}' check (cardinality(tickers) <= 10),
  actions jsonb not null default '[]'::jsonb check (pg_column_size(actions) <= 2048),
  snapshot jsonb check (snapshot is null or pg_column_size(snapshot) <= 2048),
  prompt_version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, conversation_id)
);

create index if not exists porty_episodes_user_recent_idx
  on public.porty_episodes (user_id, ended_at desc);

drop trigger if exists porty_episodes_set_updated_at on public.porty_episodes;
create trigger porty_episodes_set_updated_at
  before update on public.porty_episodes
  for each row execute function public.set_updated_at();

alter table public.porty_episodes enable row level security;

drop policy if exists "porty_episodes select own" on public.porty_episodes;
create policy "porty_episodes select own" on public.porty_episodes
  for select to authenticated using (user_id = auth.uid());

drop policy if exists "porty_episodes delete own" on public.porty_episodes;
create policy "porty_episodes delete own" on public.porty_episodes
  for delete to authenticated using (user_id = auth.uid());

-- La app lee y borra; nunca inserta ni edita (un resumen sin pasar por el
-- filtro de compliance volvería al prompt del chat). Los default privileges de
-- Supabase le dan todo en tablas nuevas: se revoca y se suma lo justo.
revoke all on public.porty_episodes from public, anon, authenticated;
grant select, delete on public.porty_episodes to authenticated;
grant select, insert, update, delete on public.porty_episodes to service_role;

-- ---------------------------------------------------------------------------
-- RPCs de la service role (porty-episode)
-- ---------------------------------------------------------------------------

-- Todo lo que la función necesita saber del usuario antes de gastar en el
-- modelo, en una sola lectura. La función evalúa el ORDEN (rollout, interruptor,
-- aviso, tope diario): acá solo se leen los datos.
--  - rollout: flag `porty_episodes` (percent/users).
--  - remember: `remember_conversations` (sin fila = default true).
--  - notice_version / notice_at: aviso de "Recordar mis charlas" reconocido (S2).
--  - runs_today: corridas de episodio que llamaron al modelo hoy (día UTC).
--  - existing_turn_count: turnos ya guardados de esa conversación (null si no hay).
create or replace function public.porty_episode_gate(p_user_id uuid, p_conversation_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_remember boolean;
  v_version int;
  v_notice_at timestamptz;
  v_runs int;
  v_turns int;
begin
  if p_user_id is null then
    raise exception 'user_required';
  end if;
  select remember_conversations, remember_notice_version, remember_notice_at
    into v_remember, v_version, v_notice_at
  from public.porty_agent_settings where user_id = p_user_id;

  select count(*)::int into v_runs
  from public.porty_runs
  where user_id = p_user_id and kind = 'episode'
    and status in ('done', 'degraded', 'failed')
    and created_at >= date_trunc('day', now() at time zone 'utc') at time zone 'utc';

  select turn_count into v_turns
  from public.porty_episodes
  where user_id = p_user_id and conversation_id = p_conversation_id;

  return jsonb_build_object(
    'rollout', public._rollout_on('porty_episodes', p_user_id),
    'remember', coalesce(v_remember, true),
    'notice_version', v_version,
    'notice_at', v_notice_at,
    'runs_today', v_runs,
    'existing_turn_count', v_turns);
end;
$$;

-- Pendientes abiertos del episodio anterior (el más reciente de los últimos
-- 30 días que no es esta conversación). null si no hay ninguno abierto.
create or replace function public.porty_episode_previous(p_user_id uuid, p_conversation_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_loops jsonb;
begin
  if p_user_id is null then
    raise exception 'user_required';
  end if;
  select id, open_loops into v_id, v_loops
  from public.porty_episodes
  where user_id = p_user_id and conversation_id <> p_conversation_id
    and ended_at > now() - interval '30 days'
  order by ended_at desc
  limit 1;
  if v_id is null then
    return null;
  end if;
  select coalesce(jsonb_agg(e order by ord), '[]'::jsonb) into v_loops
  from jsonb_array_elements(v_loops) with ordinality as t(e, ord)
  where e ->> 'status' = 'open';
  if jsonb_array_length(v_loops) = 0 then
    return null;
  end if;
  return jsonb_build_object('episode_id', v_id, 'loops', v_loops);
end;
$$;

-- Guarda (upsert por conversación) y cierra pendientes del episodio anterior.
-- Si ya hay uno guardado con igual o más turnos, no toca nada (`saved: false`).
-- Los pendientes que el usuario ya descartó o se cerraron conservan su estado
-- cuando el texto no cambió (un reenvío no los "resucita").
-- p: conversation_id, started_at, ended_at, turn_count, language, summary,
--    open_loops, tickers, actions, snapshot, prompt_version,
--    resolved [{episode_id, loop_id}].
create or replace function public.porty_episode_save(p_user_id uuid, p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_conv uuid;
  v_loops jsonb;
  v_old jsonb;
  v_id uuid;
  v_tickers text[];
  r record;
begin
  if p_user_id is null or p is null or jsonb_typeof(p) <> 'object' then
    raise exception 'invalid_episode';
  end if;
  v_conv := (p ->> 'conversation_id')::uuid;
  v_loops := coalesce(p -> 'open_loops', '[]'::jsonb);
  if jsonb_typeof(v_loops) <> 'array' then
    raise exception 'invalid_episode';
  end if;
  select coalesce(array_agg(x), '{}'::text[]) into v_tickers
  from jsonb_array_elements_text(coalesce(p -> 'tickers', '[]'::jsonb)) x;

  select open_loops into v_old
  from public.porty_episodes where user_id = p_user_id and conversation_id = v_conv;
  if v_old is not null then
    select coalesce(jsonb_agg(
             case when o.status in ('dismissed', 'resolved')
                  then t.n || jsonb_build_object('status', o.status) else t.n end
             order by t.ord), '[]'::jsonb) into v_loops
    from jsonb_array_elements(v_loops) with ordinality as t(n, ord)
    left join lateral (
      select e ->> 'status' as status
      from jsonb_array_elements(v_old) e
      where e ->> 'text' = t.n ->> 'text'
      limit 1
    ) o on true;
  end if;

  insert into public.porty_episodes as pe (
    user_id, conversation_id, started_at, ended_at, turn_count, language,
    summary, open_loops, tickers, actions, snapshot, prompt_version
  ) values (
    p_user_id, v_conv,
    (p ->> 'started_at')::timestamptz,
    (p ->> 'ended_at')::timestamptz,
    (p ->> 'turn_count')::int,
    p ->> 'language',
    p ->> 'summary',
    v_loops,
    v_tickers,
    coalesce(p -> 'actions', '[]'::jsonb),
    case when jsonb_typeof(p -> 'snapshot') = 'object' then p -> 'snapshot' else null end,
    coalesce((p ->> 'prompt_version')::int, 1)
  )
  on conflict (user_id, conversation_id) do update set
    started_at = least(pe.started_at, excluded.started_at),
    ended_at = excluded.ended_at,
    turn_count = excluded.turn_count,
    language = excluded.language,
    summary = excluded.summary,
    open_loops = excluded.open_loops,
    tickers = excluded.tickers,
    actions = excluded.actions,
    snapshot = excluded.snapshot,
    prompt_version = excluded.prompt_version
  where pe.turn_count < excluded.turn_count
  returning pe.id into v_id;

  if v_id is null then
    return jsonb_build_object('saved', false, 'id', null);
  end if;

  -- Cierra los pendientes del episodio anterior que el modelo dio por resueltos.
  for r in
    select x.episode_id, x.loop_id
    from jsonb_to_recordset(coalesce(p -> 'resolved', '[]'::jsonb)) as x(episode_id uuid, loop_id text)
  loop
    update public.porty_episodes pe2
    set open_loops = (
      select coalesce(jsonb_agg(
               case when e ->> 'id' = r.loop_id and e ->> 'status' = 'open'
                    then e || '{"status": "resolved"}'::jsonb else e end
               order by ord), '[]'::jsonb)
      from jsonb_array_elements(pe2.open_loops) with ordinality as t(e, ord))
    where pe2.id = r.episode_id and pe2.user_id = p_user_id and pe2.conversation_id <> v_conv;
  end loop;

  return jsonb_build_object('saved', true, 'id', v_id);
end;
$$;

revoke all on function public.porty_episode_gate(uuid, uuid) from public, anon, authenticated;
revoke all on function public.porty_episode_previous(uuid, uuid) from public, anon, authenticated;
revoke all on function public.porty_episode_save(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.porty_episode_gate(uuid, uuid) to service_role;
grant execute on function public.porty_episode_previous(uuid, uuid) to service_role;
grant execute on function public.porty_episode_save(uuid, jsonb) to service_role;

-- ---------------------------------------------------------------------------
-- RPCs del dueño (authenticated, sobre auth.uid())
-- ---------------------------------------------------------------------------

-- Marca un pendiente como descartado. No falla si el episodio o el pendiente
-- no existen (o no son del usuario): simplemente no cambia nada.
create or replace function public.porty_episode_dismiss_loop(p_episode_id uuid, p_loop_id text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  update public.porty_episodes pe
  set open_loops = (
    select coalesce(jsonb_agg(
             case when e ->> 'id' = p_loop_id
                  then e || '{"status": "dismissed"}'::jsonb else e end
             order by ord), '[]'::jsonb)
    from jsonb_array_elements(pe.open_loops) with ordinality as t(e, ord))
  where pe.id = p_episode_id and pe.user_id = v_uid;
end;
$$;

-- Borra todos los resúmenes del usuario; devuelve cuántos.
create or replace function public.porty_episodes_clear()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_n int;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  delete from public.porty_episodes where user_id = v_uid;
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

revoke all on function public.porty_episode_dismiss_loop(uuid, text) from public, anon, authenticated;
revoke all on function public.porty_episodes_clear() from public, anon, authenticated;
grant execute on function public.porty_episode_dismiss_loop(uuid, text) to authenticated, service_role;
grant execute on function public.porty_episodes_clear() to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Retención (S6): 180 días y como mucho 50 por usuario
-- ---------------------------------------------------------------------------

create or replace function public.porty_episodes_purge()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_old int;
  v_extra int;
begin
  delete from public.porty_episodes where ended_at < now() - interval '180 days';
  get diagnostics v_old = row_count;

  delete from public.porty_episodes
  where id in (
    select id from (
      select id, row_number() over (partition by user_id order by ended_at desc, id) as rn
      from public.porty_episodes
    ) ranked
    where rn > 50
  );
  get diagnostics v_extra = row_count;

  return v_old + v_extra;
end;
$$;

revoke all on function public.porty_episodes_purge() from public, anon, authenticated;
grant execute on function public.porty_episodes_purge() to service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('porty-episodes-retention', '23 6 * * *', $c$select public.porty_episodes_purge()$c$);
  end if;
end $$;
