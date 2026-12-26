#!/usr/bin/env bash
# Fase "Run Script" del target Runner en Xcode: compila la parte de Flutter.
#
# Xcode reutiliza los DART_DEFINES de la última corrida de Flutter, así que un
# Archive desde main podía salir contra develop, con la pastilla DEV. Acá, en
# main y fuera de Debug, siempre se usa env/prod.json; si falta o está mal, el
# build corta. En las otras branches no cambia nada.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ "${CONFIGURATION:-}" != Debug* ]] && scripts/_on_main.sh; then
  if ! scripts/_check_env.sh env/prod.json prod; then
    # "error:" es el formato que Xcode muestra en la lista de errores.
    echo "error: Desde main se compila contra producción y env/prod.json falta o está mal (ver docs/runbooks/build-entornos.md)." >&2
    exit 1
  fi
  DART_DEFINES="$(scripts/_prod_defines.sh "${DART_DEFINES:-}")"
  export DART_DEFINES
  echo "▶ Branch main → entorno PROD (env/prod.json)"
fi

exec /bin/sh "$FLUTTER_ROOT/packages/flutter_tools/bin/xcode_backend.sh" build
