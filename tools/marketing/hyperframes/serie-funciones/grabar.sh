#!/usr/bin/env bash
# Graba las tomas reales de la app (test/screenshots/marketing_recordings_test.dart) en grabaciones/.
# Uso: ./grabar.sh [toma…]   (sin nombres: todas). Pide flutter y ffmpeg.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; cd "$here/../../../.."
export RUN_RECORDINGS=1 RECORDINGS_OUT="$here/grabaciones"
takes=("$@"); [ $# -gt 0 ] || takes=(diagnostico noticias metas alertas plan semanal brief proactivo etoro otrobroker captura archivo voz manual)
mkdir -p "$RECORDINGS_OUT"
printf '%s\n' "${takes[@]}" | xargs -P "${JOBS:-4}" -I{} sh -c \
  'flutter test --no-pub --name "rec_{}$" test/screenshots/marketing_recordings_test.dart > "$RECORDINGS_OUT/{}.log" 2>&1 && echo "ok {}" || { echo "FALLÓ {} (ver grabaciones/{}.log)"; exit 1; }'
