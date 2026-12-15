-- Videos por activo de la cartera (decisión del usuario del 15/12/2026, spec
-- docs/superpowers/specs/2026-11-20-brief-diario-tech.md D4/P7): gratis en
-- todos los planes. `news-warm` detecta a qué empresas nombra el título de cada
-- video que ya baja de los canales de la allowlist (sin `search.list`) y guarda
-- los símbolos acá; `daily-brief` (scope `feed`) los cruza con la cartera.
--
-- `tickers` = símbolos del EMISOR (subyacente de EE. UU., en el formato de
-- `sec_ticker_cik`: `BRK.B`), no los del usuario: la fila es compartida.
-- Idempotente; la tabla ya tiene RLS y permisos solo para service_role.

alter table public.news_videos
  add column if not exists tickers text[] not null default '{}';

create index if not exists news_videos_tickers_idx
  on public.news_videos using gin (tickers);

-- Símbolos a detectar en los títulos: los de usuarios activos (`app_opened` en
-- los últimos [p_active_days] días) con el brief prendido. A diferencia de
-- `daily_brief_warm_symbols_active` NO pide un dispositivo con zona horaria:
-- los videos se etiquetan una sola vez al bajarlos, y quien no tiene push
-- (o no lo aceptó) también los ve en el feed. Sin user_id en el resultado.
create or replace function public.daily_brief_video_symbols(
  p_limit int default 500,
  p_active_days int default 7
)
returns table (symbol text, holders int)
language sql
stable
security definer
set search_path = public
as $$
  select upper(p.ticker) as symbol, count(distinct p.user_id)::int as holders
    from public.positions p
   where p.quantity > 0
     and public._daily_brief_on(p.user_id)
     and exists (
       select 1 from public.product_events e
        where e.user_id = p.user_id
          and e.name = 'app_opened'
          and e.created_at >= now() - make_interval(days => least(greatest(coalesce(p_active_days, 7), 1), 90))
     )
   group by upper(p.ticker)
   order by holders desc, symbol
   limit least(greatest(coalesce(p_limit, 500), 1), 1000);
$$;

revoke all on function public.daily_brief_video_symbols(int, int) from public, anon, authenticated;
grant execute on function public.daily_brief_video_symbols(int, int) to service_role;
