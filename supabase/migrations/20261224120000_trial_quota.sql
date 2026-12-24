-- Tope de consultas durante la prueba gratis de la tienda.
--
-- El webhook de RevenueCat guarda status = 'trialing' mientras dura la prueba:
-- el plan es el mismo, pero el cupo del mes es 100 en vez de 500 / 1000. Al
-- cobrarse el plan, el webhook lo pasa a 'active' y rige el cupo completo (lo
-- ya usado en el mes cuenta).
--
-- Las tres funciones son las vigentes; solo cambia de dónde sale el cupo del
-- mes y get_subscription_status suma is_trial.

create or replace function public._trial_monthly_quota()
returns int
language sql
immutable
as $$ select 100 $$;

-- El cupo del mes de un usuario: el de su plan, o el de la prueba si es menor.
create or replace function public._user_monthly_quota(p_user_id uuid, p_tier text)
returns int
language sql
stable
security definer
set search_path = public
as $$
  select case
    when p_tier <> 'free' and exists (
      select 1 from public.user_subscriptions
      where user_id = p_user_id and status = 'trialing'
    ) then least(public._monthly_quota(p_tier), public._trial_monthly_quota())
    else public._monthly_quota(p_tier)
  end;
$$;

revoke all on function public._trial_monthly_quota() from public, anon, authenticated;
revoke all on function public._user_monthly_quota(uuid, text) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.get_subscription_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_tier text;
  v_status text;
  v_month text;
  v_used int;
  v_limit int;
begin
  if v_user_id is null then
    raise exception 'not_authenticated';
  end if;

  select tier, status
  into v_tier, v_status
  from public.user_subscriptions
  where user_id = v_user_id;

  if v_tier is null then
    insert into public.user_subscriptions (user_id, tier)
    values (v_user_id, 'free')
    on conflict (user_id) do nothing;
    v_tier := 'free';
    v_status := 'active';
  end if;

  if v_status is distinct from 'active' and v_status is distinct from 'trialing' then
    v_tier := 'free';
  end if;

  v_month := public._current_usage_month();
  v_limit := public._user_monthly_quota(v_user_id, v_tier);

  insert into public.ai_usage_monthly (user_id, month, queries_used)
  values (v_user_id, v_month, 0)
  on conflict (user_id, month) do nothing;

  select queries_used
  into v_used
  from public.ai_usage_monthly
  where user_id = v_user_id and month = v_month;

  return jsonb_build_object(
    'tier', v_tier,
    'queries_used', coalesce(v_used, 0),
    'queries_limit', v_limit,
    'month', v_month,
    'is_trial', v_tier <> 'free' and v_status = 'trialing'
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.consume_ai_quota(p_weight integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_tier text;
  v_status text;
  v_month text;
  v_used int;
  v_limit int;
begin
  if v_user_id is null then
    raise exception 'not_authenticated';
  end if;

  if p_weight is null or p_weight < 1 then
    raise exception 'invalid_weight';
  end if;

  select tier, status
  into v_tier, v_status
  from public.user_subscriptions
  where user_id = v_user_id;

  if v_tier is null then
    insert into public.user_subscriptions (user_id, tier)
    values (v_user_id, 'free')
    on conflict (user_id) do nothing;
    v_tier := 'free';
    v_status := 'active';
  end if;

  if v_status is distinct from 'active' and v_status is distinct from 'trialing' then
    v_tier := 'free';
  end if;

  v_month := public._current_usage_month();
  v_limit := public._user_monthly_quota(v_user_id, v_tier);

  insert into public.ai_usage_monthly (user_id, month, queries_used)
  values (v_user_id, v_month, 0)
  on conflict (user_id, month) do nothing;

  select queries_used
  into v_used
  from public.ai_usage_monthly
  where user_id = v_user_id and month = v_month
  for update;

  if coalesce(v_used, 0) + p_weight > v_limit then
    return jsonb_build_object(
      'ok', false,
      'reason', 'quota_exceeded',
      'queries_used', coalesce(v_used, 0),
      'queries_limit', v_limit,
      'tier', v_tier
    );
  end if;

  update public.ai_usage_monthly
  set
    queries_used = coalesce(v_used, 0) + p_weight,
    updated_at = now()
  where user_id = v_user_id and month = v_month;

  return jsonb_build_object(
    'ok', true,
    'queries_used', coalesce(v_used, 0) + p_weight,
    'queries_limit', v_limit,
    'tier', v_tier
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.ai_begin_request(p_user_id uuid, p_turn_id text, p_model text, p_max_rounds integer, p_rate_per_minute integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_tier text;
  v_turn public.ai_turn_usage%rowtype;
  v_used int;
  v_daily_used int;
  v_monthly int;
  v_daily int;
  v_uncharged int;
begin
  if not exists (
    select 1 from public.model_prices where model = p_model and allowed
  ) then
    return jsonb_build_object('ok', false, 'reason', 'model_not_allowed');
  end if;

  if not public.rate_limit_hit(p_user_id, 'ai', p_rate_per_minute) then
    return jsonb_build_object('ok', false, 'reason', 'rate_limited');
  end if;

  v_tier := coalesce(public._effective_tier(p_user_id), 'free');

  insert into public.ai_turn_usage (turn_id, user_id, tier, model)
  values (p_turn_id, p_user_id, v_tier, p_model)
  on conflict (turn_id) do nothing;

  select * into v_turn from public.ai_turn_usage
  where turn_id = p_turn_id
  for update;

  if v_turn.user_id <> p_user_id then
    return jsonb_build_object('ok', false, 'reason', 'turn_mismatch');
  end if;

  if v_turn.round_count >= p_max_rounds then
    return jsonb_build_object('ok', false, 'reason', 'too_many_rounds');
  end if;

  -- Un turno ya cobrado puede seguir (p. ej. el repair de la surface).
  if v_turn.charged_at is null then
    v_monthly := public._user_monthly_quota(p_user_id, v_tier);
    select coalesce(queries_used, 0) into v_used
    from public.ai_usage_monthly
    where user_id = p_user_id and month = public._current_usage_month();
    if coalesce(v_used, 0) >= v_monthly then
      return jsonb_build_object(
        'ok', false, 'reason', 'quota_exceeded',
        'queries_used', coalesce(v_used, 0), 'queries_limit', v_monthly
      );
    end if;

    v_daily := public._daily_quota(v_tier);
    if v_daily is not null then
      select count(*) into v_daily_used from public.ai_turn_usage
      where user_id = p_user_id
        and charged_at >= date_trunc('day', now() at time zone 'utc');
      if v_daily_used >= v_daily then
        return jsonb_build_object(
          'ok', false, 'reason', 'daily_limit', 'daily_limit', v_daily
        );
      end if;
    end if;

    -- Rondas sin cobrar de hoy (incluida la de este turno, si ya tuvo).
    select coalesce(sum(round_count), 0) into v_uncharged
    from public.ai_turn_usage
    where user_id = p_user_id
      and charged_at is null
      and created_at >= date_trunc('day', now() at time zone 'utc');
    if v_uncharged >= public._daily_uncharged_rounds() then
      return jsonb_build_object(
        'ok', false, 'reason', 'daily_limit',
        'daily_limit', coalesce(v_daily, v_monthly), 'cause', 'uncharged_rounds'
      );
    end if;
  end if;

  update public.ai_turn_usage
  set round_count = round_count + 1
  where turn_id = p_turn_id;

  return jsonb_build_object('ok', true, 'tier', v_tier);
end;
$function$;
