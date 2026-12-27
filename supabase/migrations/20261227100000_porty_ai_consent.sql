-- Permiso del usuario para mandarle sus datos a OpenAI (App Store 5.1.2(i)).
-- La app lo pide y lo guarda en el teléfono; acá queda copiado para que las
-- tareas del servidor (dreaming, seguimientos, avisos) también lo respeten.
--
-- NULL = nunca lo dio (también las versiones viejas de la app): cuenta como
-- que no hay permiso. `decide` (_shared/porty_agent/guard.ts) lo lee de
-- `agent_budget_status` y, sin permiso, no llama al modelo: los avisos salen
-- con el texto de plantilla y el dreaming se saltea.
--
-- `language`: el idioma de la app. Hasta ahora el servidor lo sacaba de
-- `push_devices`, así que quien no activó las notificaciones recibía los
-- mensajes de Porty en español aunque usara la app en inglés. NULL = versión
-- vieja de la app: sigue valiendo el del dispositivo.

alter table public.porty_agent_settings
  add column if not exists ai_consent boolean,
  add column if not exists language text check (language in ('es', 'en'));

comment on column public.porty_agent_settings.ai_consent is
  'Permiso para mandar datos del usuario a OpenAI. NULL o false: no se llama al modelo.';

comment on column public.porty_agent_settings.language is
  'Idioma de la app (es | en). Le gana al de push_devices en lo que escribe porty-agent.';

-- Igual que en 20261209101000_porty_activity.sql, más `ai_consent`.
create or replace function public.agent_budget_status(p_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_tier text;
  v_cap numeric;
  v_spent numeric;
  v_month_start timestamptz := date_trunc('month', now() at time zone 'utc') at time zone 'utc';
begin
  if p_user_id is null then
    raise exception 'user_required';
  end if;
  v_tier := coalesce(public._effective_tier(p_user_id), 'free');
  select agent_monthly_usd into v_cap from public.plan_limits where tier = v_tier;
  v_cap := coalesce(v_cap, (select agent_monthly_usd from public.plan_limits where tier = 'free'), 0);
  select coalesce(sum(cost_usd), 0) into v_spent
  from public.porty_runs
  where user_id = p_user_id and created_at >= v_month_start and kind <> 'eval';
  return jsonb_build_object(
    'spent_month_usd', v_spent,
    'cap_usd', v_cap,
    'ok', v_spent < v_cap,
    'tier', v_tier,
    'ai_consent', coalesce(
      (select s.ai_consent from public.porty_agent_settings s where s.user_id = p_user_id), false));
end;
$$;
revoke all on function public.agent_budget_status(uuid) from public, anon, authenticated;
grant execute on function public.agent_budget_status(uuid) to service_role;
