-- Porty agente, F6 (ola 2): dreaming semanal.
-- Spec: docs/superpowers/specs/2026-12-09-porty-agente-base.md (F6).
-- Contrato para la app: docs/superpowers/specs/2026-12-09-porty-agenda-contrato.md (sección 13).
--
--   - `agent_claim_dream`: reclama (con lease, por tandas) a los usuarios
--     elegibles de la semana: flag `porty_dreaming`, y episodio o feedback en 7
--     días, o 40 o más memorias. Una corrida `dream` por usuario y semana.
--   - `dream_apply`: aplica en UNA transacción las operaciones de memoria
--     (merge/update/delete) y el estilo, re-validando todo en la base, y guarda
--     la imagen previa en `porty_runs.undo` (tope de 16 KB).
--   - `dream_undo`: deshace una corrida propia dentro de los 7 días, exacto.
--   - `agent_dream_finish`: cierra una corrida sin cambios (silencio, salto, falla).
--   - `porty_runs.undo_until` (legible por la app) y `porty_activity` con
--     `undoable` real para el dreaming.
--   - Trigger de estilo: lo que escribe la app queda con `style_source = 'user'`.
--   - Cron de los domingos 07:00 UTC (cada 10 minutos hasta las 09:50: tandas).
--
-- Idempotente: se puede volver a correr.

-- ---------------------------------------------------------------------------
-- Columnas y gasto
-- ---------------------------------------------------------------------------

alter table public.porty_runs add column if not exists undo_until timestamptz;

grant select (undo_until) on public.porty_runs to authenticated;

-- El gasto del modelo también se anota en las corridas de dreaming.
create or replace function public.agent_run_spend(
  p_run_id uuid, p_model text, p_prompt int, p_cached int, p_completion int, p_cost numeric
)
returns void
language sql
security definer
set search_path = public
as $$
  update public.porty_runs set
    model = coalesce(nullif(p_model, ''), model),
    prompt_tokens = prompt_tokens + greatest(coalesce(p_prompt, 0), 0),
    cached_tokens = cached_tokens + greatest(coalesce(p_cached, 0), 0),
    completion_tokens = completion_tokens + greatest(coalesce(p_completion, 0), 0),
    cost_usd = cost_usd + greatest(coalesce(p_cost, 0), 0)
  where id = p_run_id and kind in ('followup', 'heartbeat', 'dream');
$$;

revoke all on function public.agent_run_spend(uuid, text, int, int, int, numeric) from public, anon, authenticated;
grant execute on function public.agent_run_spend(uuid, text, int, int, int, numeric) to service_role;

-- ---------------------------------------------------------------------------
-- Triggers: estilo del usuario y `updated_at` de las memorias
-- ---------------------------------------------------------------------------

-- Todo cambio de estilo que NO viene del dreaming (`dream_apply`/`dream_undo`
-- marcan la transacción) lo hizo el usuario: queda `style_source = 'user'` y
-- la app no puede falsear ni la fuente ni la fecha. Las cuatro columnas en
-- null = "que decida Porty" (la fuente vuelve a null).
create or replace function public._porty_style_guard()
returns trigger
language plpgsql
as $$
declare
  v_changed boolean;
begin
  if current_setting('porty.dream_mode', true) in ('apply', 'restore') then
    return new;
  end if;
  if tg_op = 'INSERT' then
    v_changed := new.answer_length is not null or new.answer_level is not null
      or new.answer_tone is not null or new.style_notes is not null;
  else
    v_changed := (new.answer_length, new.answer_level, new.answer_tone, new.style_notes)
      is distinct from (old.answer_length, old.answer_level, old.answer_tone, old.style_notes);
  end if;
  if v_changed then
    if new.answer_length is null and new.answer_level is null
       and new.answer_tone is null and new.style_notes is null then
      new.style_source := null;
    else
      new.style_source := 'user';
    end if;
    new.style_updated_at := now();
  elsif tg_op = 'UPDATE' then
    new.style_source := old.style_source;
    new.style_updated_at := old.style_updated_at;
  else
    new.style_source := null;
    new.style_updated_at := null;
  end if;
  return new;
end;
$$;

drop trigger if exists porty_agent_settings_style_guard on public.porty_agent_settings;
create trigger porty_agent_settings_style_guard
  before insert or update on public.porty_agent_settings
  for each row execute function public._porty_style_guard();

-- Igual que antes, salvo que `dream_undo` restaura el `updated_at` exacto.
create or replace function public.touch_user_memory_updated_at()
returns trigger
language plpgsql
as $$
begin
  if current_setting('porty.dream_mode', true) = 'restore' then
    return new;
  end if;
  new.updated_at = now();
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Cron: ¿hay algún usuario con el flag prendido?
-- ---------------------------------------------------------------------------

create or replace function public._porty_dream_cron_on()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((
    select jsonb_typeof(value) = 'object' and (
      (case when jsonb_typeof(value -> 'percent') = 'number' then (value ->> 'percent')::numeric else 0 end) > 0
      or (case when jsonb_typeof(value -> 'users') = 'array' then jsonb_array_length(value -> 'users') else 0 end) > 0)
    from public.app_config where key = 'porty_dreaming'), false);
$$;

-- ---------------------------------------------------------------------------
-- Entrada del modelo
-- ---------------------------------------------------------------------------

-- Lo que ve el runner de una corrida: memorias (con id y source), resúmenes de
-- episodios de 7 días, feedback por motivo y estilo actual. El texto sale tal
-- cual está guardado; el runner lo limpia de datos personales antes del modelo.
create or replace function public._porty_dream_item(p_run_id uuid, p_user_id uuid, p_due timestamptz, p_attempt int)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'run_id', p_run_id,
    'user_id', p_user_id,
    'kind', 'dream',
    'due_at', p_due,
    'attempt', p_attempt,
    'tier', coalesce(public._effective_tier(p_user_id), 'free'),
    'locale', case when coalesce((select d.locale from public.push_devices d
                                  where d.user_id = p_user_id order by d.last_seen_at desc limit 1), 'es')
                        ilike 'en%' then 'en' else 'es' end,
    'spent_usd', coalesce((select r.cost_usd from public.porty_runs r where r.id = p_run_id), 0),
    'memories', coalesce((
      select jsonb_agg(jsonb_build_object('id', m.id, 'category', m.category, 'content', m.content, 'source', m.source)
                       order by m.updated_at desc)
      from (select * from public.user_memories where user_id = p_user_id order by updated_at desc limit 60) m
    ), '[]'::jsonb),
    'episodes', coalesce((
      select jsonb_agg(e.summary order by e.ended_at desc)
      from (select summary, ended_at from public.porty_episodes
             where user_id = p_user_id and ended_at > now() - interval '7 days'
             order by ended_at desc limit 10) e
    ), '[]'::jsonb),
    'feedback', (
      select jsonb_build_object(
        'useful', count(*) filter (where f.props ->> 'rating' = 'useful'),
        'not_it', count(*) filter (where f.props ->> 'rating' = 'not_it'),
        'reasons', coalesce((
          select jsonb_object_agg(x.reason, x.n)
          from (select f2.props ->> 'reason' as reason, count(*) as n
                  from public.product_events f2
                 where f2.user_id = p_user_id and f2.name = 'assistant_feedback'
                   and f2.created_at > now() - interval '7 days'
                   and f2.props ->> 'reason' in ('too_long', 'didnt_understand', 'wrong_data', 'not_what_i_asked')
                 group by 1) x
        ), '{}'::jsonb))
      from public.product_events f
      where f.user_id = p_user_id and f.name = 'assistant_feedback' and f.created_at > now() - interval '7 days'
    ),
    'style', (
      select jsonb_build_object('length', s.answer_length, 'level', s.answer_level, 'tone', s.answer_tone,
                                'notes', s.style_notes, 'source', s.style_source)
      from public.porty_agent_settings s where s.user_id = p_user_id
    )
  );
$$;

-- Reclama las corridas de dreaming de la semana (domingo 00:00 UTC es la clave).
-- Cada llamada toma hasta p_limit usuarios nuevos y los reintentos con lease
-- vencido; `unique (kind, source_id, due_at)` hace idempotente la semana.
create or replace function public.agent_claim_dream(
  p_limit int default 50, p_lease_seconds int default 300, p_now timestamptz default now()
)
returns setof jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_now timestamptz := coalesce(p_now, now());   -- `p_now` solo lo usan los tests
  v_limit int := least(greatest(coalesce(p_limit, 50), 1), 200);
  v_lease int := least(greatest(coalesce(p_lease_seconds, 300), 30), 3600);
  v_week timestamptz := (date_trunc('week', (v_now at time zone 'utc') + interval '1 day') - interval '1 day') at time zone 'utc';
  v_user uuid;
  v_run record;
  v_run_id uuid;
  v_count int := 0;
begin
  -- 0. Agotaron los 3 intentos con el lease vencido: fallaron. Y la imagen
  -- previa (texto de memorias) no se guarda más allá de la ventana de deshacer.
  update public.porty_runs set status = 'failed', reason = 'error', finished_at = v_now
   where kind = 'dream' and status = 'running' and attempts >= 3 and locked_until < v_now;
  update public.porty_runs set undo = null, undo_until = null
   where kind = 'dream' and undo is not null and undo_until is not null and undo_until < v_now;

  -- 1. Elegibles que todavía no tienen corrida esta semana.
  for v_user in
    select c.user_id
    from (
      select e.user_id from public.porty_episodes e where e.ended_at > v_now - interval '7 days'
      union
      select pe.user_id from public.product_events pe
       where pe.name = 'assistant_feedback' and pe.created_at > v_now - interval '7 days'
      union
      select m.user_id from public.user_memories m group by m.user_id having count(*) >= 40
    ) c
    where public._rollout_on('porty_dreaming', c.user_id)
      and not exists (select 1 from public.porty_runs r
                       where r.kind = 'dream' and r.source_id = c.user_id and r.due_at = v_week)
    order by c.user_id
  loop
    exit when v_count >= v_limit;
    v_run_id := null;
    insert into public.porty_runs (user_id, kind, source_id, due_at, status, attempts, locked_until)
    values (v_user, 'dream', v_user, v_week, 'running', 1, v_now + make_interval(secs => v_lease))
    on conflict (kind, source_id, due_at) do nothing
    returning id into v_run_id;
    if v_run_id is not null then
      v_count := v_count + 1;
      return next public._porty_dream_item(v_run_id, v_user, v_week, 1);
    end if;
  end loop;

  -- 2. Reintentos: lease vencido y espera exponencial (lease x 3^(intento-1)).
  for v_run in
    select r.* from public.porty_runs r
    where r.kind = 'dream' and r.status = 'running' and r.attempts < 3
      and r.locked_until + make_interval(secs => v_lease * power(3, r.attempts - 1)::int) < v_now
    order by r.locked_until
    limit v_limit
    for update of r skip locked
  loop
    update public.porty_runs
       set attempts = attempts + 1, locked_until = v_now + make_interval(secs => v_lease)
     where id = v_run.id;
    return next public._porty_dream_item(v_run.id, v_run.user_id, v_run.due_at, v_run.attempts + 1);
  end loop;
  return;
end;
$$;

-- Cierra una corrida sin cambios de memoria (nada que ordenar, salto, falla).
create or replace function public.agent_dream_finish(
  p_run_id uuid, p_status text, p_reason text default null, p_looked jsonb default '{}'::jsonb
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_status not in ('silent', 'skipped', 'failed', 'degraded') then
    raise exception 'invalid_status';
  end if;
  update public.porty_runs set
    status = p_status,
    reason = nullif(p_reason, ''),
    looked_at = case when jsonb_typeof(p_looked) = 'object' then p_looked else looked_at end,
    locked_until = null,
    finished_at = now()
  where id = p_run_id and kind = 'dream' and status = 'running';
  if not found and not exists (select 1 from public.porty_runs where id = p_run_id and kind = 'dream') then
    raise exception 'run_not_found';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- dream_apply
-- ---------------------------------------------------------------------------

-- p_ops: [{"op":"merge","ids":[uuid..],"content":"…"} | {"op":"update","id":uuid,"content":"…"}
--         | {"op":"delete","id":uuid}]
-- p_style: {"length","level","tone","notes"} (claves ausentes o null = sin cambio)
-- Devuelve {"applied", "merged", "merged_from", "updated", "deleted", "style_changed", "status"}.
-- La base vuelve a validar todo lo que el runner ya validó: si algo no cierra
-- levanta una excepción y no se aplica NADA.
create or replace function public.dream_apply(p_user_id uuid, p_run_id uuid, p_ops jsonb, p_style jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_run public.porty_runs;
  v_ops jsonb := coalesce(p_ops, '[]'::jsonb);
  v_op jsonb;
  v_kind text;
  v_ids uuid[];
  v_all uuid[] := '{}';
  v_id_txt text;
  v_content text;
  v_n int;
  v_cats int;
  v_cat text;
  v_image jsonb := '[]'::jsonb;
  v_created uuid[] := '{}';
  v_new uuid;
  v_merged int := 0;
  v_merged_from int := 0;
  v_updated int := 0;
  v_deleted int := 0;
  v_style_changed boolean := false;
  v_style_image jsonb := null;
  v_settings public.porty_agent_settings;
  v_has_settings boolean;
  v_len text; v_lvl text; v_tone text; v_notes text;
  v_undo jsonb;
  v_now timestamptz := now();
begin
  if p_user_id is null or p_run_id is null then
    raise exception 'invalid_args';
  end if;
  select * into v_run from public.porty_runs
   where id = p_run_id and user_id = p_user_id and kind = 'dream' for update;
  if not found then
    raise exception 'run_not_found';
  end if;
  if v_run.status <> 'running' then
    raise exception 'run_not_open';
  end if;
  if jsonb_typeof(v_ops) <> 'array' then
    raise exception 'invalid_ops';
  end if;
  if jsonb_array_length(v_ops) > 10 then
    raise exception 'too_many_ops';
  end if;
  if p_style is not null and jsonb_typeof(p_style) not in ('object', 'null') then
    raise exception 'invalid_style';
  end if;

  -- 1. Validación completa antes de tocar nada.
  for v_op in select value from jsonb_array_elements(v_ops) loop
    if jsonb_typeof(v_op) is distinct from 'object' then
      raise exception 'invalid_op';
    end if;
    v_kind := v_op ->> 'op';
    if v_kind not in ('merge', 'update', 'delete') then
      raise exception 'invalid_op';
    end if;
    begin
      if v_kind = 'merge' then
        if jsonb_typeof(v_op -> 'ids') is distinct from 'array' then
          raise exception 'invalid_op';
        end if;
        select coalesce(array_agg(x::uuid), '{}') into v_ids from jsonb_array_elements_text(v_op -> 'ids') x;
      else
        v_id_txt := v_op ->> 'id';
        if v_id_txt is null then
          raise exception 'invalid_op';
        end if;
        v_ids := array[v_id_txt::uuid];
      end if;
    exception when invalid_text_representation then
      raise exception 'invalid_op';
    end;
    if cardinality(v_ids) <> (select count(distinct i) from unnest(v_ids) i) then
      raise exception 'invalid_op';
    end if;
    if v_kind = 'merge' and cardinality(v_ids) not between 2 and 4 then
      raise exception 'invalid_merge';
    end if;
    if v_kind <> 'merge' and cardinality(v_ids) <> 1 then
      raise exception 'invalid_op';
    end if;
    -- Ids disjuntos entre operaciones.
    if v_all && v_ids then
      raise exception 'invalid_op';
    end if;
    v_all := v_all || v_ids;
    -- Existen, son del usuario y NINGUNA es suya (`source = 'user'`).
    select count(*), count(distinct category) into v_n, v_cats
      from public.user_memories
     where user_id = p_user_id and id = any (v_ids) and source <> 'user';
    if v_n <> cardinality(v_ids) then
      raise exception 'invalid_op';
    end if;
    if v_kind = 'merge' and v_cats <> 1 then
      raise exception 'invalid_merge';
    end if;
    if v_kind <> 'delete' then
      if jsonb_typeof(v_op -> 'content') is distinct from 'string'
         or char_length(btrim(v_op ->> 'content')) not between 1 and 280 then
        raise exception 'invalid_content';
      end if;
    end if;
  end loop;

  -- Estilo: solo si el usuario no lo fijó a mano.
  select * into v_settings from public.porty_agent_settings where user_id = p_user_id for update;
  v_has_settings := found;
  if p_style is not null and jsonb_typeof(p_style) = 'object' and coalesce(v_settings.style_source, '') <> 'user' then
    v_len := p_style ->> 'length';
    v_lvl := p_style ->> 'level';
    v_tone := p_style ->> 'tone';
    v_notes := nullif(btrim(coalesce(p_style ->> 'notes', '')), '');
    if v_len is not null and v_len not in ('short', 'medium', 'long') then raise exception 'invalid_style'; end if;
    if v_lvl is not null and v_lvl not in ('basic', 'intermediate', 'advanced') then raise exception 'invalid_style'; end if;
    if v_tone is not null and v_tone not in ('casual', 'neutral') then raise exception 'invalid_style'; end if;
    if v_notes is not null and char_length(v_notes) > 140 then raise exception 'invalid_style'; end if;
    v_len := coalesce(v_len, v_settings.answer_length);
    v_lvl := coalesce(v_lvl, v_settings.answer_level);
    v_tone := coalesce(v_tone, v_settings.answer_tone);
    v_notes := coalesce(v_notes, v_settings.style_notes);
    v_style_changed := (v_len, v_lvl, v_tone, v_notes)
      is distinct from (v_settings.answer_length, v_settings.answer_level, v_settings.answer_tone, v_settings.style_notes);
  end if;

  -- 2. Imagen previa (solo lo que se toca).
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', m.id, 'category', m.category, 'content', m.content, 'source', m.source,
           'created_at', m.created_at, 'updated_at', m.updated_at) order by m.created_at, m.id), '[]'::jsonb)
    into v_image
    from public.user_memories m where m.user_id = p_user_id and m.id = any (v_all);
  if v_style_changed then
    v_style_image := jsonb_build_object(
      'length', v_settings.answer_length, 'level', v_settings.answer_level, 'tone', v_settings.answer_tone,
      'notes', v_settings.style_notes, 'source', v_settings.style_source,
      'updated_at', v_settings.style_updated_at, 'applied_at', v_now);
  end if;
  -- Con tope de 15000 bytes de texto (la columna acepta 16 KB comprimidos o no).
  if octet_length(jsonb_build_object('memories', v_image, 'style', v_style_image, 'created', '[]'::jsonb)::text) > 14000 then
    raise exception 'undo_too_large';
  end if;

  -- 3. Aplicar.
  perform set_config('porty.dream_mode', 'apply', true);
  for v_op in select value from jsonb_array_elements(v_ops) loop
    v_kind := v_op ->> 'op';
    v_content := btrim(coalesce(v_op ->> 'content', ''));
    if v_kind = 'delete' then
      delete from public.user_memories where user_id = p_user_id and id = (v_op ->> 'id')::uuid;
      v_deleted := v_deleted + 1;
    elsif v_kind = 'update' then
      update public.user_memories set content = v_content
       where user_id = p_user_id and id = (v_op ->> 'id')::uuid;
      v_updated := v_updated + 1;
    else
      select coalesce(array_agg(x::uuid), '{}') into v_ids from jsonb_array_elements_text(v_op -> 'ids') x;
      select category into v_cat from public.user_memories where user_id = p_user_id and id = v_ids[1];
      delete from public.user_memories where user_id = p_user_id and id = any (v_ids);
      insert into public.user_memories (user_id, category, content, source)
      values (p_user_id, v_cat, v_content, 'porty') returning id into v_new;
      v_created := v_created || v_new;
      v_merged := v_merged + 1;
      v_merged_from := v_merged_from + cardinality(v_ids);
    end if;
  end loop;

  if v_style_changed then
    if v_has_settings then
      update public.porty_agent_settings set
        answer_length = v_len, answer_level = v_lvl, answer_tone = v_tone, style_notes = v_notes,
        style_source = 'dream', style_updated_at = v_now
       where user_id = p_user_id;
    else
      insert into public.porty_agent_settings (user_id, answer_length, answer_level, answer_tone, style_notes, style_source, style_updated_at)
      values (p_user_id, v_len, v_lvl, v_tone, v_notes, 'dream', v_now);
    end if;
  end if;
  perform set_config('porty.dream_mode', 'off', true);

  -- 4. Cierre de la corrida.
  if v_merged + v_updated + v_deleted = 0 and not v_style_changed then
    update public.porty_runs set
      status = 'silent', reason = 'no_signal', locked_until = null, finished_at = now(),
      looked_at = jsonb_build_object('memories', (select count(*) from public.user_memories where user_id = p_user_id),
                                     'ops', 0, 'merged', 0, 'merged_from', 0, 'updated', 0, 'deleted', 0,
                                     'style_changed', false)
     where id = p_run_id;
    return jsonb_build_object('status', 'silent', 'applied', 0, 'merged', 0, 'merged_from', 0,
                              'updated', 0, 'deleted', 0, 'style_changed', false);
  end if;

  v_undo := jsonb_build_object('memories', v_image, 'created', to_jsonb(v_created), 'style', v_style_image);
  update public.porty_runs set
    status = 'done', reason = null, locked_until = null, finished_at = now(),
    undo = v_undo, undo_until = v_now + interval '7 days',
    looked_at = jsonb_build_object(
      'memories', (select count(*) from public.user_memories where user_id = p_user_id) + v_merged_from - v_merged + v_deleted,
      'ops', jsonb_array_length(v_ops), 'merged', v_merged, 'merged_from', v_merged_from,
      'updated', v_updated, 'deleted', v_deleted, 'style_changed', v_style_changed)
   where id = p_run_id;
  return jsonb_build_object('status', 'done', 'applied', v_merged + v_updated + v_deleted,
                            'merged', v_merged, 'merged_from', v_merged_from, 'updated', v_updated,
                            'deleted', v_deleted, 'style_changed', v_style_changed);
end;
$$;

-- ---------------------------------------------------------------------------
-- dream_undo
-- ---------------------------------------------------------------------------

-- Deshace una corrida PROPIA dentro de la ventana de 7 días. Todo o nada:
-- si al restaurar no entran las memorias (tope de 60), no se aplica nada.
create or replace function public.dream_undo(p_run_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_run public.porty_runs;
  v_mem jsonb;
  v_style jsonb;
  v_created uuid[];
begin
  if v_uid is null then
    raise exception 'unauthorized' using errcode = 'P0001';
  end if;
  select * into v_run from public.porty_runs
   where id = p_run_id and user_id = v_uid and kind = 'dream' and status = 'done'
     and undo is not null and undo_until is not null and undo_until > now()
   for update;
  if not found then
    raise exception 'porty_dream_not_undoable' using errcode = 'P0001';
  end if;

  perform set_config('porty.dream_mode', 'restore', true);

  -- Lo que creó un merge se va.
  select coalesce(array_agg(x::uuid), '{}') into v_created
    from jsonb_array_elements_text(coalesce(v_run.undo -> 'created', '[]'::jsonb)) x;
  delete from public.user_memories where user_id = v_uid and id = any (v_created);

  -- Imagen previa: las que siguen existiendo se corrigen, las borradas se reinsertan.
  for v_mem in select value from jsonb_array_elements(coalesce(v_run.undo -> 'memories', '[]'::jsonb)) loop
    update public.user_memories set
      category = v_mem ->> 'category',
      content = v_mem ->> 'content',
      source = v_mem ->> 'source',
      created_at = (v_mem ->> 'created_at')::timestamptz,
      updated_at = (v_mem ->> 'updated_at')::timestamptz
     where user_id = v_uid and id = (v_mem ->> 'id')::uuid;
    if not found then
      insert into public.user_memories (id, user_id, category, content, source, created_at, updated_at)
      values ((v_mem ->> 'id')::uuid, v_uid, v_mem ->> 'category', v_mem ->> 'content', v_mem ->> 'source',
              (v_mem ->> 'created_at')::timestamptz, (v_mem ->> 'updated_at')::timestamptz);
    end if;
  end loop;

  -- Estilo: solo si nadie lo tocó desde que lo fijó el dreaming.
  v_style := v_run.undo -> 'style';
  if v_style is not null and jsonb_typeof(v_style) = 'object' then
    update public.porty_agent_settings set
      answer_length = v_style ->> 'length',
      answer_level = v_style ->> 'level',
      answer_tone = v_style ->> 'tone',
      style_notes = v_style ->> 'notes',
      style_source = v_style ->> 'source',
      style_updated_at = (v_style ->> 'updated_at')::timestamptz
     where user_id = v_uid and style_source = 'dream'
       and style_updated_at = (v_style ->> 'applied_at')::timestamptz;
  end if;
  perform set_config('porty.dream_mode', 'off', true);

  update public.porty_runs set
    undo = null, undo_until = null, reason = 'undone',
    outcome = outcome || jsonb_build_object('undone_at', now())
   where id = v_run.id;
end;
$$;

-- ---------------------------------------------------------------------------
-- "Lo que hizo Porty": `undoable` real para el dreaming
-- ---------------------------------------------------------------------------

-- Misma definición que 20261209101000, con `undo_until` legible y el rótulo del
-- dreaming con sus números. Solo lee columnas que `authenticated` puede leer.
create or replace view public.porty_activity
with (security_invoker = on) as
select
  a.user_id,
  a.id,
  a.created_at as at,
  'chat'::text as source,
  a.kind,
  a.label_key,
  a.label_args,
  a.status,
  null::text as reason,
  (a.status = 'done' and a.undo is not null and a.undo_until is not null and a.undo_until > now()) as undoable,
  a.undo_until
from public.porty_actions a
union all
select
  r.user_id,
  r.id,
  r.created_at as at,
  'background'::text as source,
  r.kind,
  case
    when r.status = 'silent' then 'activity_run_silent'
    when r.status in ('skipped', 'failed') then 'activity_run_' || r.status
    else 'activity_run_' || r.kind
  end as label_key,
  case
    when r.status = 'silent' then jsonb_build_object(
      'items', case
        when r.looked_at ->> 'items' ~ '^[0-9]{1,6}$' then (r.looked_at ->> 'items')::int
        when r.kind = 'dream' and r.looked_at ->> 'memories' ~ '^[0-9]{1,6}$' then (r.looked_at ->> 'memories')::int
        else 0 end)
    when r.status in ('skipped', 'failed') then '{}'::jsonb
    when r.kind = 'heartbeat' then jsonb_strip_nulls(jsonb_build_object(
      'message_id', r.message_id, 'signal', r.looked_at ->> 'kind'))
    when r.kind = 'followup' then jsonb_strip_nulls(jsonb_build_object('message_id', r.message_id))
    when r.kind = 'dream' then jsonb_build_object(
      'merged_from', case when r.looked_at ->> 'merged_from' ~ '^[0-9]{1,3}$' then (r.looked_at ->> 'merged_from')::int else 0 end,
      'updated', case when r.looked_at ->> 'updated' ~ '^[0-9]{1,3}$' then (r.looked_at ->> 'updated')::int else 0 end,
      'deleted', case when r.looked_at ->> 'deleted' ~ '^[0-9]{1,3}$' then (r.looked_at ->> 'deleted')::int else 0 end,
      'style_changed', coalesce(r.looked_at ->> 'style_changed' = 'true', false))
    else '{}'::jsonb
  end as label_args,
  r.status,
  r.reason,
  (r.kind = 'dream' and r.status = 'done' and r.undo_until is not null and r.undo_until > now()) as undoable,
  case when r.kind = 'dream' then r.undo_until else null::timestamptz end as undo_until
from public.porty_runs r
where r.visible and r.kind in ('followup', 'heartbeat', 'dream') and r.status <> 'running';

revoke all on public.porty_activity from public, anon, authenticated;
grant select on public.porty_activity to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Permisos y cron
-- ---------------------------------------------------------------------------

revoke all on function public._porty_style_guard() from public, anon, authenticated;
revoke all on function public._porty_dream_cron_on() from public, anon, authenticated;
revoke all on function public._porty_dream_item(uuid, uuid, timestamptz, int) from public, anon, authenticated;
revoke all on function public.agent_claim_dream(int, int, timestamptz) from public, anon, authenticated;
revoke all on function public.agent_dream_finish(uuid, text, text, jsonb) from public, anon, authenticated;
revoke all on function public.dream_apply(uuid, uuid, jsonb, jsonb) from public, anon, authenticated;
revoke all on function public.dream_undo(uuid) from public, anon;
grant execute on function public._porty_dream_cron_on() to service_role;
grant execute on function public.agent_claim_dream(int, int, timestamptz) to service_role;
grant execute on function public.agent_dream_finish(uuid, text, text, jsonb) to service_role;
grant execute on function public.dream_apply(uuid, uuid, jsonb, jsonb) to service_role;
grant execute on function public.dream_undo(uuid) to authenticated, service_role;

-- Domingos 07:00 UTC y cada 10 minutos hasta las 09:50: tandas de 50 con lease.
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'porty-agent-dream', '*/10 7-9 * * 0',
      $c$select public._call_function('porty-agent', '{"job": "dream"}'::jsonb) where public._porty_dream_cron_on()$c$
    );
  end if;
end $$;
