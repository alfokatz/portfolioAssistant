#!/usr/bin/env bash
# Graba las tomas reales de la app (test/screenshots/marketing_recordings_test.dart) en grabaciones/.
# Uso: [IDIOMA=en] ./grabar.sh [toma…]   (sin nombres: todas; en inglés van a grabaciones/en/). Pide flutter, ffmpeg y curl.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; cd "$here/../../../.."
export RUN_RECORDINGS=1 RECORDINGS_LANG="${IDIOMA:-es}" RECORDINGS_OUT="$here/grabaciones$([ "${IDIOMA:-es}" = es ] || echo "/$IDIOMA")"
takes=("$@"); [ $# -gt 0 ] || takes=(diagnostico noticias noticias_chat metas alertas plan semanal brief proactivo preg_cartera preg_noticia preg_empresa preg_comparar etoro otrobroker captura archivo voz manual)
mkdir -p "$RECORDINGS_OUT/logos"
for t in NVDA MSFT KO AAPL; do # los logos que muestra la app; no se versionan
  [ -s "$RECORDINGS_OUT/logos/$t.png" ] || curl -fsS -o "$RECORDINGS_OUT/logos/$t.png" "https://static2.finnhub.io/file/publicdatany/finnhubimage/stock_logo/$t.png"
done
printf '%s\n' "${takes[@]}" | xargs -P "${JOBS:-4}" -I{} sh -c \
  'flutter test --no-pub --name "rec_{}$" test/screenshots/marketing_recordings_test.dart > "$RECORDINGS_OUT/{}.log" 2>&1 && echo "ok {}" || { echo "FALLÓ {} (ver $RECORDINGS_OUT/{}.log)"; exit 1; }'
