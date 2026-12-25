-- Corrige 20261225100000_all_flags_on.sql: el prompt liviano vuelve a estar
-- apagado hasta medirlo con evals. El resto de los interruptores queda prendido
-- para todos (decisión del usuario del 25/12/2026).

update public.app_config
   set value = jsonb_set(value, '{percent}', '0'), updated_at = now()
 where key = 'porty_lean_prompt'
   and value -> 'percent' is distinct from '0'::jsonb;
