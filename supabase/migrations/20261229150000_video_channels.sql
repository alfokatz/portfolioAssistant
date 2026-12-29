-- Canales de YouTube de la sección de videos de Noticias.
--
-- `video_channel_allowlist` arrancó vacía a propósito (los ids no se inventan)
-- y nunca se cargó: `news-warm` respondía `no_channels` y la app no mostraba
-- ningún video. Son los 15 de prioridad 1 de `scripts/youtube_channels.ts`
-- (compliance 2026-11-21 §2.3 más los 3 sumados el 15/12). Cada id se sacó el
-- 29/12/2026 de la página del canal en YouTube y se comprobó: título, handle,
-- link al sitio del medio y subidas recientes. La lista de subidas de un canal
-- `UC…` es `UU…` con el resto igual. Idempotente; no pisa `enabled`.
insert into public.video_channel_allowlist
  (channel_id, uploads_playlist_id, name, outlet_domain, lang, region, require_topic, enabled)
values
  ('UChqUTb7kYRX8-EiaN3XFrSQ', 'UUhqUTb7kYRX8-EiaN3XFrSQ', 'Reuters', (select domain from public.news_source_allowlist where domain = 'reuters.com' and enabled), 'en', 'global', true, true),
  ('UCIALMKvObZNtJ6AmdCLP7Lg', 'UUIALMKvObZNtJ6AmdCLP7Lg', 'Bloomberg Television', (select domain from public.news_source_allowlist where domain = 'bloomberg.com' and enabled), 'en', 'global', false, true),
  ('UCvJJ_dzjViJCoLf5uKUTwoA', 'UUvJJ_dzjViJCoLf5uKUTwoA', 'CNBC', (select domain from public.news_source_allowlist where domain = 'cnbc.com' and enabled), 'en', 'us', false, true),
  ('UCrp_UI8XtuYfpiqluWLD7Lw', 'UUrp_UI8XtuYfpiqluWLD7Lw', 'CNBC Television', (select domain from public.news_source_allowlist where domain = 'cnbc.com' and enabled), 'en', 'us', false, true),
  ('UCEAZeUIeJs0IjQiqTCdVSIg', 'UUEAZeUIeJs0IjQiqTCdVSIg', 'Yahoo Finance', (select domain from public.news_source_allowlist where domain = 'finance.yahoo.com' and enabled), 'en', 'us', false, true),
  ('UCK7tptUDHh-RYDsdxO1-5QQ', 'UUK7tptUDHh-RYDsdxO1-5QQ', 'The Wall Street Journal', (select domain from public.news_source_allowlist where domain = 'wsj.com' and enabled), 'en', 'us', false, true),
  ('UCoUxsWakJucWg46KW5RsvPw', 'UUoUxsWakJucWg46KW5RsvPw', 'Financial Times', (select domain from public.news_source_allowlist where domain = 'ft.com' and enabled), 'en', 'eu', false, true),
  ('UC0p5jTq6Xx_DosDFxVXnWaQ', 'UU0p5jTq6Xx_DosDFxVXnWaQ', 'The Economist', (select domain from public.news_source_allowlist where domain = 'economist.com' and enabled), 'en', 'global', false, true),
  ('UCknLrEdhRCp1aegoMqRaCZg', 'UUknLrEdhRCp1aegoMqRaCZg', 'DW News', (select domain from public.news_source_allowlist where domain = 'dw.com' and enabled), 'en', 'eu', true, true),
  ('UC_lEiu6917IJz03TnntWUaQ', 'UU_lEiu6917IJz03TnntWUaQ', 'CNN en Español', (select domain from public.news_source_allowlist where domain = 'cnnespanol.cnn.com' and enabled), 'es', 'latam', true, true),
  ('UCt4iMhUHxnKfxJXIW36Y4Rw', 'UUt4iMhUHxnKfxJXIW36Y4Rw', 'Bloomberg Línea', (select domain from public.news_source_allowlist where domain = 'bloomberglinea.com' and enabled), 'es', 'latam', false, true),
  ('UCT4Jg8h03dD0iN3Pb5L0PMA', 'UUT4Jg8h03dD0iN3Pb5L0PMA', 'DW Español', (select domain from public.news_source_allowlist where domain = 'dw.com' and enabled), 'es', 'latam', true, true),
  ('UCqoSrYgusd8ZddtMoWhjHYA', 'UUqoSrYgusd8ZddtMoWhjHYA', 'Schwab Network', null, 'en', 'us', false, true),
  ('UCCXoCcu9Rp7NPbTzIvogpZg', 'UUCXoCcu9Rp7NPbTzIvogpZg', 'Fox Business', null, 'en', 'us', true, true),
  ('UCo7a6riBFJ3tkeHjvkXPn1g', 'UUo7a6riBFJ3tkeHjvkXPn1g', 'CNBC International', (select domain from public.news_source_allowlist where domain = 'cnbc.com' and enabled), 'en', 'global', false, true)
on conflict (channel_id) do update set
  uploads_playlist_id = excluded.uploads_playlist_id,
  name = excluded.name,
  outlet_domain = excluded.outlet_domain,
  lang = excluded.lang,
  region = excluded.region,
  require_topic = excluded.require_topic;
