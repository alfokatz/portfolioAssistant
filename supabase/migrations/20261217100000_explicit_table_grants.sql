-- Permisos explícitos para las tablas que la app usa directo y que hasta
-- ahora dependían de los "default privileges" de Supabase.
--
-- La rama develop de Supabase no le da esos permisos por defecto a
-- `authenticated`: guardar el perfil del inversor fallaba con
-- "42501: permission denied for table investor_profiles". En producción y
-- en `supabase start` estos grants ya existen (por los default privileges),
-- así que ahí no cambia nada. RLS sigue decidiendo qué filas ve cada uno:
-- las policies de cada tabla no se tocan.
--
-- Cada grant cubre solo las operaciones que las policies de la tabla
-- permiten a `authenticated`.

grant select, insert, update on public.investor_profiles to authenticated;
grant select, insert, update, delete on public.user_memories to authenticated;
grant select, insert, update, delete on public.user_goals to authenticated;
grant select on public.user_subscriptions to authenticated;
grant select on public.ai_usage_monthly to authenticated;

-- Las edge functions (service role) leen y escriben estas tablas.
grant select, insert, update, delete on
  public.investor_profiles,
  public.user_memories,
  public.user_goals,
  public.user_subscriptions,
  public.ai_usage_monthly
to service_role;
