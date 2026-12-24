-- Interruptor: el selector del paywall abre en Anual en vez de Mensual
-- (docs/business/monetization/2026-12-24-auditoria-paywall-expert.md).
--
-- Formato PortyRolloutFlag. Arranca en 0: no cambia nada hasta que el usuario
-- lo prenda. Con 50, la mitad de los usuarios (siempre los mismos, por hash
-- del id) lo ve en Anual:
--
--   update public.app_config
--      set value = '{"percent": 50, "users": []}'::jsonb, updated_at = now()
--    where key = 'paywall_annual_first';
--
-- `do nothing`: si alguien ya lo tocó a mano, un db push no lo pisa.

insert into public.app_config (key, value)
values ('paywall_annual_first', '{"percent": 0, "users": []}'::jsonb)
on conflict (key) do nothing;
