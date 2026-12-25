-- Test de 20261215100000_news_videos_tickers.sql (videos por activo de la
-- cartera): columna `tickers`, índice GIN, consulta por solapamiento y la RPC
-- `daily_brief_video_symbols` (usuarios activos, brief prendido, sin
-- dispositivo, sin user_id, solo service_role).
--
-- Corre contra una base con las migraciones aplicadas (supabase start). Si
-- termina, imprime NEWS_VIDEOS_TICKERS_DB_TEST_OK.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/news_videos_tickers_db_test.sql
--
-- Todo corre dentro de una transacción que se deshace al final.
--
-- Usuarios (todos con brief prendido salvo v4):
--   v1 activo: NVDA, AAPL.BA (sin dispositivo)   v2 activo: NVDA
--   v3 inactivo (sin app_opened): TSLA           v4 activo pero con el brief apagado: KO
--   v5 activo, sin posiciones (una posición cerrada se borra: `positions`
--   no admite quantity 0)

begin;

-- Este test parte de los interruptores apagados (20261225100000 los prende).
update public.app_config set value = jsonb_set(value, '{percent}', '0')
 where key = 'daily_brief' or key like 'porty\_%';

insert into auth.users (id, email, created_at) values
  ('00000000-0000-0000-0000-0000000c0b01', 'v1@test.local', now()),
  ('00000000-0000-0000-0000-0000000c0b02', 'v2@test.local', now()),
  ('00000000-0000-0000-0000-0000000c0b03', 'v3@test.local', now()),
  ('00000000-0000-0000-0000-0000000c0b04', 'v4@test.local', now()),
  ('00000000-0000-0000-0000-0000000c0b05', 'v5@test.local', now());

insert into public.positions (id, user_id, ticker, quantity, purchase_price, purchase_date) values
  (gen_random_uuid(), '00000000-0000-0000-0000-0000000c0b01', 'NVDA', 10, 100, now()),
  (gen_random_uuid(), '00000000-0000-0000-0000-0000000c0b01', 'AAPL.BA', 5, 100, now()),
  (gen_random_uuid(), '00000000-0000-0000-0000-0000000c0b02', 'nvda', 3, 100, now()),
  (gen_random_uuid(), '00000000-0000-0000-0000-0000000c0b03', 'TSLA', 1, 100, now()),
  (gen_random_uuid(), '00000000-0000-0000-0000-0000000c0b04', 'KO', 1, 100, now());

insert into public.product_events (user_id, name, created_at) values
  ('00000000-0000-0000-0000-0000000c0b01', 'app_opened', now() - interval '1 day'),
  ('00000000-0000-0000-0000-0000000c0b02', 'app_opened', now() - interval '3 days'),
  ('00000000-0000-0000-0000-0000000c0b03', 'app_opened', now() - interval '30 days'),
  ('00000000-0000-0000-0000-0000000c0b04', 'app_opened', now() - interval '1 day'),
  ('00000000-0000-0000-0000-0000000c0b05', 'app_opened', now() - interval '1 day');

-- Brief prendido para todos menos v4.
update public.app_config
   set value = jsonb_set(value, '{users}', jsonb_build_array(
     '00000000-0000-0000-0000-0000000c0b01', '00000000-0000-0000-0000-0000000c0b02',
     '00000000-0000-0000-0000-0000000c0b03', '00000000-0000-0000-0000-0000000c0b05'))
 where key = 'daily_brief';

create function pg_temp.check_true(label text, ok boolean) returns void language plpgsql as $$
begin
  if ok is not true then raise exception '%', label; end if;
end;
$$;

-- ── 1. Columna e índice ─────────────────────────────────────────────────────

do $$
begin
  perform pg_temp.check_true('news_videos.tickers: text[] not null default {}', exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'news_videos' and column_name = 'tickers'
       and data_type = 'ARRAY' and udt_name = '_text' and is_nullable = 'NO' and column_default like '%{}%'));
  perform pg_temp.check_true('índice GIN sobre tickers', exists (
    select 1 from pg_indexes
     where schemaname = 'public' and tablename = 'news_videos' and indexname = 'news_videos_tickers_idx'
       and indexdef ilike '%using gin (tickers)%'));
end $$;

-- ── 2. Un video sin tickers los tiene vacíos; el solapamiento encuentra al emisor ──

insert into public.video_channel_allowlist (channel_id, uploads_playlist_id, name, lang)
values ('UCbbbbbbbbbbbbbbbbbbbbbb', 'UUbbbbbbbbbbbbbbbbbbbbbb', 'Canal de prueba', 'es');
insert into public.news_videos (video_id, channel_id, title, published_at, lang, region) values
  ('tick0000001', 'UCbbbbbbbbbbbbbbbbbbbbbb', 'Sin etiqueta', now(), 'es', 'global');
insert into public.news_videos (video_id, channel_id, title, published_at, lang, region, tickers) values
  ('tick0000002', 'UCbbbbbbbbbbbbbbbbbbbbbb', 'Nvidia y Apple', now(), 'es', 'global', array['NVDA', 'AAPL']);

do $$
begin
  perform pg_temp.check_true('default: sin tickers', (
    select tickers = '{}' from public.news_videos where video_id = 'tick0000001'));
  perform pg_temp.check_true('solapa con AAPL', (
    select count(*) = 1 from public.news_videos where tickers && array['AAPL', 'KO']));
  perform pg_temp.check_true('no solapa con KO', not exists (
    select 1 from public.news_videos where tickers && array['KO']));
end $$;

-- ── 3. Símbolos a detectar ──────────────────────────────────────────────────

do $$
declare
  v_symbols text[];
begin
  select array_agg(symbol order by symbol) into v_symbols from public.daily_brief_video_symbols(500, 7);
  -- v1 (sin dispositivo) y v2 cuentan; v3 inactivo, v4 sin brief y v5 con la posición cerrada, no.
  perform pg_temp.check_true('símbolos: ' || coalesce(v_symbols::text, 'null'),
    v_symbols = array['AAPL.BA', 'NVDA']);
  perform pg_temp.check_true('NVDA lo tienen 2 usuarios (mayúsculas unificadas)', (
    select holders = 2 from public.daily_brief_video_symbols(500, 7) where symbol = 'NVDA'));
  -- Con una ventana más ancha entra v3.
  perform pg_temp.check_true('ventana de 60 días suma TSLA', exists (
    select 1 from public.daily_brief_video_symbols(500, 60) where symbol = 'TSLA'));
  perform pg_temp.check_true('el tope limita', (select count(*) = 1 from public.daily_brief_video_symbols(1, 7)));
  -- Sin user_id en el resultado.
  perform pg_temp.check_true('sin user_id', not exists (
    select 1 from information_schema.parameters p
     where p.specific_schema = 'public' and p.parameter_mode = 'OUT' and p.parameter_name = 'user_id'
       and p.specific_name like 'daily_brief_video_symbols%'));
end $$;

-- Interruptor apagado para todos: no hay nada que detectar.
update public.app_config set value = jsonb_set(jsonb_set(value, '{percent}', '0'), '{users}', '[]') where key = 'daily_brief';
do $$
begin
  perform pg_temp.check_true('apagado: sin símbolos', not exists (select 1 from public.daily_brief_video_symbols(500, 7)));
end $$;

-- ── 4. Permisos: solo service_role ──────────────────────────────────────────

do $$
declare
  v_role text;
  v_denied boolean;
begin
  foreach v_role in array array['anon', 'authenticated'] loop
    execute format('set local role %I', v_role);
    begin
      perform * from public.daily_brief_video_symbols(500, 7);
      v_denied := false;
    exception when insufficient_privilege then
      v_denied := true;
    end;
    reset role;
    perform pg_temp.check_true(v_role || ' no puede leer los símbolos', v_denied);
    -- La tabla sigue sin lectura para clientes.
    execute format('set local role %I', v_role);
    begin
      perform tickers from public.news_videos;
      v_denied := false;
    exception when insufficient_privilege then
      v_denied := true;
    end;
    reset role;
    perform pg_temp.check_true(v_role || ' no puede leer news_videos', v_denied);
  end loop;
  set local role service_role;
  perform * from public.daily_brief_video_symbols(500, 7);
  perform tickers from public.news_videos;
  reset role;
end $$;

select 'NEWS_VIDEOS_TICKERS_DB_TEST_OK';
rollback;
