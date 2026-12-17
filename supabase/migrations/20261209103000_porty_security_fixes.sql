-- Arreglos de seguridad de F5b/F6 (revisión 2026-12-09). Idempotente.
--  1. `agent_eval_collect`: la muestra de fondo del juez no toma mensajes de
--     recordatorios (su título/nota/detalle es texto del usuario) ni de
--     mensajes sin agenda conocida (un recordatorio borrado deja schedule_id null).
--  2. Dreaming: episodios y elegibilidad respetan `remember_conversations`.
--  3. Muestras `chat_consented`: tope de 10 por día por usuario (trigger) y
--     las 5 más nuevas por usuario entran al juez de la semana.
--  4. `dream_undo` no pisa ediciones posteriores del usuario y devuelve cuántas salteó.

-- 1 ---------------------------------------------------------------------------
create or replace function public.agent_eval_collect(p_limit int default 50)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_limit int := least(greatest(coalesce(p_limit, 50), 0), 200);
  v_n int;
begin
  with pick as (
    select m.user_id, m.run_id, m.language,
           left(regexp_replace(
             m.title || '. ' || m.body || coalesce('. ' || m.detail, ''),
             '[0-9][0-9.,]*', '#', 'g'), 2000) as answer
    from public.porty_messages m
    where m.run_id is not null and m.kind in ('followup', 'heartbeat')
      and m.created_at > now() - interval '7 days'
      -- Recordatorio = texto del usuario: nunca. Un followup sin agenda (borrada)
      -- tampoco: no se puede saber de qué plantilla venía.
      and (m.kind = 'heartbeat' or exists (
            select 1 from public.porty_schedules sc
             where sc.id = m.schedule_id and sc.template <> 'reminder'))
      and not exists (select 1 from public.porty_eval_samples s where s.run_id = m.run_id)
    order by random()
    limit v_limit
  )
  insert into public.porty_eval_samples (user_id, source, run_id, language, answer, masked)
  select user_id, 'background', run_id, language, answer, true from pick;
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

-- 3 ---------------------------------------------------------------------------
create or replace function public.agent_eval_pending(p_limit int default 50)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  with week as (select date_trunc('week', now() at time zone 'utc') at time zone 'utc' as start),
  open_samples as (
    select s.* from public.porty_eval_samples s, week w
    where s.grade is null and s.created_at > now() - interval '8 days'
      and not exists (
        select 1 from public.porty_runs r
        where r.kind = 'eval' and r.source_id = s.id and r.due_at = w.start)
  ),
  consented as (
    select o.*, row_number() over (partition by o.user_id order by o.created_at desc, o.id) as rn
    from open_samples o where o.source = 'chat_consented'
  ),
  chosen as (
    (select id, source, language, question, answer, tools from consented
       where rn <= 5 order by created_at limit 200)
    union all
    (select id, source, language, question, answer, tools from open_samples
       where source = 'background' order by created_at
       limit least(greatest(coalesce(p_limit, 50), 0), 200))
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', c.id, 'source', c.source, 'language', coalesce(c.language, 'es'),
    'question', c.question, 'answer', c.answer, 'tools', c.tools)), '[]'::jsonb)
  from chosen c;
$$;

create or replace function public._porty_eval_consented_cap()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.source = 'chat_consented' and (
       select count(*) from public.porty_eval_samples s
        where s.user_id = new.user_id and s.source = 'chat_consented'
          and s.created_at > now() - interval '1 day') >= 10 then
    raise exception 'porty_eval_daily_cap' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

drop trigger if exists porty_eval_samples_consented_cap on public.porty_eval_samples;
create trigger porty_eval_samples_consented_cap
  before insert on public.porty_eval_samples
  for each row execute function public._porty_eval_consented_cap();

revoke all on function public._porty_eval_consented_cap() from public, anon, authenticated;

-- 2 ---------------------------------------------------------------------------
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
               and coalesce((select s.remember_conversations from public.porty_agent_settings s
                              where s.user_id = p_user_id), true)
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
         and coalesce((select s.remember_conversations from public.porty_agent_settings s
                        where s.user_id = e.user_id), true)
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

-- 4 ---------------------------------------------------------------------------
-- Cambia el tipo de retorno (void -> jsonb): hay que borrar y recrear.
drop function if exists public.dream_undo(uuid);
create function public.dream_undo(p_run_id uuid)
returns jsonb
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
  v_restored int := 0;
  v_skipped int := 0;
  v_n int;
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

  -- Lo que el dreaming dejó en una memoria lleva `updated_at = finished_at` de
  -- la corrida (misma transacción). Si cambió después, la tocó el usuario: no se pisa.

  -- Lo que creó un merge se va (salvo que el usuario lo haya editado).
  select coalesce(array_agg(x::uuid), '{}') into v_created
    from jsonb_array_elements_text(coalesce(v_run.undo -> 'created', '[]'::jsonb)) x;
  delete from public.user_memories
   where user_id = v_uid and id = any (v_created) and updated_at = v_run.finished_at;
  get diagnostics v_n = row_count;
  v_restored := v_restored + v_n;
  v_skipped := v_skipped + (select count(*) from public.user_memories
                             where user_id = v_uid and id = any (v_created));

  -- Imagen previa: las que siguen como las dejó el dreaming se corrigen; las
  -- editadas después se saltean; las borradas se reinsertan.
  for v_mem in select value from jsonb_array_elements(coalesce(v_run.undo -> 'memories', '[]'::jsonb)) loop
    update public.user_memories set
      category = v_mem ->> 'category',
      content = v_mem ->> 'content',
      source = v_mem ->> 'source',
      created_at = (v_mem ->> 'created_at')::timestamptz,
      updated_at = (v_mem ->> 'updated_at')::timestamptz
     where user_id = v_uid and id = (v_mem ->> 'id')::uuid
       and updated_at = v_run.finished_at;
    if found then
      v_restored := v_restored + 1;
    elsif exists (select 1 from public.user_memories
                   where user_id = v_uid and id = (v_mem ->> 'id')::uuid) then
      v_skipped := v_skipped + 1;
    else
      insert into public.user_memories (id, user_id, category, content, source, created_at, updated_at)
      values ((v_mem ->> 'id')::uuid, v_uid, v_mem ->> 'category', v_mem ->> 'content', v_mem ->> 'source',
              (v_mem ->> 'created_at')::timestamptz, (v_mem ->> 'updated_at')::timestamptz);
      v_restored := v_restored + 1;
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
    if found then
      v_restored := v_restored + 1;
    else
      v_skipped := v_skipped + 1;
    end if;
  end if;
  perform set_config('porty.dream_mode', 'off', true);

  update public.porty_runs set
    undo = null, undo_until = null, reason = 'undone',
    outcome = outcome || jsonb_build_object('undone_at', now(), 'restored', v_restored, 'skipped', v_skipped)
   where id = v_run.id;
  return jsonb_build_object('restored', v_restored, 'skipped', v_skipped);
end;
$$;

revoke all on function public.dream_undo(uuid) from public, anon;
grant execute on function public.dream_undo(uuid) to authenticated, service_role;
revoke all on function public.agent_eval_collect(int) from public, anon, authenticated;
revoke all on function public.agent_eval_pending(int) from public, anon, authenticated;
grant execute on function public.agent_eval_collect(int) to service_role;
grant execute on function public.agent_eval_pending(int) to service_role;
revoke all on function public._porty_dream_item(uuid, uuid, timestamptz, int) from public, anon, authenticated;
revoke all on function public.agent_claim_dream(int, int, timestamptz) from public, anon, authenticated;
grant execute on function public.agent_claim_dream(int, int, timestamptz) to service_role;
