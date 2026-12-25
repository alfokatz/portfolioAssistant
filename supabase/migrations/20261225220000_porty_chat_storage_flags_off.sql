-- Apaga lo que guarda o reutiliza charlas hasta cerrar los pendientes de
-- compliance: DPA con OpenAI, etiquetas de las tiendas y consulta con el
-- abogado (docs/legal/reviews/2026-12-09-porty-agente.md). El resto de los
-- interruptores no cambia (decisión del usuario del 25/12/2026).
--
--   - `porty_episodes`: resúmenes de cada charla.
--   - `porty_dreaming`: ordena la memoria cada semana a partir de ellos.
--   - `porty_answer_feedback`: "Útil / No era eso" y el envío de respuestas.
--
-- Conserva `users`: quien esté en esa lista las sigue teniendo.
--
-- Para prender uno: una migración nueva que ponga `percent` en 100.

update public.app_config
   set value = jsonb_set(value, '{percent}', '0'), updated_at = now()
 where key in ('porty_answer_feedback', 'porty_dreaming', 'porty_episodes')
   and value -> 'percent' is distinct from '0'::jsonb;
