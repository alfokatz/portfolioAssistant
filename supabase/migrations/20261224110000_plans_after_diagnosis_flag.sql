-- Interruptor: mostrar los planes una vez, al cerrar el primer diagnóstico
-- (docs/business/monetization/2026-12-24-auditoria-paywall-expert.md).
--
-- Formato PortyRolloutFlag. Sale prendido (decisión del usuario del
-- 2026-12-24); la app igual no los muestra si la tienda no devuelve precios.
-- Para apagarlo sin publicar la app:
--
--   update public.app_config
--      set value = '{"percent": 0, "users": []}'::jsonb, updated_at = now()
--    where key = 'plans_after_diagnosis';
--
-- `do nothing`: si alguien ya lo tocó a mano, un db push no lo pisa.

insert into public.app_config (key, value)
values ('plans_after_diagnosis', '{"percent": 100, "users": []}'::jsonb)
on conflict (key) do nothing;
