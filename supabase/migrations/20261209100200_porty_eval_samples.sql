-- Porty agente, F5a: muestras de respuestas para mejorar a Porty (evals).
-- Spec: docs/superpowers/specs/2026-12-09-porty-agente-base.md (F5a + S12).
-- Revisión de compliance: docs/legal/reviews/2026-12-09-porty-agente.md (H5).
--
-- Solo se sube una muestra si el usuario la manda a propósito, una por una
-- (`chat_consented`): el insert exige la versión del texto de consentimiento
-- y cuándo lo aceptó. Las muestras de fondo (`background`) las escribe la
-- service role: conservan `user_id` (son dato personal) y vienen ya
-- enmascaradas (`masked`); no existen muestras sin dueño.
--
-- RLS: el usuario inserta (solo `chat_consented`), lee y borra las suyas.
-- Sin update (el juez de F5b escribe `grade` con la service role).
-- Retención: 90 días (`porty_eval_samples_purge`, cron diario).
--
-- Idempotente: se puede volver a correr.

create table if not exists public.porty_eval_samples (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  source text not null check (source in ('chat_consented', 'background')),
  turn_id text check (turn_id is null or char_length(turn_id) between 8 and 64),
  run_id uuid references public.porty_runs (id) on delete cascade,
  language text check (language in ('es', 'en')),
  question text check (char_length(question) <= 500),
  answer text check (char_length(answer) <= 2000),   -- prosa visible, con datos personales tapados
  tools jsonb not null default '[]'::jsonb
    check (jsonb_typeof(tools) = 'array' and pg_column_size(tools) <= 2048),  -- [{name, status}]
  reason text check (reason is null or reason in
    ('too_long', 'didnt_understand', 'wrong_data', 'not_what_i_asked')),
  -- S12: consentimiento de esta muestra (versión del texto y momento).
  consent_version int check (consent_version is null or consent_version >= 1),
  consented_at timestamptz,
  -- background: montos, cantidades y fechas exactas enmascarados antes de guardar.
  masked boolean not null default false,
  grade jsonb check (grade is null or pg_column_size(grade) <= 2048),   -- lo llena el juez (F5b)
  created_at timestamptz not null default now(),
  check (source <> 'chat_consented'
         or (consent_version is not null and consented_at is not null
             and question is not null and answer is not null)),
  check (source <> 'background' or masked)
);

create index if not exists porty_eval_samples_user_created_idx
  on public.porty_eval_samples (user_id, created_at desc);
create index if not exists porty_eval_samples_created_idx
  on public.porty_eval_samples (created_at);
-- Reenviar la misma respuesta no duplica la muestra (la app trata 23505 como ya enviada).
create unique index if not exists porty_eval_samples_consented_turn_uidx
  on public.porty_eval_samples (user_id, turn_id)
  where source = 'chat_consented' and turn_id is not null;

alter table public.porty_eval_samples enable row level security;

drop policy if exists "porty_eval_samples select own" on public.porty_eval_samples;
create policy "porty_eval_samples select own" on public.porty_eval_samples
  for select to authenticated using (user_id = auth.uid());

drop policy if exists "porty_eval_samples insert own" on public.porty_eval_samples;
create policy "porty_eval_samples insert own" on public.porty_eval_samples
  for insert to authenticated
  with check (user_id = auth.uid() and source = 'chat_consented' and grade is null and run_id is null);

drop policy if exists "porty_eval_samples delete own" on public.porty_eval_samples;
create policy "porty_eval_samples delete own" on public.porty_eval_samples
  for delete to authenticated using (user_id = auth.uid());

revoke all on public.porty_eval_samples from public, anon, authenticated;
grant select, insert, delete on public.porty_eval_samples to authenticated;
grant select, insert, update, delete on public.porty_eval_samples to service_role;

-- Retención: 90 días.
create or replace function public.porty_eval_samples_purge()
returns integer
language sql
security definer
set search_path = public
as $$
  with gone as (
    delete from public.porty_eval_samples
    where created_at < now() - interval '90 days'
    returning 1
  )
  select count(*)::int from gone;
$$;

revoke all on function public.porty_eval_samples_purge() from public, anon, authenticated;
grant execute on function public.porty_eval_samples_purge() to service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('porty-eval-samples-retention', '33 6 * * *', $c$select public.porty_eval_samples_purge()$c$);
  end if;
end $$;
